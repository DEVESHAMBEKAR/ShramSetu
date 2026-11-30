import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import 'package:app/core/config/dependency_injection.dart';
import '../../../../core/services/auth_identity_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../worker/data/models/worker_models.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  AnimationController? _auroraController;
  AnimationController? _floatController;
  AnimationController? _ringController;
  AnimationController? _progressController;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _auroraController = AnimationController(
        vsync: this,
        duration: const Duration(seconds: 7),
      )..repeat(reverse: true);

      _floatController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 4500),
      )..repeat(reverse: true);

      _ringController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 3400),
      )..repeat();

      _progressController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2200),
      )..repeat();
    }
    _checkSession();
  }

  @override
  void dispose() {
    _auroraController?.dispose();
    _floatController?.dispose();
    _ringController?.dispose();
    _progressController?.dispose();
    super.dispose();
  }

  Future<void> _checkSession() async {
    // Run auth lookup in parallel with a brief brand reveal instead of blocking 2s first
    final results = await Future.wait<dynamic>([
      Future<void>.delayed(const Duration(milliseconds: 450)),
      DI.authRepo.getCurrentUser().timeout(const Duration(seconds: 6), onTimeout: () => null),
    ]);

    if (!mounted) return;

    final user = results[1] as dynamic;
    if (user != null) {
      DI.notificationService.registerDeviceToken(userId: user.id);

      final pendingGoogleRole = LocalStorageService.getString('pending_google_auth_role')?.toUpperCase();
      final incomingAuthRole = Uri.base.queryParameters['auth_role']?.toUpperCase() ?? pendingGoogleRole;
      final userEmail = (user.email?.toString() ?? '').trim().toLowerCase();
      final isOAuthEmailSession = userEmail.isNotEmpty && !userEmail.endsWith('@shramsetu.internal');

      if (isOAuthEmailSession && (incomingAuthRole == 'CUSTOMER' || incomingAuthRole == 'WORKER')) {
        try {
          final res = await AuthIdentityService.instance.resolveGoogleSignIn(
            user: user,
            portalRole: incomingAuthRole!,
          );
          if (!mounted) return;
          if (res.role == 'CUSTOMER') {
            if (res.needsPhoneVerification || res.needsEmailVerification) {
              Navigator.of(context).pushReplacementNamed(
                res.isProfileComplete ? '/verify-identity' : '/customer/onboarding',
              );
            } else if (res.isProfileComplete) {
              Navigator.of(context).pushReplacementNamed('/customer/home');
            } else {
              Navigator.of(context).pushReplacementNamed('/customer/onboarding');
            }
          } else {
            if (res.needsPhoneVerification || res.needsEmailVerification) {
              Navigator.of(context).pushReplacementNamed(
                res.isWorkerRegistered ? '/verify-identity' : '/worker/registration',
              );
            } else if (!res.isWorkerRegistered) {
              Navigator.of(context).pushReplacementNamed('/worker/registration');
            } else if (res.workerStatus == 'ACTIVE') {
              Navigator.of(context).pushReplacementNamed('/worker/dashboard');
            } else {
              Navigator.of(context).pushReplacementNamed('/worker/under-verification');
            }
          }
          return;
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(e.toString().replaceAll('Exception: ', '')),
                backgroundColor: AppColors.error,
              ),
            );
            Navigator.of(context).pushReplacementNamed(
              incomingAuthRole == 'WORKER' ? '/login/worker' : '/login/customer',
            );
          }
          return;
        }
      }

      Map<String, dynamic>? emailOwner;
      if (isOAuthEmailSession) {
        emailOwner = await DI.userRepo.findUserByEmail(userEmail);
      }
      final String authoritativeUserId =
          (emailOwner?['id']?.toString().isNotEmpty == true)
              ? emailOwner!['id'].toString()
              : user.id.toString();

      String? role = (emailOwner?['role']?.toString().trim().isNotEmpty == true)
          ? emailOwner!['role'].toString().trim().toUpperCase()
          : await DI.userRepo.getUserRole(authoritativeUserId);
      if (role == null && isOAuthEmailSession) {
        role = await DI.userRepo.getUserRoleByEmail(userEmail);
      }
      role ??= (user.appMetadata['role'] ??
              user.userMetadata?['role'] ??
              LocalStorageService.getString('active_session_role'))
          ?.toString()
          .trim()
          .toUpperCase();
      final isRealAdmin = (user.email?.toLowerCase() == 'admin@shramsetu.in' || (user.email?.toLowerCase().contains('admin@') ?? false));

      if (emailOwner != null && authoritativeUserId.isNotEmpty) {
        LocalStorageService.setString('active_user_id', authoritativeUserId);
        LocalStorageService.setString('active_session_method', 'google');
        LocalStorageService.setString('active_session_email', userEmail);
        if (role != null && role.isNotEmpty) {
          LocalStorageService.setString('active_session_role', role);
        }
        final ownerPhone = emailOwner['phone']?.toString().trim() ?? '';
        if (ownerPhone.isNotEmpty) {
          LocalStorageService.setString('active_session_phone', ownerPhone);
        }
      }

      // If user has no database role (or is erroneously set to ADMIN for a non-admin email), provision user
      if (role == null || (role == 'ADMIN' && !isRealAdmin)) {
        final effectiveRole = incomingAuthRole ?? 'CUSTOMER';
        final effectiveName = (user.userMetadata?['full_name'] ??
                user.userMetadata?['name'] ??
                (effectiveRole == 'WORKER' ? 'Artisan' : 'Customer'))
            .toString();
        try {
          await DI.userRepo.upsertUserProfile(
            userId: authoritativeUserId,
            role: effectiveRole,
            phone: user.phone ?? '',
            fullName: effectiveName,
          );
          role = effectiveRole;
        } catch (e) {
          debugPrint('[SplashScreen] OAuth upsert note: $e');
        }
      } else {
        // Verify public.users row exists even if role was cached from session
        try {
          final profile = emailOwner ?? await DI.userRepo.getUserProfile(authoritativeUserId);
          if (profile == null) {
            await DI.userRepo.upsertUserProfile(
              userId: authoritativeUserId,
              role: role,
              phone: user.phone ?? '',
              fullName: user.userMetadata?['full_name'] ?? user.userMetadata?['name'],
            );
          }
        } catch (_) {}
      }

      if (mounted) {
        // Cross-role protection if accessing via role-specific portal
        if (incomingAuthRole != null && role != null) {
          if (incomingAuthRole == 'CUSTOMER' && role == 'WORKER') {
            await DI.authRepo.logout();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Access denied: This account is registered as a Worker Partner. Please use the Worker portal.'),
                  backgroundColor: AppColors.error,
                ),
              );
              Navigator.of(context).pushReplacementNamed('/login/worker');
            }
            return;
          } else if (incomingAuthRole == 'WORKER' && role == 'CUSTOMER') {
            await DI.authRepo.logout();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Access denied: This account is registered as a Customer. Please use the Customer portal.'),
                  backgroundColor: AppColors.error,
                ),
              );
              Navigator.of(context).pushReplacementNamed('/login/customer');
            }
            return;
          }
        }

        if (role == 'CUSTOMER') {
          final activeId = (authoritativeUserId.isNotEmpty)
              ? authoritativeUserId
              : (LocalStorageService.getString('active_user_id') ?? user.id);
          final isComplete = await DI.userRepo.isProfileComplete(activeId);
          final identityStatus = await DI.userRepo.getIdentityVerificationStatus(activeId);
          if (mounted) {
            if (!isComplete) {
              Navigator.of(context).pushReplacementNamed('/customer/onboarding');
            } else if (!identityStatus.isDualVerified) {
              Navigator.of(context).pushReplacementNamed('/verify-identity');
            } else {
              Navigator.of(context).pushReplacementNamed('/customer/home');
            }
          }
        } else if (role == 'WORKER') {
          final activeId = (authoritativeUserId.isNotEmpty)
              ? authoritativeUserId
              : (LocalStorageService.getString('active_user_id') ?? user.id);
          final WorkerProfile profile = await DI.workerRepo.getWorkerProfile(activeId);
          final docs = await DI.workerRepo.getVerificationDocuments(profile.id);
          final hasCompletedRegistration = AuthIdentityService.instance.isWorkerRegistrationComplete(
            profile: profile,
            docs: docs,
            userId: activeId,
            phone: profile.phone,
          );
          final identityStatus = await DI.userRepo.getIdentityVerificationStatus(activeId);

          if (mounted) {
            if (!hasCompletedRegistration) {
              Navigator.of(context).pushReplacementNamed('/worker/registration');
            } else if (!identityStatus.isDualVerified) {
              Navigator.of(context).pushReplacementNamed('/verify-identity');
            } else if (profile.verificationStatus == VerificationStatus.approved) {
              Navigator.of(context).pushReplacementNamed('/worker/dashboard');
            } else {
              Navigator.of(context).pushReplacementNamed('/worker/under-verification');
            }
          }
        } else if (role == 'SUPER_ADMIN') {
          Navigator.of(context).pushReplacementNamed('/super-admin/home');
        } else if (role == 'ADMIN' || role == 'FEDERATION_ADMIN') {
          Navigator.of(context).pushReplacementNamed('/admin/home');
        } else {
          // If role is missing, provision incoming role (or CUSTOMER)
          final effectiveRole = incomingAuthRole ?? 'CUSTOMER';
          final effectiveName = (user.userMetadata?['full_name'] ?? user.userMetadata?['name'] ?? 'User').toString();
          try {
            await DI.userRepo.upsertUserProfile(
              userId: user.id,
              role: effectiveRole,
              phone: user.phone ?? '',
              fullName: effectiveName,
            );
          } catch (_) {}

          if (mounted) {
            if (effectiveRole == 'WORKER') {
              Navigator.of(context).pushReplacementNamed('/worker/registration');
            } else {
              Navigator.of(context).pushReplacementNamed('/customer/onboarding');
            }
          }
        }
      }
    } else {
      if (mounted) {
        Navigator.of(context).pushReplacementNamed('/onboarding');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      return _buildWebSplash();
    }
    return _buildMobileSovereignSplash();
  }

  Widget _buildWebSplash() {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 20,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(16),
              child: ClipOval(
                child: Image.asset('assets/images/logo.jpg', fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: AppSpacing.spacingLg),
            Text(
              'ShramSetu',
              style: AppTypography.displayLgMobile.copyWith(
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: AppSpacing.spacing4xs),
            Text(
              'श्रमसेतू सहकार मंच',
              style: AppTypography.titleMd.copyWith(
                color: AppColors.secondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSovereignSplash() {
    const bgNavy = Color(0xFF071322);
    const saffronOrange = Color(0xFFFC6018);
    const terracotta = Color(0xFFE25822);
    const amberGold = Color(0xFFF59E0B);
    const emeraldGlow = Color(0xFF34D399);
    const glassFill = Color(0x8C0E1E35);

    return Scaffold(
      backgroundColor: bgNavy,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Subtle Geometric Constellation Dot Grid
          CustomPaint(
            painter: _DotGridPainter(),
          ),

          // Deep Civic Navy Bottom Glow
          Positioned(
            bottom: -70,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                width: 380,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF0B2545).withValues(alpha: 0.85),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Subtle Left Emerald Trust Accent
          Positioned(
            top: MediaQuery.of(context).size.height * 0.45,
            left: -80,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF10B981).withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Animated Primary Warm Terracotta Saffron & Amber Aurora
          if (_auroraController != null)
            AnimatedBuilder(
              animation: _auroraController!,
              builder: (context, _) {
                final t = Curves.easeInOut.transform(_auroraController!.value);
                final scale = 1.0 + (0.1 * t);
                final opacity = 0.45 + (0.35 * t);
                return Positioned(
                  top: MediaQuery.of(context).size.height * 0.24,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Transform.scale(
                      scale: scale,
                      child: Container(
                        width: 320,
                        height: 320,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              terracotta.withValues(alpha: 0.30 * opacity),
                              amberGold.withValues(alpha: 0.20 * opacity),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

          // Main Foreground Safe Layout
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 2. Minimal Top Pill & Security Indicator
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: glassFill,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                color: emeraldGlow,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'National DPI',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFFCBD5E1),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: glassFill,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Icon(
                          Icons.verified_user,
                          size: 16,
                          color: const Color(0xFFFBBF24).withValues(alpha: 0.9),
                        ),
                      ),
                    ],
                  ),

                  // 3. Hero Identity: Emblem Vessel, Typography & Fluid Progress
                  AnimatedBuilder(
                    animation: _floatController ?? const AlwaysStoppedAnimation(0.0),
                    builder: (context, child) {
                      final floatVal = _floatController?.value ?? 0.0;
                      final dy = -5.0 * math.sin(floatVal * math.pi);
                      return Transform.translate(
                        offset: Offset(0, dy),
                        child: child,
                      );
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Logo Vessel with Concentric Pulse Rings
                        SizedBox(
                          width: 176,
                          height: 176,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (_ringController != null) ...[
                                _buildPulseRing(_ringController!, 0.0, amberGold.withValues(alpha: 0.28)),
                                _buildPulseRing(_ringController!, 0.45, saffronOrange.withValues(alpha: 0.20)),
                              ],
                              // Soft inner glow
                              Container(
                                width: 156,
                                height: 156,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  gradient: RadialGradient(
                                    colors: [
                                      terracotta.withValues(alpha: 0.22),
                                      amberGold.withValues(alpha: 0.14),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                              // Crisp White Emblem Card
                              Container(
                                width: 144,
                                height: 144,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.20),
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.50),
                                      blurRadius: 28,
                                      offset: const Offset(0, 12),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Image.asset(
                                        'assets/images/logo.jpg',
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                    // Subtle Sheen Sweep
                                    if (_auroraController != null)
                                      AnimatedBuilder(
                                        animation: _auroraController!,
                                        builder: (context, _) {
                                          final t = _auroraController!.value;
                                          final slide = -1.6 + (3.2 * t);
                                          return Transform.translate(
                                            offset: Offset(slide * 144, 0),
                                            child: Transform.rotate(
                                              angle: -0.35,
                                              child: Container(
                                                width: 48,
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      Colors.white.withValues(alpha: 0.0),
                                                      Colors.white.withValues(alpha: 0.35),
                                                      Colors.white.withValues(alpha: 0.0),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),

                        // Purposeful Bilingual Typography Lockup
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            RichText(
                              text: const TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'Shram',
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  TextSpan(
                                    text: 'Setu',
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      color: saffronOrange,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              'श्रमसेतु',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFFBBF24).withValues(alpha: 0.9),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'National Cooperative Infrastructure • राष्ट्रीय सहकारी अवसंरचना',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFCBD5E1),
                            letterSpacing: 0.3,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 28),

                        // Fluid Loading Bar
                        SizedBox(
                          width: 210,
                          child: Column(
                            children: [
                              Container(
                                width: 210,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: AnimatedBuilder(
                                  animation: _progressController ?? const AlwaysStoppedAnimation(0.5),
                                  builder: (context, _) {
                                    final t = _progressController?.value ?? 0.5;
                                    // Smooth fluid sweep from left to right
                                    final eased = Curves.easeInOut.transform(t);
                                    final widthFactor = 0.20 + (0.40 * math.sin(eased * math.pi));
                                    final leftOffset = (210 * (1.0 - widthFactor)) * eased;
                                    return Stack(
                                      children: [
                                        Positioned(
                                          left: leftOffset,
                                          top: 0,
                                          bottom: 0,
                                          width: 210 * widthFactor,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(999),
                                              gradient: const LinearGradient(
                                                colors: [
                                                  amberGold,
                                                  saffronOrange,
                                                  Color(0xFFFBBF24),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: emeraldGlow,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Secured by Digital India',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFF94A3B8),
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 4. Distinguished Minimal GoI Accreditation Footer
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 32,
                          height: 1,
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Ministry of Labour & Employment',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFE2E8F0),
                            letterSpacing: 0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Government of India • भारत सरकार',
                          style: TextStyle(
                            fontSize: 10,
                            color: Color(0xFF94A3B8),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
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

  Widget _buildPulseRing(AnimationController controller, double offsetPhase, Color color) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final rawT = (controller.value + offsetPhase) % 1.0;
        final t = Curves.easeOut.transform(rawT);
        final scale = 0.92 + (0.38 * t);
        final opacity = (1.0 - t).clamp(0.0, 1.0);
        return Transform.scale(
          scale: scale,
          child: Container(
            width: 146,
            height: 146,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: color.withValues(alpha: color.a * opacity),
                width: 1.5,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DotGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF94A3B8).withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    const spacing = 40.0;
    for (double x = spacing / 2; x < size.width; x += spacing) {
      for (double y = spacing / 2; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
