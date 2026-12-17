import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import 'package:fumble/utils/constant.dart';

class VoiceTemplateException implements Exception {
  VoiceTemplateException(this.message);
  final String message;

  @override
  String toString() => message;
}

class VoiceCloneResult {
  const VoiceCloneResult({
    required this.voiceCloneId,
    this.klingVoiceId,
    this.voicePreviewUrl,
    this.voiceSampleUrl,
    this.tokenCost = 0,
  });

  final String voiceCloneId;
  final String? klingVoiceId;
  final String? voicePreviewUrl;
  final String? voiceSampleUrl;
  final int tokenCost;
}

/// Records a My Fumble voice template, uploads it, and clones via Cloud Functions.
class VoiceTemplateService {
  VoiceTemplateService({
    AudioRecorder? recorder,
    AudioPlayer? player,
    FirebaseStorage? storage,
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
  }) : _recorder = recorder ?? AudioRecorder(),
       _player = player ?? AudioPlayer(),
       _storage = storage ?? FirebaseStorage.instance,
       _functions = functions ?? FirebaseFunctions.instance,
       _auth = auth ?? FirebaseAuth.instance;

  final AudioRecorder _recorder;
  final AudioPlayer _player;
  final FirebaseStorage _storage;
  final FirebaseFunctions _functions;
  final FirebaseAuth _auth;

  /// MiniMax requires ≥10s; keep a little headroom.
  static const int minSeconds = 10;
  static const int maxSeconds = 45;
  static const int maxBytes = 8 * 1024 * 1024;

  String? _activePath;
  var _recording = false;
  DateTime? _startedAt;
  var _loadGeneration = 0;
  var _sessionReady = false;

  bool get isRecording => _recording;
  bool get isPlaying => _player.playing;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  Duration get recordingElapsed {
    final started = _startedAt;
    if (!_recording || started == null) return Duration.zero;
    return DateTime.now().difference(started);
  }

  Future<void> _ensureSession() async {
    if (_sessionReady) return;
    final session = await AudioSession.instance;
    await session.configure(
      AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
        avAudioSessionMode: AVAudioSessionMode.spokenAudio,
        // Not const — `|` on category options isn't a const expression.
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.defaultToSpeaker |
            AVAudioSessionCategoryOptions.allowBluetooth |
            AVAudioSessionCategoryOptions.mixWithOthers,
        androidAudioAttributes: const AndroidAudioAttributes(
          contentType: AndroidAudioContentType.speech,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: true,
      ),
    );
    _sessionReady = true;
  }

  Future<bool> ensureMicPermission() async {
    var status = await Permission.microphone.status;
    if (!status.isGranted) {
      status = await Permission.microphone.request();
    }
    return status.isGranted;
  }

  Future<void> startRecording() async {
    if (_recording) return;
    final ok = await ensureMicPermission();
    if (!ok) {
      throw VoiceTemplateException(AppConstant.micPermissionSettings);
    }

    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      throw VoiceTemplateException(AppConstant.micPermissionSettings);
    }

    await _ensureSession();
    // Interrupt any in-flight preview load before grabbing the mic.
    _loadGeneration++;
    try {
      await _player.stop();
    } catch (_) {
      // ignore player stop races
    }

    if (await _recorder.isRecording()) {
      try {
        await _recorder.stop();
      } catch (_) {
        // ignore
      }
    }

    // MiniMax voice clone accepts WAV and MP3 only. AAC/M4A is rejected.
    final path = p.join(
      Directory.systemTemp.path,
      'fumble_voice_${const Uuid().v4()}.wav',
    );
    _activePath = path;

    try {
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: path,
      );
    } catch (e, st) {
      debugPrint('[VoiceTemplate] start wav failed: $e\n$st');
      _activePath = null;
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }

    _recording = true;
    _startedAt = DateTime.now();
  }

  /// Stops recording and returns the local file. Enforces min duration.
  Future<File> stopRecording() async {
    if (!_recording) {
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }
    final elapsed = recordingElapsed;
    String? path;
    try {
      path = await _recorder.stop();
    } catch (e, st) {
      debugPrint('[VoiceTemplate] stop failed: $e\n$st');
      _recording = false;
      _startedAt = null;
      final fallback = _activePath;
      _activePath = null;
      if (fallback != null && await File(fallback).exists()) {
        path = fallback;
      } else {
        throw VoiceTemplateException(AppConstant.voiceRecordFailed);
      }
    }
    _recording = false;
    _startedAt = null;

    final filePath = (path ?? _activePath)?.trim() ?? '';
    _activePath = null;
    if (filePath.isEmpty) {
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }
    final file = File(filePath);
    if (!await file.exists()) {
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }

    // Use floor on milliseconds so 9.6s doesn't falsely fail.
    if (elapsed.inMilliseconds < (minSeconds * 1000) - 250) {
      unawaited(_deleteQuietly(file));
      throw VoiceTemplateException(AppConstant.voiceTooShort);
    }

    final bytes = await file.length();
    if (bytes <= 0 || bytes > maxBytes) {
      unawaited(_deleteQuietly(file));
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }
    return file;
  }

  Future<void> cancelRecording() async {
    if (!_recording) return;
    try {
      final path = await _recorder.stop();
      final filePath = path ?? _activePath;
      if (filePath != null) {
        unawaited(_deleteQuietly(File(filePath)));
      }
    } catch (_) {
      // ignore
    } finally {
      _recording = false;
      _startedAt = null;
      _activePath = null;
    }
  }

  Future<String> uploadSample(File file) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw VoiceTemplateException(AppConstant.pleaseSignInAgain);
    }
    if (!await file.exists()) {
      throw VoiceTemplateException(AppConstant.voiceUploadFailed);
    }
    final ext = p.extension(file.path).toLowerCase();
    if (ext != '.wav' && ext != '.mp3') {
      throw VoiceTemplateException(AppConstant.voiceRecordFailed);
    }
    final name = ext == '.mp3' ? 'template.mp3' : 'template.wav';
    final contentType = ext == '.mp3' ? 'audio/mpeg' : 'audio/wav';
    final ref = _storage
        .ref()
        .child('users')
        .child(uid)
        .child('voice')
        .child(name);
    try {
      await ref.putFile(
        file,
        SettableMetadata(
          contentType: contentType,
          customMetadata: {'purpose': 'voiceTemplate'},
        ),
      );
      return await ref.getDownloadURL();
    } on FirebaseException catch (e) {
      debugPrint(
        '[VoiceTemplate] upload FirebaseException '
        'code=${e.code} message=${e.message}',
      );
      throw VoiceTemplateException(_mapUploadError(e));
    } catch (e, st) {
      debugPrint('[VoiceTemplate] upload failed: $e\n$st');
      throw VoiceTemplateException(AppConstant.voiceUploadFailed);
    }
  }

  Future<VoiceCloneResult> cloneUploadedSample({
    required String voiceSampleUrl,
  }) async {
    try {
      final callable = _functions.httpsCallable(
        'cloneVoiceTemplate',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 240)),
      );
      final result = await callable.call(<String, dynamic>{
        'voiceSampleUrl': voiceSampleUrl,
      });
      final data = Map<String, dynamic>.from(result.data as Map);
      final voiceId = (data['voiceCloneId'] as String?)?.trim() ?? '';
      if (voiceId.isEmpty) {
        throw VoiceTemplateException(AppConstant.voiceCloneFailed);
      }
      return VoiceCloneResult(
        voiceCloneId: voiceId,
        klingVoiceId: (data['klingVoiceId'] as String?)?.trim(),
        voicePreviewUrl: (data['voicePreviewUrl'] as String?)?.trim(),
        voiceSampleUrl: (data['voiceSampleUrl'] as String?)?.trim(),
        tokenCost: (data['tokenCost'] as num?)?.toInt() ?? 0,
      );
    } on FirebaseFunctionsException catch (e) {
      debugPrint(
        '[VoiceTemplate] clone FirebaseFunctionsException '
        'code=${e.code} message=${e.message}',
      );
      throw VoiceTemplateException(_mapCloneError(e));
    } catch (e, st) {
      debugPrint('VoiceTemplateService.clone failed: $e\n$st');
      throw VoiceTemplateException(AppConstant.voiceCloneFailed);
    }
  }

  String _mapUploadError(FirebaseException e) {
    final msg = (e.message ?? '').trim();
    return switch (e.code) {
      'unauthorized' || 'permission-denied' => AppConstant.voiceUploadDenied,
      'canceled' => AppConstant.voiceUploadCanceled,
      'object-not-found' => AppConstant.voiceUploadFailed,
      'retry-limit-exceeded' || 'unknown' => AppConstant.voiceUploadNetwork,
      _ => msg.isNotEmpty ? msg : AppConstant.voiceUploadFailed,
    };
  }

  String _mapCloneError(FirebaseFunctionsException e) {
    final msg = (e.message ?? '').trim();
    final lower = msg.toLowerCase();
    if (lower.contains('10 second') ||
        lower.contains('too short') ||
        lower.contains('at least 10')) {
      return AppConstant.voiceTooShort;
    }
    if (lower.contains('format was not accepted') ||
        lower.contains('unsupported audio')) {
      return msg;
    }
    if (lower.contains('not enough ai coins') ||
        lower.contains('resource-exhausted')) {
      return AppConstant.notEnoughAiCoins;
    }
    if (lower.contains('no credit') ||
        lower.contains('exhausted balance') ||
        lower.contains('user is locked') ||
        lower.contains('temporarily unavailable')) {
      return AppConstant.voiceCloneUnavailable;
    }
    if (lower.contains('provider') ||
        lower.contains('rejected') ||
        lower.contains('fal') ||
        lower.contains('minimax') ||
        lower.contains('kling')) {
      return AppConstant.voiceCloneFailed;
    }
    return switch (e.code) {
      'resource-exhausted' => AppConstant.notEnoughAiCoins,
      'unauthenticated' => AppConstant.pleaseSignInAgain,
      'not-found' => AppConstant.voiceCloneUnavailable,
      'deadline-exceeded' => AppConstant.voiceCloneTimeout,
      'failed-precondition' when msg.isNotEmpty =>
        lower.contains('10') || lower.contains('short')
            ? AppConstant.voiceTooShort
            : AppConstant.voiceCloneFailed,
      'invalid-argument' when msg.isNotEmpty => AppConstant.voiceSaveFailed,
      'unavailable' || 'internal' => AppConstant.voiceCloneFailed,
      _ => msg.isNotEmpty ? msg : AppConstant.voiceCloneFailed,
    };
  }

  AudioPlayer get player => _player;

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  double get speed => _player.speed;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;

  Future<Duration?> loadFile(File file) async {
    final gen = ++_loadGeneration;
    await _ensureSession();
    try {
      if (_player.playing) {
        await _player.pause();
      }
      if (gen != _loadGeneration) return null;
      final duration = await _player.setFilePath(file.path);
      if (gen != _loadGeneration) return null;
      return duration;
    } on PlayerException catch (e) {
      // Newer load cancelled this one — expected, not a crash.
      if (gen != _loadGeneration) return null;
      debugPrint('[VoiceTemplate] loadFile: $e');
      return null;
    } catch (e) {
      if (gen != _loadGeneration) return null;
      debugPrint('[VoiceTemplate] loadFile unexpected: $e');
      return null;
    }
  }

  Future<Duration?> loadUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final gen = ++_loadGeneration;
    await _ensureSession();
    try {
      if (_player.playing) {
        await _player.pause();
      }
      if (gen != _loadGeneration) return null;
      final duration = await _player.setUrl(trimmed);
      if (gen != _loadGeneration) return null;
      return duration;
    } on PlayerException catch (e) {
      if (gen != _loadGeneration) return null;
      debugPrint('[VoiceTemplate] loadUrl: $e');
      return null;
    } catch (e) {
      if (gen != _loadGeneration) return null;
      debugPrint('[VoiceTemplate] loadUrl unexpected: $e');
      return null;
    }
  }

  Future<void> playUrl(String url) async {
    await loadUrl(url);
    await _player.play();
  }

  Future<void> playFile(File file) async {
    await loadFile(file);
    await _player.play();
  }

  Future<void> play() => _player.play();

  Future<void> pause() => _player.pause();

  Future<void> togglePlay() async {
    if (_player.playing) {
      await pause();
    } else {
      // If nothing loaded yet, play() is a no-op until load completes.
      await play();
    }
  }

  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  Future<void> setMuted(bool muted) => _player.setVolume(muted ? 0 : 1);

  bool get isMuted => _player.volume == 0;

  Future<void> stopPlayback() async {
    _loadGeneration++;
    try {
      await _player.stop();
    } catch (_) {
      // ignore
    }
  }

  Future<void> dispose() async {
    _loadGeneration++;
    await cancelRecording();
    try {
      await _player.stop();
    } catch (_) {
      // ignore
    }
    await _recorder.dispose();
    await _player.dispose();
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // ignore cleanup failures
    }
  }
}
