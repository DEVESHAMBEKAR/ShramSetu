import 'dart:ui' show PointerDeviceKind;
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:app/core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'features/customer/presentation/screens/splash_screen.dart';
import 'features/auth/presentation/screens/customer_login_screen.dart';
import 'features/auth/presentation/screens/identity_verification_screen.dart';
import 'features/customer/presentation/screens/onboarding_screen.dart';
import 'features/customer/presentation/screens/customer_profile_onboarding_screen.dart';
import 'features/customer/presentation/screens/customer_main_layout.dart';
import 'features/worker/presentation/screens/worker_main_layout.dart';
import 'features/admin/presentation/screens/admin_login_screen.dart';
import 'features/admin/presentation/screens/admin_main_layout.dart';
import 'features/admin/presentation/screens/super_admin_main_layout.dart';
import 'features/auth/presentation/screens/worker_login_screen.dart';
import 'features/worker/presentation/screens/worker_registration_screen.dart';
import 'features/worker/presentation/screens/worker_under_verification_screen.dart';
import 'features/worker/presentation/screens/worker_verify_screen.dart';

import 'core/localization/locale_controller.dart';
import 'core/widgets/role_guard.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.initialize();
  DI.setup();
  // Ensure Firebase initializes before runApp so Auth state hydrates from IndexedDB
  // on page refresh instead of falling back to Splash/Onboarding.
  try {
    await NotificationService.instance
        .initialize()
        .timeout(const Duration(seconds: 4), onTimeout: () {});
  } catch (_) {}
  runApp(const ShramSetuApp());
}

class ShramSetuScrollBehavior extends MaterialScrollBehavior {
  const ShramSetuScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}

class ShramSetuApp extends StatelessWidget {
  const ShramSetuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          title: 'ShramSetu',
          scrollBehavior: const ShramSetuScrollBehavior(),
          locale: Locale(LocaleController.instance.languageCode),
          theme: AppTheme.lightTheme,
          debugShowCheckedModeBanner: false,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final clampedScale = mq.textScaler.scale(1.0).clamp(0.85, 1.25);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(clampedScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
      initialRoute: '/',
      routes: {
        '/': (context) => const SplashScreen(),
        '/onboarding': (context) => const OnboardingScreen(),
        '/login/customer': (context) => const CustomerLoginScreen(),
        '/login/worker': (context) => const WorkerLoginScreen(),
        '/verify-identity': (context) => const IdentityVerificationScreen(),
        '/customer/onboarding': (context) => const RoleGuard(
              requiredRole: 'CUSTOMER',
              fallbackRoute: '/login/customer',
              child: CustomerProfileOnboardingScreen(),
            ),
        '/customer/home': (context) => const RoleGuard(
              requiredRole: 'CUSTOMER',
              fallbackRoute: '/login/customer',
              child: CustomerMainLayout(),
            ),
        '/worker/registration': (context) => const RoleGuard(
              requiredRole: 'WORKER',
              fallbackRoute: '/login/worker',
              child: WorkerRegistrationScreen(),
            ),
        '/worker/under-verification': (context) => const RoleGuard(
              requiredRole: 'WORKER',
              fallbackRoute: '/login/worker',
              child: WorkerUnderVerificationScreen(),
            ),
        '/worker/dashboard': (context) => const RoleGuard(
              requiredRole: 'WORKER',
              fallbackRoute: '/login/worker',
              child: WorkerMainLayout(),
            ),
        '/login/admin': (context) => const AdminLoginScreen(),
        '/admin/home': (context) => const RoleGuard(
              requiredRole: 'ADMIN',
              fallbackRoute: '/login/admin',
              child: AdminMainLayout(),
            ),
        '/super-admin/home': (context) => const RoleGuard(
              requiredRole: 'ADMIN',
              fallbackRoute: '/login/admin',
              child: SuperAdminMainLayout(),
            ),
      },
      onGenerateRoute: (settings) {
        final name = settings.name ?? '';
        final uri = Uri.tryParse(name);
        if (uri != null &&
            uri.pathSegments.length >= 3 &&
            uri.pathSegments[0] == 'verify' &&
            uri.pathSegments[1] == 'worker') {
          final token = Uri.decodeComponent(uri.pathSegments.sublist(2).join('/'));
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => WorkerVerifyScreen(identifier: token),
          );
        }
        return null;
      },
        );
      },
    );
  }
}
