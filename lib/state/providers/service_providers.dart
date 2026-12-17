import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/connection_local_store.dart';
import '../../data/db/local_prefs.dart';
import '../../data/db/pending_fumble_local_store.dart';
import '../../data/models/connection.dart';
import '../../data/models/half_fumble.dart';
import '../../data/models/user_profile.dart';
import '../../data/models/user_block.dart';
import '../../data/models/playground_adventure.dart';
import '../../data/models/playground_creation.dart';
import '../../data/models/playground_preset_share.dart';
import '../../data/models/wait2_creation.dart';
import '../../data/models/wait2_preset.dart';
import '../../data/repositories/connection_repository.dart';
import '../../data/repositories/playground_preset_repository.dart';
import '../../data/repositories/playground_preset_share_repository.dart';
import '../../data/repositories/wait2_preset_repository.dart';
import '../../state/controllers/paginated_presets_controller.dart';
import '../../data/repositories/fumble_code_repository.dart';
import '../../data/repositories/half_fumble_repository.dart';
import '../../data/repositories/moderation_repository.dart';
import '../../data/repositories/user_repository.dart';
import '../../data/repositories/wait2_preset_share_repository.dart';
import '../../data/models/wait2_preset_share.dart';
import '../../services/auth/auth_service.dart';
import '../../services/fumble/fumble_service.dart';
import '../../services/half_fumble/invite_link_service.dart';
import '../../services/offline/connection_sync.dart';
import '../../services/offline/offline_fumble_queue.dart';
import '../../services/speech/voice_memory_service.dart';
import '../../services/speech/voice_template_service.dart';
import '../../services/ai/ai_image_memory_service.dart';
import '../../services/ai/fumble_memory_validation_service.dart';
import '../../services/ai/wait2_story_validation_service.dart';
import '../../services/ai/ai_video_memory_service.dart';
import '../../services/ai/half_fumble_ai_image_service.dart';
import '../../services/ai/make_my_picture_ai_service.dart';
import '../../services/ai/playground_ai_video_service.dart';
import '../../services/ai/wait_2_ai_image_service.dart';
import '../../services/ai/wait_2_ai_video_service.dart';
import '../../services/network/connection_manager.dart';
import '../../services/storage/preset_asset_resolver.dart';
import '../../services/storage/profile_photo_service.dart';
import '../../services/storage/wait2_media_service.dart';

final aiImageMemoryServiceProvider = Provider<AiImageMemoryService>((ref) {
  return AiImageMemoryService();
});

final fumbleMemoryValidationServiceProvider =
    Provider<FumbleMemoryValidationService>((ref) {
  return FumbleMemoryValidationService();
});

final wait2StoryValidationServiceProvider =
    Provider<Wait2StoryValidationService>((ref) {
  return Wait2StoryValidationService();
});

final aiVideoMemoryServiceProvider = Provider<AiVideoMemoryService>((ref) {
  return AiVideoMemoryService();
});

final halfFumbleAiImageServiceProvider = Provider<HalfFumbleAiImageService>((
  ref,
) {
  return HalfFumbleAiImageService();
});

final makeMyPictureAiServiceProvider = Provider<MakeMyPictureAiService>((ref) {
  return MakeMyPictureAiService();
});

/// True while Make My Picture AI is running (survives tab switches).
final makeMyPictureInFlightProvider = StateProvider<bool>((ref) => false);

final wait2AiImageServiceProvider = Provider<Wait2AiImageService>((ref) {
  return Wait2AiImageService();
});

final wait2AiVideoServiceProvider = Provider<Wait2AiVideoService>((ref) {
  return Wait2AiVideoService();
});

final playgroundAiVideoServiceProvider = Provider<PlaygroundAiVideoService>((
  ref,
) {
  return PlaygroundAiVideoService();
});

/// One resolver for both catalogs so resolved asset URLs are cached once.
final presetAssetResolverProvider = Provider<PresetAssetResolver>((ref) {
  return PresetAssetResolver();
});

final wait2PresetRepositoryProvider = Provider<Wait2PresetRepository>((ref) {
  return Wait2PresetRepository(
    assets: ref.watch(presetAssetResolverProvider),
  );
});

final playgroundPresetRepositoryProvider =
    Provider<PlaygroundPresetRepository>((ref) {
      return PlaygroundPresetRepository(
        assets: ref.watch(presetAssetResolverProvider),
      );
    });

/// Builds a preset list controller that re-resolves cached asset URLs on
/// refresh and retries a failed request by itself when connectivity returns.
PaginatedPresetsController<T> _presetListController<T>(
  Ref ref, {
  required PresetPageFetcher<T> fetchPage,
}) {
  final assets = ref.watch(presetAssetResolverProvider);
  final controller = PaginatedPresetsController<T>(
    fetchPage,
    onReload: assets.clear,
  );
  final connectivity = ConnectionManager().connectionStream.listen((online) {
    if (online) controller.retryAfterReconnect();
  });
  ref.onDispose(connectivity.cancel);
  controller.loadInitial();
  return controller;
}

final wait2PresetsControllerProvider =
    StateNotifierProvider.autoDispose<
      PaginatedPresetsController<Wait2Preset>,
      PaginatedPresetsState<Wait2Preset>
    >((ref) {
      final repo = ref.watch(wait2PresetRepositoryProvider);
      return _presetListController<Wait2Preset>(
        ref,
        fetchPage: ({startAfter}) => repo.fetchActivePage(startAfter: startAfter),
      );
    });

final playgroundPresetsControllerProvider =
    StateNotifierProvider.autoDispose<
      PaginatedPresetsController<PlaygroundAdventure>,
      PaginatedPresetsState<PlaygroundAdventure>
    >((ref) {
      final repo = ref.watch(playgroundPresetRepositoryProvider);
      return _presetListController<PlaygroundAdventure>(
        ref,
        fetchPage: ({startAfter}) => repo.fetchActivePage(startAfter: startAfter),
      );
    });

/// One preset by document id (detail screens, shared-preset tiles). Reuses the
/// loaded list when the tab is alive; never starts the list load from here.
/// Null means deleted or deactivated.
final wait2PresetByIdProvider = FutureProvider.autoDispose
    .family<Wait2Preset?, String>((ref, presetId) async {
      final id = presetId.trim();
      if (id.isEmpty) return null;
      if (ref.exists(wait2PresetsControllerProvider)) {
        for (final p in ref.read(wait2PresetsControllerProvider).items) {
          if (p.id == id) return p;
        }
      }
      return ref.read(wait2PresetRepositoryProvider).getById(id);
    });

final playgroundPresetByIdProvider = FutureProvider.autoDispose
    .family<PlaygroundAdventure?, String>((ref, adventureId) async {
      final id = adventureId.trim();
      if (id.isEmpty) return null;
      if (ref.exists(playgroundPresetsControllerProvider)) {
        for (final p in ref.read(playgroundPresetsControllerProvider).items) {
          if (p.id == id) return p;
        }
      }
      return ref.read(playgroundPresetRepositoryProvider).getById(id);
    });

final wait2MediaServiceProvider = Provider<Wait2MediaService>((ref) {
  return Wait2MediaService();
});

/// Owner's Wait 2 creations (newest first).
final wait2CreationsProvider =
    StreamProvider.autoDispose<List<Wait2Creation>>((ref) {
  final uid = ref.watch(authServiceProvider).currentUser?.uid;
  if (uid == null) {
    return Stream.value(const <Wait2Creation>[]);
  }
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('wait2Creations')
      .orderBy('createdAt', descending: true)
      .limit(24)
      .snapshots()
      .map((snap) => snap.docs.map(Wait2Creation.fromDoc).toList());
});

/// Owner's Playground adventure creations (newest first).
final playgroundCreationsProvider =
    StreamProvider.autoDispose<List<PlaygroundCreation>>((ref) {
  final uid = ref.watch(authServiceProvider).currentUser?.uid;
  if (uid == null) {
    return Stream.value(const <PlaygroundCreation>[]);
  }
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('playgroundCreations')
      .orderBy('createdAt', descending: true)
      .limit(24)
      .snapshots()
      .map((snap) => snap.docs.map(PlaygroundCreation.fromDoc).toList());
});

final wait2PresetShareRepositoryProvider =
    Provider<Wait2PresetShareRepository>((ref) {
  return Wait2PresetShareRepository(
    presets: ref.watch(wait2PresetRepositoryProvider),
  );
});

/// Presets shared **to** the signed-in user.
final wait2IncomingPresetSharesProvider =
    StreamProvider.autoDispose<List<Wait2PresetShare>>((ref) {
  final uid = ref.watch(authServiceProvider).currentUser?.uid;
  if (uid == null) {
    return Stream.value(const <Wait2PresetShare>[]);
  }
  return ref.watch(wait2PresetShareRepositoryProvider).watchIncoming(uid);
});

final playgroundPresetShareRepositoryProvider =
    Provider<PlaygroundPresetShareRepository>((ref) {
  return PlaygroundPresetShareRepository(
    presets: ref.watch(playgroundPresetRepositoryProvider),
  );
});

/// Playground clips shared **to** the signed-in user.
final playgroundIncomingSharesProvider =
    StreamProvider.autoDispose<List<PlaygroundPresetShare>>((ref) {
  final uid = ref.watch(authServiceProvider).currentUser?.uid;
  if (uid == null) {
    return Stream.value(const <PlaygroundPresetShare>[]);
  }
  return ref.watch(playgroundPresetShareRepositoryProvider).watchIncoming(uid);
});

final voiceMemoryServiceProvider = Provider<VoiceMemoryService>((ref) {
  final service = VoiceMemoryService();
  ref.onDispose(service.dispose);
  return service;
});

final voiceTemplateServiceProvider = Provider<VoiceTemplateService>((ref) {
  final service = VoiceTemplateService();
  ref.onDispose(service.dispose);
  return service;
});

final pendingFumbleLocalStoreProvider = Provider<PendingFumbleLocalStore>((
  ref,
) {
  return PendingFumbleLocalStore();
});

final fumbleCodeRepositoryProvider = Provider<FumbleCodeRepository>((ref) {
  return FumbleCodeRepository();
});

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(fumbleCodes: ref.read(fumbleCodeRepositoryProvider));
});

final connectionLocalStoreProvider = Provider<ConnectionLocalStore>((ref) {
  return ConnectionLocalStore();
});

final connectionRepositoryProvider = Provider<ConnectionRepository>((ref) {
  return ConnectionRepository(
    userRepository: ref.read(userRepositoryProvider),
    fumbleCodes: ref.read(fumbleCodeRepositoryProvider),
    localStore: ref.read(connectionLocalStoreProvider),
  );
});

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(userRepository: ref.read(userRepositoryProvider));
});

final profilePhotoServiceProvider = Provider<ProfilePhotoService>((ref) {
  return ProfilePhotoService();
});

final offlineQueueProvider = Provider<OfflineFumbleQueue>((ref) {
  final queue = OfflineFumbleQueue(
    localStore: ref.read(pendingFumbleLocalStoreProvider),
  );
  ref.onDispose(queue.dispose);
  return queue;
});

final fumbleServiceProvider = Provider<FumbleService>((ref) {
  final queue = ref.read(offlineQueueProvider);
  final service = FumbleService(
    userRepository: ref.read(userRepositoryProvider),
    fumbleCodeRepository: ref.read(fumbleCodeRepositoryProvider),
    connectionRepository: ref.read(connectionRepositoryProvider),
    moderationRepository: ref.read(moderationRepositoryProvider),
    pendingRepo: ref.read(pendingFumbleLocalStoreProvider),
    queue: queue,
  );
  queue.attachFumbleService(service);
  return service;
});

final connectionSyncProvider = Provider<ConnectionSync>((ref) {
  final sync = ConnectionSync(
    repository: ref.read(connectionRepositoryProvider),
    currentUid: () => ref.read(authServiceProvider).currentUser?.uid,
    onKick: () {
      // Inbound Half Fumble invites are a one-shot Future — refresh with sync.
      ref.invalidate(incomingInvitationsProvider);
    },
  );
  ref.onDispose(sync.dispose);
  return sync;
});

void _refreshConnectionsLists({
  required String? uid,
  required ConnectionRepository connections,
  required ConnectionSync sync,
}) {
  if (uid == null || uid.isEmpty) return;
  connections.refreshConnections(uid);
  sync.kick();
}

/// Fresh Fumbled list (local emit + cloud sync) and Half Fumble inbound invites.
///
/// Riverpod 2 keeps [Ref] and [WidgetRef] as separate types, so both get helpers.
extension RefreshConnectionsListsRef on Ref {
  void refreshConnectionsLists() {
    _refreshConnectionsLists(
      uid: read(authServiceProvider).currentUser?.uid,
      connections: read(connectionRepositoryProvider),
      sync: read(connectionSyncProvider),
    );
  }
}

extension RefreshConnectionsListsWidgetRef on WidgetRef {
  void refreshConnectionsLists() {
    _refreshConnectionsLists(
      uid: read(authServiceProvider).currentUser?.uid,
      connections: read(connectionRepositoryProvider),
      sync: read(connectionSyncProvider),
    );
  }
}

/// Starts offline sync once the provider graph exists.
/// The queue object is stable, so this does not need to rebuild [FumbleService].
final appStartupProvider = Provider<void>((ref) {
  ref.read(offlineQueueProvider).start();
  ref.read(connectionSyncProvider).start();
  ref.listen(currentUserProfileProvider, (_, next) {
    final profile = next.valueOrNull;
    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (profile == null || profile.uid != uid) return;
    unawaited(LocalPrefs.saveUserProfile(profile));
  });
  ref.listen(authStateProvider, (_, next) {
    if (next.valueOrNull != null) {
      ref.read(connectionSyncProvider).kick();
    }
  });
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges;
});

final currentUserProfileProvider = StreamProvider<UserProfile?>((ref) {
  final auth = ref.watch(authStateProvider).valueOrNull;
  if (auth == null) return Stream<UserProfile?>.value(null);
  return ref.watch(userRepositoryProvider).watchUserProfile(auth.uid);
});

/// Optimistic share flags so the Fumble QR updates before Firestore catches up.
final shareVisibilityProvider =
    StateProvider<({bool sharePhone, bool shareEmail, bool shareWhatsApp})?>(
      (ref) => null,
    );

final connectionsProvider = StreamProvider<List<Connection>>((ref) {
  final auth = ref.watch(authStateProvider).valueOrNull;
  if (auth == null) return Stream<List<Connection>>.value(const []);
  return ref.watch(connectionRepositoryProvider).watchConnections(auth.uid);
});

final halfFumbleRepositoryProvider = Provider<HalfFumbleRepository>((ref) {
  return HalfFumbleRepository();
});

final moderationRepositoryProvider = Provider<ModerationRepository>((ref) {
  return ModerationRepository(
    connections: ref.read(connectionRepositoryProvider),
    halfFumbles: ref.read(halfFumbleRepositoryProvider),
  );
});

final blockedUsersProvider = StreamProvider<List<UserBlock>>((ref) {
  final auth = ref.watch(authStateProvider).valueOrNull;
  if (auth == null) return Stream<List<UserBlock>>.value(const []);
  return ref.watch(moderationRepositoryProvider).watchBlocks(auth.uid);
});

final inviteLinkServiceProvider = Provider<InviteLinkService>((ref) {
  return InviteLinkService();
});

final halfFumblesProvider = StreamProvider<List<HalfFumble>>((ref) {
  final auth = ref.watch(authStateProvider).valueOrNull;
  if (auth == null) return Stream<List<HalfFumble>>.value(const []);
  return ref.watch(halfFumbleRepositoryProvider).watchHalfFumbles(auth.uid);
});

/// Inbound Half Fumble invitations for the verified email or saved phone.
final incomingInvitationsProvider =
    FutureProvider.autoDispose<List<HalfFumbleInvitation>>((ref) async {
  final auth = ref.watch(authServiceProvider);
  final user = auth.currentUser;
  if (user == null) return const [];
  await auth.reloadUser();
  if (!auth.isEmailVerified) return const [];
  final email = (auth.currentUser?.email ?? '').trim();
  final profile = ref.watch(currentUserProfileProvider).valueOrNull;
  final phone = HalfFumble.normalizePhone(profile?.phone ?? '');
  if (email.isEmpty && phone.isEmpty) return const [];
  final repo = ref.read(halfFumbleRepositoryProvider);
  final byEmail = email.isEmpty
      ? const <HalfFumbleInvitation>[]
      : await repo.pendingInvitationsForEmail(HalfFumble.normalizeEmail(email));
  final byPhone = phone.isEmpty
      ? const <HalfFumbleInvitation>[]
      : await repo.pendingInvitationsForPhone(phone);
  final seen = <String>{};
  final invites = <HalfFumbleInvitation>[];
  for (final invite in [...byEmail, ...byPhone]) {
    if (seen.add(invite.id)) invites.add(invite);
  }
  final uid = user.uid;
  final moderation = ref.read(moderationRepositoryProvider);
  final filtered = <HalfFumbleInvitation>[];
  for (final invite in invites) {
    final blocked = await moderation.isBlockedEitherWay(
      uidA: uid,
      uidB: invite.inviterUserId,
    );
    if (!blocked) filtered.add(invite);
  }
  return filtered;
});
