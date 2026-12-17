import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:fumble/data/models/connection.dart';
import 'package:fumble/data/models/public_fumble_profile.dart';
import 'package:fumble/services/location/fumble_location_service.dart';
import 'package:fumble/services/network/connection_manager.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';

class ConnectionPublicExtras {
  const ConnectionPublicExtras({this.aboutMe, this.location});

  final String? aboutMe;
  final String? location;
}

abstract final class ConnectionDetailActions {
  ConnectionDetailActions._();

  static Future<void> call(String? phone) async {
    final value = phone?.trim();
    if (value == null || value.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: value);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  static Future<void> text(String? phone) async {
    final value = phone?.trim();
    if (value == null || value.isEmpty) return;
    final uri = Uri(scheme: 'sms', path: value);
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  static Future<void> whatsApp(String? phone) async {
    final digits = phone?.replaceAll(RegExp(r'\D'), '') ?? '';
    if (digits.isEmpty) return;
    final uri = Uri.parse('https://wa.me/$digits');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  static Future<ConnectionPublicExtras?> loadPublicExtras({
    required WidgetRef ref,
    required String peerUid,
  }) async {
    if (!ConnectionManager().isConnected) return null;
    final uid = peerUid.trim();
    if (uid.isEmpty) return null;

    // Capture before any await — [ref] must not be used after dispose.
    final codes = ref.read(fumbleCodeRepositoryProvider);

    try {
      final PublicFumbleProfile? card = await codes.loadPublicProfile(uid);
      if (card == null) return null;
      final aboutMe = card.aboutMe?.trim();
      // Prefer meeting place / coords geocode — not profile city.
      var meeting = card.fumblePlace?.trim();
      if ((meeting == null || meeting.isEmpty) && card.fumbleLocation != null) {
        meeting = (await FumbleLocationService.placeLabel(card.fumbleLocation!))
            ?.trim();
      }
      return ConnectionPublicExtras(
        aboutMe: (aboutMe != null && aboutMe.isNotEmpty) ? aboutMe : null,
        location: (meeting != null && meeting.isNotEmpty) ? meeting : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Saves memory / place / name on the connection. Stays on the detail screen.
  static Future<bool> saveNote({
    required WidgetRef ref,
    required Connection connection,
    required String note,
    String? fumblePlace,
    bool clearFumblePlace = false,
    FumbleLocation? fumbleLocation,
    String? name,
    DateTime? fumbledAt,
  }) async {
    final uid = ref.read(authServiceProvider).currentUser?.uid;
    if (uid == null) {
      showAppToast(AppConstant.authPleaseLogIn, isError: true);
      return false;
    }

    try {
      final place = fumblePlace?.trim();
      final placeToSave = (place != null &&
              place.isNotEmpty &&
              place != AppConstant.enterFumbleLocation)
          ? place
          : null;

      await ref.read(connectionRepositoryProvider).updateConnectionMemory(
            ownerUid: uid,
            peerUid: connection.peerUid,
            note: note,
            fumblePlace: clearFumblePlace ? null : placeToSave,
            clearFumblePlace: clearFumblePlace,
            fumbleLocation: fumbleLocation,
            name: name,
            fumbledAt: fumbledAt,
          );
      ref.read(connectionRepositoryProvider).refreshConnections(uid);
      return true;
    } catch (_) {
      showAppToast(AppConstant.somethingWrong, isError: true);
      return false;
    }
  }
}
