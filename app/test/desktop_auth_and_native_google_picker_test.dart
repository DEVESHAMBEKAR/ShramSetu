import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/android_native_auth_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/auth/presentation/screens/customer_login_screen.dart';
import 'package:app/features/auth/presentation/screens/worker_login_screen.dart';
import 'package:app/features/customer/presentation/screens/onboarding_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.clear();
    DI.setup();
  });

  group('Android Native Google Account Picker & Desktop vs Mobile Login UI', () {
    test('AndroidNativeAuthService picks account, handles cancellation, and gracefully falls back', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('com.shramsetu/native_auth');
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pickGoogleAccount') return 'worker.shramsetu@gmail.com';
        return null;
      });
      final picked = await AndroidNativeAuthService.pickGoogleAccount();
      expect(picked.cancelled, isFalse);
      expect(picked.email, equals('worker.shramsetu@gmail.com'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => '__CANCELLED__');
      final cancelled = await AndroidNativeAuthService.pickGoogleAccount();
      expect(cancelled.cancelled, isTrue);
      expect(cancelled.email, isNull);
    });

    testWidgets('OnboardingScreen renders split Computer UI on desktop and compact Stitch UI on mobile', (tester) async {
      // Desktop / Computer size
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
      await tester.pumpAndSettle();

      expect(find.text('NATIONAL WORKERS COOPERATIVE'), findsOneWidget);
      expect(find.text('Skilled Local Craftsmanship, Zero Commission Exploitation.'), findsOneWidget);
      expect(find.text('FairMatch Cooperative Dispatch'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Mobile size
      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
      await tester.pumpAndSettle();

      expect(find.text('NATIONAL WORKERS COOPERATIVE'), findsNothing);
      expect(find.text('Choose Your Language'), findsOneWidget);
      expect(tester.takeException(), isNull);

      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('CustomerLoginScreen distinguishes Computer Web Portal vs Mobile layout without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      await tester.pumpWidget(const MaterialApp(home: CustomerLoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('CUSTOMER WEB PORTAL'), findsOneWidget);
      expect(find.text('Book Verified Cooperative Pros with Escrow Safety.'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(const MaterialApp(home: CustomerLoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('CUSTOMER WEB PORTAL'), findsNothing);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);

      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('WorkerLoginScreen distinguishes Artisan Guild Desktop vs Mobile layout without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      await tester.pumpWidget(const MaterialApp(home: WorkerLoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('ARTISAN GUILD DESKTOP'), findsOneWidget);
      expect(find.text('Direct Karigar Bookings & 100% Union-Protected Earnings.'), findsOneWidget);
      expect(find.text('Sign in with Google as Partner'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(const MaterialApp(home: WorkerLoginScreen()));
      await tester.pumpAndSettle();

      expect(find.text('ARTISAN GUILD DESKTOP'), findsNothing);
      expect(find.text('Sign in with Google as Partner'), findsOneWidget);
      expect(tester.takeException(), isNull);

      addTearDown(() => tester.binding.setSurfaceSize(null));
    });

    testWidgets('CustomerLoginScreen renders Step 2 OTP screen cleanly on desktop without blank layout crash', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: CustomerLoginScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Account'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, '9822011111');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP & Create Account'));
      await tester.tap(find.text('Send OTP & Create Account'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Step 2 of 2: OTP Verification'), findsOneWidget);
      expect(find.text('Verify your number'), findsOneWidget);
      expect(find.text('Verify & Create Account'), findsOneWidget);
      expect(find.byKey(const Key('customer_otp_hidden_field')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkerLoginScreen renders Step 2 OTP screen cleanly on desktop without blank layout crash', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: WorkerLoginScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Account'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, '8668266766');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP & Create Partner'));
      await tester.tap(find.text('Send OTP & Create Partner'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Verify partner mobile'), findsOneWidget);
      expect(find.text('Verify & Create Partner Account'), findsOneWidget);
      expect(find.byKey(const Key('worker_otp_hidden_field')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
