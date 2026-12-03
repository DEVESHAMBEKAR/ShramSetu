import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState;
import 'dart:async';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../features/customer/data/models/customer_profile.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../core/utils/uuid_util.dart';
import '../../../../core/services/auth_identity_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../shared/widgets/desktop_auth_shell.dart';
import '../../../../shared/widgets/google_sign_in_button.dart';
import '../../../../shared/widgets/responsive_web_shell.dart';
import '../../data/repositories/mock_auth_repository.dart';

class CustomerLoginScreen extends StatefulWidget {
  const CustomerLoginScreen({super.key});

  @override
  State<CustomerLoginScreen> createState() => _CustomerLoginScreenState();
}

class _CustomerLoginScreenState extends State<CustomerLoginScreen>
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
        if (_isGoogleLoading || pendingRole == 'CUSTOMER') {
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

  Future<String?> _resolveExistingPhoneRole(String phone) async {
    var role = await DI.userRepo.getUserRoleByPhone(phone);
    if (role == null) {
      final profile = await DI.userRepo.getCustomerProfileByPhone(phone);
      if (profile != null) role = 'CUSTOMER';
    }
    if (role == null && LocalStorageService.getBool('worker_registered_$phone') == true) {
      role = 'WORKER';
    }
    return role?.toUpperCase();
  }

  Future<void> _validatePhoneForMode(String phone) async {
    final existingRole = await _resolveExistingPhoneRole(phone);
    if (existingRole == 'WORKER') {
      throw Exception(
        'Access denied: This phone number is registered as a Worker Partner. Cross-portal access is not allowed — please use Partner Sign-in.',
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
          'No Customer account found for +91 $phone. Please tap Create Account to register first.',
        );
      }
    } else {
      if (existingRole == 'CUSTOMER') {
        throw Exception(
          'A Customer account already exists for +91 $phone. Please switch to Sign In.',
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
        final phone = PhoneNumberUtil.cleanIndianPhone(_phoneController.text);
        if (phone.length != 10) {
          throw Exception('Please enter a valid 10-digit mobile number.');
        }
        final existingRoleBeforeOtp = await _resolveExistingPhoneRole(phone);
        if (existingRoleBeforeOtp == 'WORKER') {
          throw Exception(
            'Access denied: This phone number is registered as a Worker Partner. Cross-portal access is not allowed — please use Partner Sign-in.',
          );
        }
        if (existingRoleBeforeOtp == 'ADMIN' ||
            existingRoleBeforeOtp == 'SUPER_ADMIN' ||
            existingRoleBeforeOtp == 'FEDERATION_ADMIN') {
          throw Exception(
            'Access denied: This phone number is registered as a Cooperative Administrator. Please use the Administrator portal to sign in.',
          );
        }

        final isValid = await DI.authRepo.verifyOtp(phone, otp);
        if (isValid) {
          final phoneRecord = await DI.userRepo.findUserByPhone(phone);
          final user = await DI.authRepo.getCurrentUser();
          final fallbackUuid = UuidUtil.toDeterministicUuid('phone_$phone');
          final phoneOwnerId = phoneRecord?['id']?.toString() ?? '';
          final userId = phoneOwnerId.isNotEmpty
              ? phoneOwnerId
              : (user?.id ?? fallbackUuid);

          // Authoritative cross-role & account-existence verification:
          final existingRole = await DI.userRepo.getUserRoleByPhone(phone) ??
              await DI.userRepo.getUserRole(userId) ??
              existingRoleBeforeOtp;

          if (existingRole != null) {
            final upper = existingRole.toUpperCase();
            if (upper == 'WORKER' || LocalStorageService.getBool('worker_registered_$phone') == true) {
              await DI.authRepo.logout();
              throw Exception(
                'Access denied: This phone number is registered as a Worker Partner. Please use the Worker portal to sign in.',
              );
            }
            if (upper == 'ADMIN' || upper == 'SUPER_ADMIN' || upper == 'FEDERATION_ADMIN') {
              await DI.authRepo.logout();
              throw Exception(
                'Access denied: This phone number is registered as a Cooperative Administrator. Please use the Administrator portal to sign in.',
              );
            }
            if (_isCreateAccountMode && upper == 'CUSTOMER') {
              await DI.authRepo.logout();
              throw Exception(
                'A Customer account already exists for +91 $phone. Please switch to Sign In.',
              );
            }
          } else if (!_isCreateAccountMode) {
            await DI.authRepo.logout();
            throw Exception(
              'No Customer account found for +91 $phone. Please tap Create Account to register first.',
            );
          }

          // 1. Load customer profile strictly for this phone / isolated ID
          CustomerProfile? profile = await DI.userRepo.getCustomerProfileByPhone(phone);
          if (profile == null && existingRole == 'CUSTOMER') {
            profile = await DI.userRepo.getCustomerProfile(userId);
          }

          final effectiveUserId = profile?.id ?? userId;
          LocalStorageService.setString('active_session_method', 'phone');
          LocalStorageService.setString('active_session_phone', phone);
          LocalStorageService.setString('active_session_role', 'CUSTOMER');
          LocalStorageService.setString('active_user_id', effectiveUserId);
          LocalStorageService.setString('active_customer_id', effectiveUserId);
          LocalStorageService.setString('user_role_$phone', 'CUSTOMER');

          // 2. Persist separate Customer record in public.users without touching other accounts
          try {
            final metaName = (user?.userMetadata?['full_name'] ?? user?.userMetadata?['name'])?.toString().trim();
            final existingRealName = (profile != null && profile.fullName.isNotEmpty && !profile.fullName.startsWith('User '))
                ? profile.fullName
                : (metaName != null && metaName.isNotEmpty && !metaName.startsWith('User ') ? metaName : null);
            await DI.userRepo.upsertUserProfile(
              userId: effectiveUserId,
              role: 'CUSTOMER',
              phone: phone,
              fullName: existingRealName,
            );
            await DI.userRepo.markPhoneVerified(
              userId: effectiveUserId,
              phone: phone,
            );
          } catch (e) {
            debugPrint('[CustomerLogin] Upsert non-critical: $e');
          }

          // 3. Enforce verified email + complete profile before Home access
          final isComplete = !_isCreateAccountMode &&
              ((profile?.isComplete == true) || await DI.userRepo.isProfileComplete(effectiveUserId));
          final identityStatus = await DI.userRepo.getIdentityVerificationStatus(effectiveUserId);

          if (mounted) {
            if (!isComplete) {
              Navigator.of(context).pushReplacementNamed('/customer/onboarding');
            } else if (!identityStatus.isDualVerified) {
              Navigator.of(context).pushReplacementNamed('/verify-identity');
            } else {
              Navigator.of(context).pushReplacementNamed('/customer/home');
            }
          }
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
        portalRole: 'CUSTOMER',
      );
      if (!mounted) return;

      if (resolution.needsPhoneVerification || resolution.needsEmailVerification) {
        if (resolution.isProfileComplete) {
          Navigator.of(context).pushNamedAndRemoveUntil('/verify-identity', (route) => false);
        } else {
          Navigator.of(context).pushNamedAndRemoveUntil('/customer/onboarding', (route) => false);
        }
      } else if (resolution.isProfileComplete) {
        Navigator.of(context).pushNamedAndRemoveUntil('/customer/home', (route) => false);
      } else {
        Navigator.of(context).pushNamedAndRemoveUntil('/customer/onboarding', (route) => false);
      }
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
      final success = await DI.authRepo.signInWithGoogle(role: 'CUSTOMER');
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
      await mockAuth.signInWithGoogle(role: 'CUSTOMER');
      final user = await mockAuth.getCurrentUser();
      if (user != null) {
        final userId = user.id;
        final profile = await DI.userRepo.getCustomerProfile(userId);
        final effectiveUserId = profile?.id ?? userId;
        final effectiveName = profile?.fullName ?? 'Rajesh Deshmukh';
        final effectivePhone = profile?.phone ?? '+91 98220 12345';
        try {
          await DI.userRepo.upsertUserProfile(
            userId: effectiveUserId,
            role: 'CUSTOMER',
            phone: profile?.phone ?? '+91 98220 12345',
            fullName: effectiveName,
          );
        } catch (_) {}
        if (effectivePhone.isNotEmpty) {
          LocalStorageService.setString('active_session_phone', effectivePhone);
        }
        LocalStorageService.setString('active_user_id', effectiveUserId);
        final isProfileComplete = await DI.userRepo.isProfileComplete(effectiveUserId);
        if (!mounted) return;
        if (isProfileComplete) {
          Navigator.of(context).pushNamedAndRemoveUntil('/customer/home', (route) => false);
        } else {
          Navigator.of(context).pushNamedAndRemoveUntil('/customer/onboarding', (route) => false);
        }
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
              portalTitle: 'ShramSetu',
              badgeText: 'CUSTOMER WEB PORTAL',
              headline: 'Book Verified Cooperative Pros with Escrow Safety.',
              subtitle:
                  'Compare union-vetted electricians, plumbers, and technicians nearby with transparent tariffs and zero middleman markup.',
              features: const [
                DesktopShowcaseFeature(
                  icon: Icons.verified_user_outlined,
                  title: 'FairMatch Verified Karigars',
                  subtitle: 'Every partner holds cooperative KYC & trade certification.',
                ),
                DesktopShowcaseFeature(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'Razorpay Gateway Escrow',
                  subtitle: 'Digital payments stay protected until OTP handshake completes.',
                ),
                DesktopShowcaseFeature(
                  icon: Icons.location_on_outlined,
                  title: 'Live Dispatch & Arrival OTP',
                  subtitle: 'Track arrival live and close jobs only after on-site verification.',
                ),
              ],
              showcaseFooter: Text(
                'Available across Android Mobile App & Desktop Web',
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
                  _buildEscrowProtectionCallout(),
                  const SizedBox(height: 20),
                  _buildActionCta(),
                  if (!_isOtpSent) ...[
                    const SizedBox(height: 16),
                    const OrDivider(),
                    const SizedBox(height: 16),
                    GoogleSignInButton(
                      onPressed: _handleGoogleSignIn,
                      isLoading: _isGoogleLoading,
                      label: 'Continue with Google',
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
                          _buildEscrowProtectionCallout(),
                          const SizedBox(height: 20),
                          _buildActionCta(),
                          if (!_isOtpSent) ...[
                            const SizedBox(height: 16),
                            const OrDivider(),
                            const SizedBox(height: 16),
                            GoogleSignInButton(
                              onPressed: _handleGoogleSignIn,
                              isLoading: _isGoogleLoading,
                              label: 'Continue with Google',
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
                  const Icon(Icons.verified_user, size: 14, color: AppColors.primary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      _isOtpSent ? 'Step 2 of 2: OTP Verification' : 'Step 1 of 2: Mobile Verification',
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
                        'ShramSetu',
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
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'OFFICIAL',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const Text(
                  'National Workers & Trade Cooperative',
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
              key: const Key('customer_sign_in_tab'),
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
              key: const Key('customer_create_account_tab'),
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
                ? 'Verify your number'
                : (_isCreateAccountMode ? 'Create Customer account' : 'Customer Sign-in'),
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
                ? 'Register a dedicated new customer profile with your mobile number and a 6-digit verification OTP.'
                : 'Sign in with your registered customer mobile number. New users should select Create Account above.',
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
            'MOBILE NUMBER',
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
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text("Didn't receive SMS?", style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.tertiaryContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.tertiaryFixed.withValues(alpha: 0.5)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.chat, size: 13, color: AppColors.onTertiaryContainer),
                    SizedBox(width: 4),
                    Text(
                      'Get on WhatsApp',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onTertiaryContainer,
                      ),
                    ),
                  ],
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
              key: const Key('customer_otp_hidden_field'),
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

  Widget _buildEscrowProtectionCallout() {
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
                  'Cooperative Escrow Protected',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onTertiaryContainer,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Protected under National Cooperative Data Charter. Your phone number is strictly encrypted with zero spam and never shared with 3rd parties.',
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
                          ? (_isCreateAccountMode ? 'Verify & Create Account' : 'Verify & Continue')
                          : (_isCreateAccountMode ? 'Send OTP & Create Account' : 'Send Verification OTP'),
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
          'By proceeding, you agree to the ShramSetu Terms & Worker Charter Privacy Policy.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant, height: 1.3),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () {
            Navigator.of(context).pushReplacementNamed('/login/worker');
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
                Icon(Icons.handshake, size: 14, color: AppColors.primary),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Are you a service partner? Switch to Partner Sign-in →',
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

