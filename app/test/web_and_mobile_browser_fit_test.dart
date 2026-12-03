import 'dart:ui' show PointerDeviceKind;
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/super_admin_main_layout.dart';
import 'package:app/features/auth/presentation/screens/customer_login_screen.dart';
import 'package:app/features/auth/presentation/screens/identity_verification_screen.dart';
import 'package:app/features/auth/presentation/screens/worker_login_screen.dart';
import 'package:app/features/customer/presentation/screens/customer_main_layout.dart';
import 'package:app/features/customer/presentation/screens/onboarding_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_main_layout.dart';
import 'package:app/main.dart';
import 'package:app/shared/widgets/responsive_web_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('Web Portal UI & Multi-Viewport Mobile Browser Compatibility', () {
    test('ShramSetuScrollBehavior enables mouse and trackpad dragging for web browsers', () {
      const behavior = ShramSetuScrollBehavior();
      expect(behavior.dragDevices, contains(PointerDeviceKind.mouse));
      expect(behavior.dragDevices, contains(PointerDeviceKind.touch));
      expect(behavior.dragDevices, contains(PointerDeviceKind.trackpad));
    });

    testWidgets('OnboardingScreen fits 320x568 small mobile, 768x1024 tablet card, and 1366x768 web laptop', (tester) async {
      for (final size in const [Size(320, 568), Size(768, 1024), Size(1366, 768)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingScreen), findsOneWidget);
        if (size.width >= 600 && size.width < 880) {
          expect(find.byType(ResponsiveTabletCardWrapper), findsOneWidget);
        }
        if (size.width >= 880) {
          expect(find.text('NATIONAL WORKERS COOPERATIVE'), findsOneWidget);
        }
        expect(tester.takeException(), isNull, reason: 'Failed on viewport $size');
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('Customer & Worker Login screens fit 320x568 small phone and 768x1024 tablet without overflow', (tester) async {
      for (final size in const [Size(320, 568), Size(768, 1024), Size(1366, 768)]) {
        await tester.binding.setSurfaceSize(size);

        await tester.pumpWidget(const MaterialApp(home: CustomerLoginScreen()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'CustomerLoginScreen overflow at $size');

        await tester.pumpWidget(const MaterialApp(home: WorkerLoginScreen()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'WorkerLoginScreen overflow at $size');
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('IdentityVerificationScreen fits 320x568 small phone and 1366x768 web cleanly', (tester) async {
      LocalStorageService.setString('active_user_id', 'w101');
      for (final size in const [Size(320, 568), Size(1366, 768)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(const MaterialApp(home: IdentityVerificationScreen(roleOverride: 'CUSTOMER')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull, reason: 'IdentityVerificationScreen failed at $size');
      }
      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('CustomerMainLayout renders WebPortalTopBar on 1366x768 and fits 320x568 mobile without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1366, 768));
      await tester.pumpWidget(const MaterialApp(home: CustomerMainLayout()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('CUSTOMER WEB PORTAL'), findsOneWidget);
      expect(find.byType(WebPortalTopBar), findsOneWidget);
      expect(find.byType(WebResponsiveContentFrame), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(320, 568));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WebPortalTopBar), findsNothing);
      expect(tester.takeException(), isNull);

      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('WorkerMainLayout renders WebPortalTopBar on 1366x768 and fits 320x568 mobile without overflow', (tester) async {
      final repo = MockWorkerRepository();
      repo.currentWorker = repo.currentWorker.copyWith(
        verificationStatus: VerificationStatus.approved,
        isVerified: true,
        bankVerified: true,
        bankAccountNumber: '1234567890',
        ifscCode: 'SBIN0004189',
        bankAccountHolder: 'Rahul Patil',
        bankName: 'SBI',
      );
      LocalStorageService.setString('active_user_id', repo.currentWorker.id);

      await tester.binding.setSurfaceSize(const Size(1366, 768));
      await tester.pumpWidget(const MaterialApp(home: WorkerMainLayout()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('ARTISAN PARTNER PORTAL'), findsOneWidget);
      expect(find.byType(WebPortalTopBar), findsOneWidget);
      expect(find.byType(WebResponsiveContentFrame), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(320, 568));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(WebPortalTopBar), findsNothing);
      expect(tester.takeException(), isNull);

      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('SuperAdminMainLayout 7-tab mobile bottom nav fits 320x568 browser cleanly without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: SuperAdminMainLayout()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
