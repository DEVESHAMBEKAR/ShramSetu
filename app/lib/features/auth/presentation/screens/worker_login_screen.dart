import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState;
import 'dart:async';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../worker/data/models/worker_models.dart';
import '../../../worker/presentation/screens/worker_registration_screen.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../core/utils/uuid_util.dart';
import '../../../../core/services/auth_identity_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../shared/widgets/desktop_auth_shell.dart';
import '../../../../shared/widgets/google_sign_in_button.dart';
import '../../../../shared/widgets/responsive_web_shell.dart';
import '../../data/repositories/mock_auth_repository.dart';

class WorkerLoginScreen extends StatefulWidget {
  const WorkerLoginScreen({super.key});

  @override
  State<WorkerLoginScreen> createState() => _WorkerLoginScreenState();
}

class _WorkerLoginScreenState extends State<WorkerLoginScreen>
    with WidgetsBindingObserver {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final FocusNode _otpFocusNode = FocusNode();

  bool _isCreateAccountMode = false;
  bool _isOtpSent = false;
  bool _isLoading = false;
  bool _isGoogleLoading = false;
  bool _isResolvingOAuthCallback = false;
  String? _errorMessage;

  Timer? _countdownTimer;
  StreamSubscription<AuthState>? _authSub;
  int _secondsRemaining = 30;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSub = DI.authRepo.authStateChanges.listen((state) {
      if (state.event == AuthChangeEvent.signedIn || state.session != null) {
        final pendingRole =
            (LocalStorageService.getString('pending_google_auth_role') ?? '').toUpperCase();
        if (_isGoogleLoading || pendingRole == 'WORKER') {
          _completeGoogleSignInCallback();
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isGoogleLoading) {
      Future.delayed(const Duration(milliseconds: 900), () async {
        if (!mounted || !_isGoogleLoading) return;
        final user = await DI.authRepo.getCurrentUser();
        if (user != null) {
          await _completeGoogleSignInCallback();
        } else if (mounted) {
          setState(() => _isGoogleLoading = false);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _phoneController.dispose();
    _otpController.dispose();
    _otpFocusNode.dispose();
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _setAuthMode(bool createAccount) {
    if (_isCreateAccountMode == createAccount) return;
    _countdownTimer?.cancel();
    setState(() {
      _isCreateAccountMode = createAccount;
      _isOtpSent = false;
      _otpController.clear();
      _errorMessage = null;
    });
  }

  Future<String?> _resolveExistingPhoneRole(String cleanPhone) async {
    var role = await DI.userRepo.getUserRoleByPhone(cleanPhone);
    if (role == null && LocalStorageService.getBool('customer_is_complete_$cleanPhone') == true) {
      role = 'CUSTOMER';
    }
    if (role == null && LocalStorageService.getBool('worker_registered_$cleanPhone') == true) {
      role = 'WORKER';
    }
    return role?.toUpperCase();
  }

  Future<void> _validatePhoneForMode(String cleanPhone) async {
    final existingRole = await _resolveExistingPhoneRole(cleanPhone);
    if (existingRole == 'CUSTOMER') {
      throw Exception(
        'Access denied: This phone number is registered as a Customer. Cross-portal access is not allowed — please use Customer Sign-in.',
      );
    }
    if (existingRole == 'ADMIN' || existingRole == 'SUPER_ADMIN' || existingRole == 'FEDERATION_ADMIN') {
      throw Exception(
        'Access denied: This phone number is registered as a Cooperative Administrator. Please use the Administrator portal to sign in.',
      );
    }
    if (!_isCreateAccountMode) {
      if (existingRole == null) {
        throw Exception(
          'No Worker Partner account found for +91 $cleanPhone. Please tap Create Account to register as a Partner.',
        );
      }
    } else {
      if (existingRole == 'WORKER') {
        throw Exception(
          'A Worker Partner account already exists for +91 $cleanPhone. Please switch to Sign In.',
        );
      }
    }
  }

  void _startCountdown() {
    setState(() => _secondsRemaining = 30);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        setState(() => _secondsRemaining--);
      } else {
        timer.cancel();
      }
    });
  }

  Future<void> _handlePrimaryAction() async {
    setState(() {
      _errorMessage = null;
      _isLoading = true;
    });

    try {
      if (!_isOtpSent) {
        final phone = PhoneNumberUtil.cleanIndianPhone(_phoneController.text);
        if (phone.length != 10) {
          throw Exception('Please enter a valid 10-digit mobile number.');
        }
        await _validatePhoneForMode(phone);
        await DI.authRepo.sendOtp(phone);
        setState(() {
          _isOtpSent = true;
          _isLoading = false;
        });
        _startCountdown();
        Future.delayed(const Duration(milliseconds: 100), () {
          _otpFocusNode.requestFocus();
        });
      } else {
        final otp = _otpController.text.trim();
        if (otp.length != 6) {
          throw Exception('Please enter the 6-digit OTP code.');
        }
        final cleanPhone = PhoneNumberUtil.cleanIndianPhone(_phoneController.text);
        if (cleanPhone.length != 10) {
          throw Exception('Please enter a valid 10-digit mobile number.');
        }
        final existingRoleBeforeOtp = await _resolveExistingPhoneRole(cleanPhone);
        if (existingRoleBeforeOtp == 'CUSTOMER') {
          throw Exception(
            'Access denied: This phone number is registered as a Customer. Cross-portal access is not allowed — please use Customer Sign-in.',
          );
        }
        if (existingRoleBeforeOtp == 'ADMIN' ||
            existingRoleBeforeOtp == 'SUPER_ADMIN' ||
            existingRoleBeforeOtp == 'FEDERATION_ADMIN') {
          throw Exception(
            'Access denied: This phone number is registered as a Cooperative Administrator. Please use the Administrator portal to sign in.',
          );
        }

        final isValid = await DI.authRepo.verifyOtp(cleanPhone, otp);
        if (isValid) {
          final phoneRecord = await DI.userRepo.findUserByPhone(cleanPhone);
          final user = await DI.authRepo.getCurrentUser();
          final fallbackUuid = UuidUtil.toDeterministicUuid('phone_$cleanPhone');
          final phoneOwnerId = phoneRecord?['id']?.toString() ?? '';
          final userId = phoneOwnerId.isNotEmpty
              ? phoneOwnerId
              : (user?.id ?? fallbackUuid);

          // Authoritative cross-role & account-existence verification:
          final existingRole = await DI.userRepo.getUserRoleByPhone(cleanPhone) ??
              await DI.userRepo.getUserRole(userId) ??
              existingRoleBeforeOtp;

          if (existingRole != null) {
            final upper = existingRole.toUpperCase();
            if (upper == 'CUSTOMER' || LocalStorageService.getBool('customer_is_complete_$cleanPhone') == true) {
              await DI.authRepo.logout();
              throw Exception(
                'Access denied: This phone number is registered as a Customer. Please use the Customer portal to sign in.',
              );
            }
            if (upper == 'ADMIN' || upper == 'SUPER_ADMIN' || upper == 'FEDERATION_ADMIN') {
              await DI.authRepo.logout();
              throw Exception(
                'Access denied: This phone number is registered as a Cooperative Administrator. Please use the Administrator portal to sign in.',
              );
            }
            if (_isCreateAccountMode && upper == 'WORKER') {
              await DI.authRepo.logout();
              throw Exception(
                'A Worker Partner account already exists for +91 $cleanPhone. Please switch to Sign In.',
              );
            }
          } else if (!_isCreateAccountMode) {
            await DI.authRepo.logout();
            throw Exception(
              'No Worker Partner account found for +91 $cleanPhone. Please tap Create Account to register as a Partner.',
            );
          }

          LocalStorageService.setString('active_session_method', 'phone');
          LocalStorageService.setString('active_session_phone', cleanPhone);
          LocalStorageService.setString('active_session_role', 'WORKER');
          LocalStorageService.setString('active_user_id', userId);
          LocalStorageService.setString('active_worker_id', userId);
          LocalStorageService.setString('user_role_$cleanPhone', 'WORKER');

          try {
            await DI.userRepo.upsertUserProfile(
              userId: userId,
              role: 'WORKER',
              phone: cleanPhone,
            );
          } catch (e) {
            debugPrint('[WorkerLogin] Upsert non-critical: $e');
          }

          // Enforce verified phone tracking & route cleanly
          try {
            await DI.userRepo.markPhoneVerified(userId: userId, phone: cleanPhone);
          } catch (_) {}
          final WorkerProfile profile = await DI.workerRepo.getWorkerProfile(userId);
          final docs = await DI.workerRepo.getVerificationDocuments(profile.id);
          final identityStatus = await DI.userRepo.getIdentityVerificationStatus(userId);

          _routeWorkerAfterAuth(profile, docs, cleanPhone: cleanPhone, isDualVerified: identityStatus.isDualVerified);
        } else {
          throw Exception('Invalid OTP. Please check the code sent to your number.');
        }
      }
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  void _routeWorkerAfterAuth(
    WorkerProfile profile,
    List<dynamic> docs, {
    String? cleanPhone,
    bool isDualVerified = true,
  }) {
    if (!mounted) return;

    final phone = cleanPhone ?? PhoneNumberUtil.cleanIndianPhone(profile.phone);
    final hasCompletedRegistration = AuthIdentityService.instance.isWorkerRegistrationComplete(
      profile: profile,
      docs: docs,
      userId: profile.id,
      phone: phone,
    );

    if (!hasCompletedRegistration) {
      Navigator.of(context).pushNamedAndRemoveUntil('/worker/registration', (route) => false);
    } else if (!isDualVerified) {
      Navigator.of(context).pushNamedAndRemoveUntil('/verify-identity', (route) => false);
    } else if (profile.verificationStatus == VerificationStatus.approved) {
      Navigator.of(context).pushNamedAndRemoveUntil('/worker/dashboard', (route) => false);
    } else if (profile.verificationStatus == VerificationStatus.changesRequired) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => WorkerRegistrationScreen(
            isResubmission: true,
            changeRequestReason: profile.verificationRemarks ?? profile.rejectionReason ?? 'Federation administrator requested updates to your documents.',
          ),
        ),
        (route) => false,
      );
    } else {
      // Pending review, in-queue, underReview, or rejected/suspended:
      // Strictly gate unapproved workers to under-verification screen
      Navigator.of(context).pushNamedAndRemoveUntil('/worker/under-verification', (route) => false);
    }
  }

  void _handleEditPhone() {
    setState(() {
      _isOtpSent = false;
      _otpController.clear();
      _errorMessage = null;
    });
    _countdownTimer?.cancel();
  }

  Future<void> _completeGoogleSignInCallback() async {
    if (_isResolvingOAuthCallback) return;
    _isResolvingOAuthCallback = true;
    try {
      final user = await DI.authRepo.getCurrentUser();
      if (user == null) return;
      final resolution = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: user,
        portalRole: 'WORKER',
      );
      if (!mounted) return;

      final WorkerProfile worker = await DI.workerRepo.getWorkerProfile(resolution.effectiveUserId);
      final docs = await DI.workerRepo.getVerificationDocuments(worker.id);
      final dualOk = !resolution.needsPhoneVerification && !resolution.needsEmailVerification;
      _routeWorkerAfterAuth(
        worker,
        docs,
        cleanPhone: PhoneNumberUtil.cleanIndianPhone(resolution.phone),
        isDualVerified: dualOk,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isGoogleLoading = false;
        });
      }
    } finally {
      _isResolvingOAuthCallback = false;
      if (mounted && _isGoogleLoading) {
        setState(() => _isGoogleLoading = false);
      }
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });

    try {
      final success = await DI.authRepo.signInWithGoogle(role: 'WORKER');
      if (!success) {
        if (mounted) setState(() => _isGoogleLoading = false);
        return;
      }

      await _completeGoogleSignInCallback();
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isGoogleLoading = false;
        });
        if (e.toString().contains('Google Sign-In is not enabled')) {
          _showGoogleSetupDialog(context);
        }
      }
    } finally {
      if (mounted && _isGoogleLoading) {
        setState(() => _isGoogleLoading = false);
      }
    }
  }

  void _showGoogleSetupDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            GoogleLogoIcon(size: 24),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Google Sign-In Setup',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Color(0xFFB45309), size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Google Provider is not enabled in your Supabase project yet.',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'To enable real Google authentication in Supabase:\n'
              '1. Open Supabase Dashboard → Authentication → Providers → Google\n'
              '2. Toggle "Enable Sign in with Google" to ON\n'
              '3. Enter your Google Client ID & Secret from Google Cloud Console\n'
              '4. Add the Supabase callback URI in Google Cloud Console.\n\n'
              'For development and testing, you can continue with a Demo Google Profile below.',
              style: TextStyle(fontSize: 12, color: Color(0xFF4B5563), height: 1.45),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Use Mobile OTP'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _handleDemoGoogleSignIn();
            },
            child: const Text('Continue with Demo Google Profile'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleDemoGoogleSignIn() async {
    setState(() {
      _isGoogleLoading = true;
      _errorMessage = null;
    });
    try {
      final mockAuth = MockAuthRepository();
      await mockAuth.signInWithGoogle(role: 'WORKER');
      final user = await mockAuth.getCurrentUser();
      if (user != null) {
        final userId = user.id;
        const effectiveName = 'Ramesh Kumar';
        try {
          await DI.userRepo.upsertUserProfile(
            userId: userId,
            role: 'WORKER',
            phone: '+91 98765 43210',
            fullName: effectiveName,
          );
        } catch (_) {}

        final WorkerProfile worker = await DI.workerRepo.getWorkerProfile(userId);
        final docs = await DI.workerRepo.getVerificationDocuments(worker.id);

        _routeWorkerAfterAuth(worker, docs);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isGoogleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 880) {
            return DesktopAuthPortalShell(
              topBar: _buildTopNav(),
              portalTitle: 'ShramSetu Partner',
              badgeText: 'ARTISAN GUILD DESKTOP',
              gradientColors: const [
                Color(0xFF082A3A),
                AppColors.primary,
                Color(0xFF145369),
              ],
              headline: 'Direct Karigar Bookings & 100% Union-Protected Earnings.',
              subtitle:
                  'Manage dispatch orders, hardware parts billing, bank payouts with UTR verification, and your Digital Worker ID from desktop or phone.',
              features: const [
                DesktopShowcaseFeature(
                  icon: Icons.currency_rupee,
                  title: '0% Commission Deduction',
                  subtitle: 'Keep 100% of verified service tariffs & parts billed on site.',
                ),
                DesktopShowcaseFeature(
                  icon: Icons.badge_outlined,
                  title: 'Official QR Worker ID Card',
                  subtitle: 'Instant cooperative federation credentialing & live verification.',
                ),
                DesktopShowcaseFeature(
                  icon: Icons.account_balance_outlined,
                  title: 'Weekly Gateway UTR Settlements',
                  subtitle: 'Verified bank disbursements tracked end-to-end by your federation.',
                ),
              ],
              showcaseFooter: Text(
                'Zero middleman fees • Backed by your District Cooperative Federation',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              formContent: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeadingSection(),
                  if (_errorMessage != null) _buildErrorBanner(),
                  _buildMobileInputCard(),
                  if (_isOtpSent) _buildOtpVerificationCard(),
                  const SizedBox(height: 12),
                  _buildUnionProtectionCallout(),
                  const SizedBox(height: 20),
                  _buildActionCta(),
                  if (!_isOtpSent) ...[
                    const SizedBox(height: 16),
                    const OrDivider(),
                    const SizedBox(height: 16),
                    GoogleSignInButton(
                      onPressed: _handleGoogleSignIn,
                      isLoading: _isGoogleLoading,
                      label: 'Sign in with Google as Partner',
                    ),
                  ],
                  const SizedBox(height: 16),
                  _buildAlternativeModeSwitch(),
                ],
              ),
            );
          }

          return ResponsiveTabletCardWrapper(
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopNav(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.marginMobile,
                        vertical: AppSpacing.spacingSm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildBrandingHeader(),
                          _buildHeadingSection(),
                          if (_errorMessage != null) _buildErrorBanner(),
                          _buildMobileInputCard(),
                          if (_isOtpSent) _buildOtpVerificationCard(),
                          const SizedBox(height: 12),
                          _buildUnionProtectionCallout(),
                          const SizedBox(height: 20),
                          _buildActionCta(),
                          if (!_isOtpSent) ...[
                            const SizedBox(height: 16),
                            const OrDivider(),
                            const SizedBox(height: 16),
                            GoogleSignInButton(
                              onPressed: _handleGoogleSignIn,
                              isLoading: _isGoogleLoading,
                              label: 'Sign in with Google as Partner',
                            ),
                          ],
                          const SizedBox(height: 16),
                          _buildAlternativeModeSwitch(),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopNav() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.marginMobile,
        vertical: 8,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () {
              if (_isOtpSent) {
                _handleEditPhone();
              } else if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                Navigator.of(context).pushReplacementNamed('/');
              }
            },
            icon: const Icon(Icons.arrow_back, color: AppColors.primary),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              elevation: 0,
              side: const BorderSide(color: AppColors.outlineVariant),
            ),
          ),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.engineering, size: 14, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      _isOtpSent ? 'Partner Auth: Step 2/2' : 'Partner Portal: Step 1/2',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrandingHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.6)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            padding: const EdgeInsets.all(4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/images/logo.jpg',
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'ShramSetu Partner',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppColors.primary,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.tertiaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'GUILD',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: AppColors.onTertiaryContainer,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const Text(
                  'Karigar Login & Trade Union Escrow Hub',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthModeTabs() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              key: const Key('worker_sign_in_tab'),
              onTap: () => _setAuthMode(false),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: !_isCreateAccountMode ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Sign In',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: !_isCreateAccountMode ? Colors.white : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              key: const Key('worker_create_account_tab'),
              onTap: () => _setAuthMode(true),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _isCreateAccountMode ? AppColors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Create Account',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: _isCreateAccountMode ? Colors.white : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadingSection() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildAuthModeTabs(),
          Text(
            _isOtpSent
                ? 'Verify partner mobile'
                : (_isCreateAccountMode ? 'Create Partner Account' : 'Partner Sign-in'),
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _isCreateAccountMode
                ? 'Register a new separate Karigar Partner account with your phone number to submit KYC and receive bookings.'
                : 'Enter your union-registered partner phone number. New partners should select Create Account above.',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    final msg = _errorMessage ?? '';
    final suggestCreate = msg.contains('Create Account');
    final suggestSignIn = msg.contains('switch to Sign In');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline, color: AppColors.error, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(fontSize: 12, color: AppColors.error, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (suggestCreate || suggestSignIn) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => _setAuthMode(suggestCreate),
              child: Text(
                suggestCreate ? '→ Switch to Create Account' : '→ Switch to Sign In',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileInputCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PARTNER PHONE NUMBER',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.onSurfaceVariant,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 50,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                // Indian Tricolor indicator
                Container(
                  width: 20,
                  height: 14,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    border: Border.all(color: AppColors.outlineVariant),
                  ),
                  child: Column(
                    children: [
                      Expanded(child: Container(color: AppColors.flagSaffron)),
                      Expanded(
                        child: Container(
                          color: Colors.white,
                          alignment: Alignment.center,
                          child: const Icon(Icons.circle, size: 3, color: AppColors.flagNavy),
                        ),
                      ),
                      Expanded(child: Container(color: AppColors.flagGreen)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  '+91',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                const VerticalDivider(width: 1, indent: 12, endIndent: 12, color: AppColors.outlineVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _phoneController,
                    readOnly: _isOtpSent,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      IndianPhoneNumberFormatter(),
                    ],
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      letterSpacing: 1.5,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: '98231 45890',
                      hintStyle: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppColors.outline,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ),
                if (_phoneController.text.length >= 10)
                  Container(
                    width: 22,
                    height: 22,
                    decoration: const BoxDecoration(
                      color: AppColors.tertiaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, size: 14, color: AppColors.onTertiaryContainer),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpVerificationCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Text('OTP sent to ', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                  Text(
                    '+91 ${_phoneController.text}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: _handleEditPhone,
                child: const Text(
                  'Edit',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildOtpInputBoxes(),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.outlineVariant),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.schedule, size: 14, color: AppColors.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text(
                    _secondsRemaining > 0 ? 'Resend OTP in 00:${_secondsRemaining.toString().padLeft(2, '0')}s' : 'Code expired',
                    style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                  ),
                ],
              ),
              GestureDetector(
                onTap: _secondsRemaining == 0
                    ? () {
                        DI.authRepo.sendOtp(_phoneController.text.trim());
                        _startCountdown();
                      }
                    : null,
                child: Text(
                  'Resend via SMS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: _secondsRemaining == 0 ? AppColors.primary : AppColors.outline,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOtpInputBoxes() {
    return Stack(
      children: [
        Positioned.fill(
          child: Opacity(
            opacity: 0.0,
            child: TextField(
              key: const Key('worker_otp_hidden_field'),
              controller: _otpController,
              focusNode: _otpFocusNode,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onChanged: (val) {
                setState(() {});
                if (val.length == 6) {
                  _handlePrimaryAction();
                }
              },
            ),
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _otpFocusNode.requestFocus(),
          child: Row(
            children: List.generate(6, (index) {
              final text = _otpController.text;
              final isFocused = _otpFocusNode.hasFocus && text.length == index;
              final hasValue = text.length > index;
              final char = hasValue ? text[index] : '';

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: index < 5 ? 8 : 0),
                  child: Container(
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isFocused ? AppColors.primary : AppColors.outlineVariant,
                        width: isFocused ? 2 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: hasValue
                        ? Text(
                            char,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          )
                        : (isFocused
                            ? Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : null),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildUnionProtectionCallout() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.tertiaryContainer.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.onTertiaryContainer.withValues(alpha: 0.2)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield, size: 16, color: AppColors.onTertiaryContainer),
          SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '100% Direct Karigar Payout Guarantee',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onTertiaryContainer,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Zero middleman deduction. Union escrow directly settles earnings to your linked bank account upon job completion OTP signoff.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.onTertiaryContainer,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCta() {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _handlePrimaryAction,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
        child: _isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      _isOtpSent
                          ? (_isCreateAccountMode ? 'Verify & Create Partner Account' : 'Verify & Open Partner Hub')
                          : (_isCreateAccountMode ? 'Send OTP & Create Partner' : 'Send Partner OTP'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward, size: 18),
                ],
              ),
      ),
    );
  }

  Widget _buildAlternativeModeSwitch() {
    return Column(
      children: [
        const Text(
          'Looking to book home services?',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            Navigator.of(context).pushReplacementNamed('/login/customer');
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.home_repair_service, size: 14, color: AppColors.primary),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Switch to Customer Sign-in →',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () {
            Navigator.of(context).pushNamed('/login/admin');
          },
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.admin_panel_settings_outlined, size: 14, color: AppColors.secondary),
              SizedBox(width: 5),
              Flexible(
                child: Text(
                  'Federation Official? Admin Console Sign-in →',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

