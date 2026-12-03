import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/services/auth_identity_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../shared/widgets/desktop_auth_shell.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../../../shared/widgets/verified_contact_field.dart';
import '../../../worker/data/models/worker_models.dart';

/// Mandatory post-sign-in gate enforcing that BOTH primary identity credentials
/// (10-digit mobile number AND personal email address) are added and OTP-verified.
class IdentityVerificationScreen extends StatefulWidget {
  final String? roleOverride;
  const IdentityVerificationScreen({super.key, this.roleOverride});

  @override
  State<IdentityVerificationScreen> createState() =>
      _IdentityVerificationScreenState();
}

class _IdentityVerificationScreenState
    extends State<IdentityVerificationScreen> {
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();

  bool _isLoading = true;
  String? _loadError;
  String _userId = '';
  String _role = 'CUSTOMER';
  bool _phoneVerified = false;
  bool _emailVerified = false;

  @override
  void initState() {
    super.initState();
    _loadIdentity();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _loadIdentity() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final user = await DI.authRepo.getCurrentUser();
      final activeId = LocalStorageService.getString('active_user_id') ?? user?.id ?? '';
      if (activeId.isEmpty) {
        throw Exception('No active session found. Please sign in again.');
      }

      final status = await DI.userRepo.getIdentityVerificationStatus(activeId);
      final resolvedRole = (widget.roleOverride ??
              status.role ??
              LocalStorageService.getString('active_session_role') ??
              'CUSTOMER')
          .toUpperCase();
      LocalStorageService.setString('active_session_role', resolvedRole);

      // This standalone verification gate is strictly for ALREADY registered
      // accounts; new users/workers verify both phone & email inside their
      // registration / onboarding form instead.
      if (resolvedRole == 'WORKER') {
        final WorkerProfile profile = await DI.workerRepo.getWorkerProfile(activeId);
        final docs = await DI.workerRepo.getVerificationDocuments(profile.id);
        final hasRegistered = AuthIdentityService.instance.isWorkerRegistrationComplete(
          profile: profile,
          docs: docs,
          userId: activeId,
          phone: status.phone ?? profile.phone,
        );
        if (!hasRegistered && mounted) {
          Navigator.of(context).pushReplacementNamed('/worker/registration');
          return;
        }
      } else if (resolvedRole == 'CUSTOMER') {
        final isComplete = await DI.userRepo.isProfileComplete(activeId);
        if (!isComplete && mounted) {
          Navigator.of(context).pushReplacementNamed('/customer/onboarding');
          return;
        }
      }

      final cleanPhone = PhoneNumberUtil.cleanIndianPhone(status.phone ?? '');
      final phoneOk = status.phoneVerified && status.hasValidPhone;
      var emailOk = status.emailVerified && status.hasRealEmail;
      if (!emailOk && status.hasRealEmail) {
        final isGoogleSession =
            await DI.authRepo.hasVerifiedGoogleEmailSession(status.email!);
        if (isGoogleSession) {
          await DI.userRepo.markEmailVerified(
            userId: activeId,
            email: status.email!,
          );
          emailOk = true;
        }
      }

      if (!mounted) return;
      _userId = activeId;
      _role = resolvedRole;
      _phoneVerified = phoneOk;
      _emailVerified = emailOk;

      if (phoneOk && emailOk) {
        await _continueAfterVerification();
        return;
      }

      setState(() {
        _phoneController.text = cleanPhone.isNotEmpty ? cleanPhone : (status.phone ?? '');
        _emailController.text = status.hasRealEmail ? (status.email ?? '') : '';
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e.toString().replaceAll('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _continueAfterVerification() async {
    if (!(_phoneVerified && _emailVerified)) return;

    if (_role == 'WORKER') {
      final WorkerProfile profile = await DI.workerRepo.getWorkerProfile(_userId);
      final docs = await DI.workerRepo.getVerificationDocuments(profile.id);
      final hasCompletedRegistration = (profile.name.isNotEmpty &&
              !profile.name.startsWith('Artisan') &&
              !profile.name.startsWith('User ') &&
              (docs.isNotEmpty ||
                  (profile.trade != null && profile.trade!.isNotEmpty) ||
                  profile.verificationStatus != VerificationStatus.notSubmitted)) ||
          LocalStorageService.getBool('worker_registered_$_userId') == true;
      if (!mounted) return;
      if (!hasCompletedRegistration) {
        Navigator.of(context).pushReplacementNamed('/worker/registration');
      } else if (profile.verificationStatus == VerificationStatus.approved) {
        Navigator.of(context).pushReplacementNamed('/worker/dashboard');
      } else {
        Navigator.of(context).pushReplacementNamed('/worker/under-verification');
      }
      return;
    }

    final isComplete = await DI.userRepo.isProfileComplete(_userId);
    if (!mounted) return;
    if (isComplete) {
      Navigator.of(context).pushReplacementNamed('/customer/home');
    } else {
      Navigator.of(context).pushReplacementNamed('/customer/onboarding');
    }
  }

  Future<void> _onChannelVerified({bool isPhone = false, bool isEmail = false}) async {
    setState(() {
      if (isPhone) _phoneVerified = true;
      if (isEmail) _emailVerified = true;
    });
    if (_phoneVerified && _emailVerified) {
      await _continueAfterVerification();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _phoneVerified && _emailVerified;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Image.asset('assets/images/logo.jpg', height: 28, width: 28, fit: BoxFit.contain),
            const SizedBox(width: AppSpacing.spacingXs),
            Flexible(
              child: Text(
                'Verify Primary Identity',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleLg.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await DI.authRepo.logout();
              if (!context.mounted) return;
              Navigator.of(context).pushNamedAndRemoveUntil(
                _role == 'WORKER' ? '/login/worker' : '/login/customer',
                (route) => false,
              );
            },
            icon: const Icon(Icons.logout, size: 16),
            label: const Text('Switch Account'),
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const AppLoadingView(message: 'Checking verified email & mobile status...')
            : _loadError != null
                ? AppErrorView(
                    title: 'Session Verification Error',
                    message: _loadError,
                    onRetry: _loadIdentity,
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final verificationCard = Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceContainerLowest,
                          borderRadius: AppRadius.radiusXl,
                          border: Border.all(color: AppColors.outlineVariant),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.verified_user, color: AppColors.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Both Mobile & Email Must Be Verified',
                                    style: AppTypography.titleMd.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'ShramSetu requires both a verified 10-digit mobile number and a verified email address as primary identifiers so you can seamlessly sign in with either method.',
                              style: AppTypography.bodySm.copyWith(
                                color: AppColors.onSurfaceVariant,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.spacingLg),
                            VerifiedContactField(
                              kind: ContactChannelKind.phone,
                              controller: _phoneController,
                              userId: _userId,
                              role: _role,
                              isVerified: _phoneVerified,
                              labelText: 'Primary Mobile Number *',
                              hintText: 'e.g. 9876543210',
                              onVerifiedChanged: (_) {
                                _onChannelVerified(isPhone: true);
                              },
                            ),
                            const SizedBox(height: AppSpacing.spacingMd),
                            VerifiedContactField(
                              kind: ContactChannelKind.email,
                              controller: _emailController,
                              userId: _userId,
                              role: _role,
                              linkedPhone: _phoneController.text,
                              isVerified: _emailVerified,
                              labelText: 'Primary Email Address *',
                              hintText: 'e.g. name@gmail.com',
                              onVerifiedChanged: (_) {
                                _onChannelVerified(isEmail: true);
                              },
                            ),
                            const SizedBox(height: AppSpacing.spacingLg),
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: AppColors.onPrimary,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: AppRadius.radiusLg,
                                  ),
                                ),
                                onPressed: isReady ? _continueAfterVerification : null,
                                icon: const Icon(Icons.arrow_forward),
                                label: Text(
                                  isReady
                                      ? 'Continue to Account'
                                      : 'Verify Both Email & Mobile to Continue',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );

                      if (constraints.maxWidth >= 880) {
                        return DesktopAuthPortalShell(
                          portalTitle: 'ShramSetu Identity',
                          badgeText: 'DUAL-FACTOR ACCOUNT SECURITY',
                          headline: 'Link Your Verified Phone & Google Email.',
                          subtitle:
                              'Protect your bookings, cooperative payouts, and account recovery across desktop web and Android mobile.',
                          features: const [
                            DesktopShowcaseFeature(
                              icon: Icons.phone_android_outlined,
                              title: 'OTP-Verified Mobile Number',
                              subtitle: 'Receives booking alerts, arrival OTPs, and SMS dispatches.',
                            ),
                            DesktopShowcaseFeature(
                              icon: Icons.mark_email_read_outlined,
                              title: 'Verified Google / Personal Email',
                              subtitle: 'Enables seamless single-click Google account login.',
                            ),
                          ],
                          formContent: verificationCard,
                        );
                      }

                      return SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSpacing.marginMobile),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: verificationCard,
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
