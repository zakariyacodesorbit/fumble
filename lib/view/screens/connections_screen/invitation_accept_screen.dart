import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';

import 'package:fumble/core/navigation/router_navigator.dart';
import 'package:fumble/core/theme/colors.dart';
import 'package:fumble/data/models/half_fumble.dart';
import 'package:fumble/data/models/public_fumble_profile.dart';
import 'package:fumble/data/repositories/half_fumble_repository.dart';
import 'package:fumble/services/network/network_guard.dart';
import 'package:fumble/state/providers/app_providers.dart';
import 'package:fumble/utils/constant.dart';
import 'package:fumble/utils/style.dart';
import 'package:fumble/view/screens/fumble_screen/components/fumble_preview_moment_card.dart';
import 'package:fumble/view/widgets/base/base_screen_widget.dart';
import 'package:fumble/view/widgets/buttons/primary_button.dart';
import 'package:fumble/view/widgets/dialogs/loading_dialog.dart';
import 'package:fumble/view/widgets/extention/int_extension.dart';
import 'package:fumble/view/widgets/extention/string_extension.dart';
import 'package:fumble/view/widgets/feedback/custom_snackbar.dart';
import 'package:fumble/view/widgets/inputs/phone_country_field.dart';
import 'package:fumble/view/widgets/layout/app_app_bar.dart';
import 'package:fumble/view/widgets/profile/profile_card.dart';

class InvitationAcceptArgs {
  const InvitationAcceptArgs({
    required this.invitationId,
    this.token,
  });

  final String invitationId;

  /// Present only when opened via installed-app custom-scheme deep link.
  final String? token;
}

class InvitationAcceptScreen extends ConsumerStatefulWidget {
  const InvitationAcceptScreen({
    super.key,
    required this.invitationId,
    this.token,
  });

  final String invitationId;
  final String? token;

  @override
  ConsumerState<InvitationAcceptScreen> createState() =>
      _InvitationAcceptScreenState();
}

class _InvitationAcceptScreenState
    extends ConsumerState<InvitationAcceptScreen> {
  HalfFumbleInvitation? _invitation;
  PublicFumbleProfile? _publicInviter;
  String? _error;
  var _loading = true;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final auth = ref.read(authServiceProvider);
      await auth.reloadUser();
      if (!auth.isEmailVerified) {
        setState(() {
          _loading = false;
          _error = AppConstant.verifyEmailBody;
        });
        return;
      }

      final invite = await ref
          .read(halfFumbleRepositoryProvider)
          .getInvitation(widget.invitationId);
      if (invite == null) {
        setState(() {
          _loading = false;
          _error = AppConstant.halfFumbleInviteNotFound;
        });
        return;
      }

      final profile = await ref.read(currentUserProfileProvider.future);
      if (!invite.matchesAccount(
        email: auth.currentUser?.email ?? '',
        phone: profile?.phone ?? '',
      )) {
        setState(() {
          _loading = false;
          _error = AppConstant.halfFumbleContactMismatch;
        });
        return;
      }
      if (!invite.canAccept) {
        setState(() {
          _loading = false;
          _error = invite.isExpired
              ? AppConstant.halfFumbleInviteExpired
              : AppConstant.halfFumbleInviteUnavailable;
        });
        return;
      }

      final uid = auth.currentUser?.uid;
      if (uid != null) {
        final blocked = await ref
            .read(moderationRepositoryProvider)
            .isBlockedEitherWay(uidA: uid, uidB: invite.inviterUserId);
        if (blocked) {
          showAppToast(AppConstant.blockedOpenInvitation, isError: true);
          if (!mounted) return;
          setState(() {
            _loading = false;
            _error = AppConstant.blockedOpenInvitation;
          });
          return;
        }
      }

      final publicInviter = await ref
          .read(fumbleCodeRepositoryProvider)
          .loadPublicProfile(invite.inviterUserId);

      await ref
          .read(halfFumbleRepositoryProvider)
          .markPendingAcceptance(widget.invitationId);
      if (!mounted) return;
      setState(() {
        _invitation = invite;
        _publicInviter = publicInviter;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppConstant.somethingWrong;
      });
    }
  }

  Future<void> _accept() async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile == null) {
      showAppToast(AppConstant.authPleaseLogIn, isError: true);
      return;
    }
    if (_busy) return;
    if (!await NetworkGuard.ensureOnline()) return;

    final inviterUid = _invitation?.inviterUserId;
    if (inviterUid != null && inviterUid.isNotEmpty) {
      final blocked = await ref
          .read(moderationRepositoryProvider)
          .isBlockedEitherWay(uidA: profile.uid, uidB: inviterUid);
      if (blocked) {
        showAppToast(AppConstant.blockedAcceptInvitation, isError: true);
        return;
      }
    }

    setState(() => _busy = true);
    showLoadingDialog(message: AppConstant.loading);
    try {
      await ref.read(authServiceProvider).reloadUser();
      if (!ref.read(authServiceProvider).isEmailVerified) {
        showAppToast(AppConstant.verifyEmailBody, isError: true);
        return;
      }
      await ref.read(halfFumbleRepositoryProvider).acceptInvitation(
            acceptor: profile,
            invitationId: widget.invitationId,
            rawToken: widget.token?.trim().isEmpty == true
                ? null
                : widget.token,
          );
      await ref.read(inviteLinkServiceProvider).clearPendingInvite();

      // Accept writes Firestore only; Fumbled/All tabs read the local store.
      final connections = ref.read(connectionRepositoryProvider);
      await connections.syncConnections(profile.uid);
      connections.refreshConnections(profile.uid);

      ref.invalidate(incomingInvitationsProvider);
      ref.invalidate(halfFumblesProvider);
      ref.invalidate(connectionsProvider);
      if (!mounted) return;
      showAppToast(AppConstant.halfFumbleAccepted);
      pop();
    } on HalfFumbleException catch (e) {
      showAppToast(e.message, isError: true);
    } catch (_) {
      showAppToast(AppConstant.somethingWrong, isError: true);
    } finally {
      hideLoadingDialog();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decline() async {
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile == null) {
      showAppToast(AppConstant.authPleaseLogIn, isError: true);
      return;
    }
    if (_busy) return;
    if (!await NetworkGuard.ensureOnline()) return;
    setState(() => _busy = true);
    showLoadingDialog(message: AppConstant.loading);
    try {
      await ref.read(halfFumbleRepositoryProvider).declineInvitation(
            acceptor: profile,
            invitationId: widget.invitationId,
            rawToken: widget.token?.trim().isEmpty == true
                ? null
                : widget.token,
          );
      await ref.read(inviteLinkServiceProvider).clearPendingInvite();
      ref.invalidate(incomingInvitationsProvider);
      if (!mounted) return;
      showAppToast(AppConstant.halfFumbleDeclined);
      pop();
    } on HalfFumbleException catch (e) {
      showAppToast(e.message, isError: true);
    } catch (_) {
      showAppToast(AppConstant.somethingWrong, isError: true);
    } finally {
      hideLoadingDialog();
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildShimmerBody() {
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                const ProfileCardHeader(
                  name: '',
                  eyebrow: '',
                  hideBioWhenEmpty: true,
                  showEmail: false,
                  showContact: true,
                  showActions: true,
                  avatarLoading: true,
                  contactLoading: true,
                  topSpacing: 8,
                ),
                24.height,
                const FumblePreviewMomentCard(
                  dateLabel: '',
                  timeLabel: '',
                  locationLabel: '',
                  isLoading: true,
                ),
                40.height,
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 24.h),
          child: Column(
            children: [
              _ButtonShimmer(height: 52.h, radius: AppStyle.radiusMd),
              12.height,
              _ButtonShimmer(height: 52.h, radius: AppStyle.radiusMd),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final invite = _invitation;
    final public = _publicInviter;
    final name = public?.name.trim().isNotEmpty == true
        ? public!.name.trim()
        : (invite?.inviterName ?? '');
    final moment = invite?.meetingDate ?? invite?.createdAt ?? DateTime.now();
    final dateLabel = DateFormat('d MMMM yyyy').format(moment);
    final timeLabel = DateFormat('HH:mm').format(moment);
    final place = invite?.meetingLocation?.trim();
    final locationLabel = (place != null && place.isNotEmpty)
        ? place
        : (invite?.meetingGeo != null
            ? AppConstant.pinnedLocation
            : AppConstant.fumbleLocationNotSet);

    return BaseScreenWidget(
      builder: (context) => ScaffoldContent(
        appBar: AppAppBar(
          title: AppConstant.brand,
          brandTitle: true,
          showBack: true,
          onBack: _busy ? null : pop,
        ),
        body: _loading
            ? _buildShimmerBody()
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _error!.toText(
                            textAlign: TextAlign.center,
                            color: AppColors.textSecondary,
                            fontSize: 15,
                          ),
                          20.height,
                          if (_error == AppConstant.verifyEmailBody)
                            PrimaryButton(
                              buttonName: 'Resend verification email',
                              onPressed: () async {
                                await ref
                                    .read(authServiceProvider)
                                    .sendEmailVerification();
                                showAppToast('Verification email sent');
                              },
                            ),
                          12.height,
                          PrimaryButton(
                            buttonName: 'Try again',
                            filled: false,
                            onPressed: _load,
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            children: [
                              ProfileCardHeader(
                                name: name,
                                eyebrow:
                                    AppConstant.halfFumbleStatusLabel.toUpperCase(),
                                photoUrl: public?.photoUrl ??
                                    invite?.inviterPhotoUrl,
                                bio: public?.bio,
                                phone: public?.sharePhone == true
                                    ? PhoneCountryField.formatDisplay(
                                        public?.phone,
                                      )
                                    : null,
                                hideBioWhenEmpty: true,
                                showEmail: false,
                                showContact: true,
                                showActions: public?.phone?.trim().isNotEmpty ==
                                    true,
                                emptyPhoneLabel: 'No phone number',
                                topSpacing: 8,
                              ),
                              24.height,
                              FumblePreviewMomentCard(
                                dateLabel: dateLabel,
                                timeLabel: timeLabel,
                                locationLabel: locationLabel,
                                locationPlaceholder: (place == null ||
                                        place.isEmpty) &&
                                    invite?.meetingGeo == null,
                                mapLocation: invite?.meetingGeo,
                              ),
                              if (invite?.personalNote?.trim().isNotEmpty ==
                                  true) ...[
                                16.height,
                                invite!.personalNote!.toText(
                                  fontSize: 14,
                                  color: AppColors.textTertiary,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              40.height,
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(24, 8, 24, 24.h),
                        child: Column(
                          children: [
                            PrimaryButton(
                              buttonName: AppConstant.acceptFumble,
                              radius: AppStyle.radiusMd,
                              onPressed: _busy ? null : _accept,
                            ),
                            12.height,
                            PrimaryButton(
                              buttonName: AppConstant.cancel,
                              filled: false,
                              radius: AppStyle.radiusMd,
                              onPressed: _busy ? null : _decline,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _ButtonShimmer extends StatelessWidget {
  const _ButtonShimmer({
    required this.height,
    required this.radius,
  });

  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.surfaceElevated,
      highlightColor: AppColors.textDisabled.withValues(alpha: 0.35),
      child: Container(
        width: double.infinity,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
