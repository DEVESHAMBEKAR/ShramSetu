import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/identity_verification_models.dart';
import 'package:app/core/services/auth_identity_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/auth/data/repositories/mock_auth_repository.dart';
import 'package:app/features/auth/presentation/screens/identity_verification_screen.dart';

class _RateLimitedEmailAuthRepo extends MockAuthRepository {
  @override
  Future<EmailOtpDispatchResult> sendEmailVerificationOtp(String email) async {
    return const EmailOtpDispatchResult(
      sent: false,
      rateLimited: true,
      message: 'Email OTP temporarily reached its hourly limit. Verify instantly with Google below!',
    );
  }
}

class _FirebaseLinkEmailAuthRepo extends MockAuthRepository {
  bool linkConfirmed = false;

  @override
  Future<EmailOtpDispatchResult> sendEmailVerificationOtp(String email) async {
    return EmailOtpDispatchResult(
      sent: true,
      linkSent: true,
      provider: 'firebase_link',
      message: 'Free verification link sent to $email! Click the link and confirm below.',
    );
  }

  @override
  Future<bool> checkEmailVerificationStatus(String email) async {
    return linkConfirmed;
  }
}

User _fakeGoogleUser({
  required String id,
  required String email,
  String? fullName,
}) {
  return User.fromJson(<String, dynamic>{
    'id': id,
    'email': email,
    'aud': 'authenticated',
    'email_confirmed_at': DateTime.now().toIso8601String(),
    'app_metadata': <String, dynamic>{'provider': 'google'},
    'user_metadata': <String, dynamic>{
      'email': email,
      'full_name': ?fullName,
    },
    'created_at': DateTime.now().toIso8601String(),
  })!;
}

void main() {
  setUp(() {
    LocalStorageService.clear();
    DI.setup();
  });

  tearDown(() {
    LocalStorageService.clear();
  });

  group('IdentityVerificationStatus & AuthIdentityService Google Resolution', () {
    test('IdentityVerificationStatus rejects synthetic emails and incomplete verification', () {
      const syntheticOnly = IdentityVerificationStatus(
        userId: 'u1',
        email: 'phone_919876543210@shramsetu.internal',
        phone: '9876543210',
        emailVerified: true,
        phoneVerified: true,
      );
      expect(syntheticOnly.hasRealEmail, isFalse);
      expect(syntheticOnly.isDualVerified, isFalse);

      const unverifiedMail = IdentityVerificationStatus(
        userId: 'u1',
        email: 'real.user@gmail.com',
        phone: '9876543210',
        emailVerified: false,
        phoneVerified: true,
      );
      expect(unverifiedMail.hasRealEmail, isTrue);
      expect(unverifiedMail.isDualVerified, isFalse);

      const dualVerified = IdentityVerificationStatus(
        userId: 'u1',
        email: 'real.user@gmail.com',
        phone: '9876543210',
        emailVerified: true,
        phoneVerified: true,
      );
      expect(dualVerified.isDualVerified, isTrue);
    });

    test('resolveGoogleSignIn logs into existing CUSTOMER registered with that email and preserves verified mobile', () async {
      // Priya Sharma in MockUserRepository has email priya.sharma@shramsetu.in and id mock_customer_01
      final googleUser = _fakeGoogleUser(
        id: 'new_google_oauth_uuid_1234',
        email: 'Priya.Sharma@shramsetu.in',
        fullName: 'Priya Sharma',
      );

      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: googleUser,
        portalRole: 'CUSTOMER',
      );

      expect(res.accountAlreadyExists, isTrue);
      expect(res.effectiveUserId, equals('mock_customer_01'));
      expect(res.role, equals('CUSTOMER'));
      expect(res.emailVerified, isTrue);
      expect(res.phoneVerified, isTrue);
      expect(res.phone, contains('9876543210'));
      expect(res.isProfileComplete, isTrue);
      expect(res.needsPhoneVerification, isFalse);
    });

    test('resolveGoogleSignIn provisions new account when email does not exist and requires phone verification', () async {
      final freshGoogleUser = _fakeGoogleUser(
        id: 'fresh_google_uuid_999',
        email: 'fresh.artisan@gmail.com',
        fullName: 'Fresh User',
      );

      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: freshGoogleUser,
        portalRole: 'CUSTOMER',
      );

      expect(res.accountAlreadyExists, isFalse);
      expect(res.effectiveUserId, equals('fresh_google_uuid_999'));
      expect(res.emailVerified, isTrue);
      expect(res.phoneVerified, isFalse);
      expect(res.needsPhoneVerification, isTrue);
      expect(await DI.userRepo.getUserRoleByEmail('fresh.artisan@gmail.com'), equals('CUSTOMER'));
    });

    test('resolveGoogleSignIn blocks WORKER Google email on CUSTOMER portal (cross-role protection)', () async {
      // rahul.patil@shramsetu.in is pre-seeded as WORKER in MockUserRepository
      final workerGoogle = _fakeGoogleUser(
        id: 'some_oauth_id',
        email: 'rahul.patil@shramsetu.in',
        fullName: 'Rahul Patil',
      );

      await expectLater(
        () => AuthIdentityService.instance.resolveGoogleSignIn(
          user: workerGoogle,
          portalRole: 'CUSTOMER',
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('IdentityVerificationScreen Mandatory Email & Mobile Verification Widget Tests', () {
    testWidgets('Mobile-verified customer must add and verify Email OTP before Continue becomes enabled', (tester) async {
      // 1. Authenticate phone OTP for brand-new number 9111223344
      await tester.runAsync(() => DI.authRepo.verifyOtp('9111223344', '123456'));
      final current = await tester.runAsync(() => DI.authRepo.getCurrentUser());
      final uid = current!.id;
      LocalStorageService.setString('active_user_id', uid);
      LocalStorageService.setBool('customer_is_complete_$uid', true);
      await tester.runAsync(() async {
        await DI.userRepo.upsertUserProfile(
          userId: uid,
          role: 'CUSTOMER',
          phone: '9111223344',
          fullName: 'Rohan Test',
        );
        await DI.userRepo.markPhoneVerified(userId: uid, phone: '9111223344');
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/onboarding': (_) => const Scaffold(body: Text('ROUTE_ONBOARDING')),
            '/customer/home': (_) => const Scaffold(body: Text('ROUTE_HOME')),
          },
        ),
      );
      await tester.pumpAndSettle();

      // Mobile is already verified, Email is NOT verified yet -> Continue button disabled
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);
      expect(find.text('Verify Both Email & Mobile to Continue'), findsOneWidget);

      // Enter email and tap Verify -> sends mock email OTP (123456)
      await tester.enterText(find.byType(TextFormField).last, 'rohan.verify@gmail.com');
      await tester.pump();
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();

      expect(find.text('Confirm'), findsOneWidget);

      // Enter 6-digit Email OTP & Confirm
      final otpBoxFinder = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter 6-digit OTP',
      );
      expect(otpBoxFinder, findsOneWidget);
      await tester.enterText(otpBoxFinder, '123456');
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      // Completing both auto-continues directly off IdentityVerificationScreen to home
      expect(find.text('ROUTE_HOME'), findsOneWidget);

      final status = await tester.runAsync(() => DI.userRepo.getIdentityVerificationStatus(uid));
      expect(status!.isDualVerified, isTrue);
      expect(status.email, equals('rohan.verify@gmail.com'));
    });

    testWidgets('Google-verified user must verify 10-digit Mobile OTP via IdentityVerificationScreen', (tester) async {
      await tester.runAsync(() async {
        final fresh = _fakeGoogleUser(
          id: 'google_no_phone_user',
          email: 'google.user@gmail.com',
          fullName: 'Google Member',
        );
        await DI.userRepo.upsertUserProfile(
          userId: fresh.id,
          role: 'CUSTOMER',
          phone: '',
          fullName: 'Google Member',
        );
        await DI.userRepo.markEmailVerified(userId: fresh.id, email: 'google.user@gmail.com');
        LocalStorageService.setString('active_user_id', fresh.id);
        LocalStorageService.setBool('customer_is_complete_${fresh.id}', true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/home': (_) => const Scaffold(body: Text('ROUTE_HOME')),
          },
        ),
      );
      await tester.pumpAndSettle();

      // Email already verified, Mobile not yet verified
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Verify'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '9822334455');
      await tester.pump();
      await tester.tap(find.text('Verify'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('Confirm'), findsOneWidget);

      final otpBoxFinder = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter 6-digit OTP',
      );
      expect(otpBoxFinder, findsOneWidget);
      await tester.enterText(otpBoxFinder, '123456');
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_HOME'), findsOneWidget);
    });

    test('resolveGoogleSignIn links Google email onto existing phone-verified account when pending link is active', () async {
      await DI.userRepo.upsertUserProfile(
        userId: 'phone_primary_user',
        role: 'CUSTOMER',
        phone: '9860048271',
        fullName: 'Sam Bekar',
      );
      await DI.userRepo.markPhoneVerified(userId: 'phone_primary_user', phone: '9860048271');
      LocalStorageService.setString('pending_google_link_user_id', 'phone_primary_user');
      LocalStorageService.setString('pending_google_link_phone', '9860048271');

      final googleUser = _fakeGoogleUser(
        id: 'separate_google_oauth_uid',
        email: 'sambekar416@gmail.com',
        fullName: 'Sam Bekar',
      );

      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: googleUser,
        portalRole: 'CUSTOMER',
      );

      expect(res.effectiveUserId, equals('phone_primary_user'));
      expect(res.email, equals('sambekar416@gmail.com'));
      expect(res.emailVerified, isTrue);
      expect(res.phoneVerified, isTrue);
      expect(res.phone, contains('9860048271'));
      expect(LocalStorageService.getString('pending_google_link_user_id'), isNull);

      final status = await DI.userRepo.getIdentityVerificationStatus('phone_primary_user');
      expect(status.isDualVerified, isTrue);
    });

    testWidgets('Email rate limit reveals Verify Instantly with Google and completes verification cleanly', (tester) async {
      await tester.runAsync(() async {
        DI.authRepo = _RateLimitedEmailAuthRepo();
        await DI.authRepo.sendOtp('9860048271');
        await DI.authRepo.verifyOtp('9860048271', '123456');
        final user = await DI.authRepo.getCurrentUser();
        await DI.userRepo.upsertUserProfile(
          userId: user!.id,
          role: 'CUSTOMER',
          phone: '9860048271',
          fullName: 'Sam',
        );
        await DI.userRepo.markPhoneVerified(userId: user.id, phone: '9860048271');
        LocalStorageService.setString('active_user_id', user.id);
        LocalStorageService.setString('active_session_phone', '9860048271');
        LocalStorageService.setBool('customer_is_complete_${user.id}', true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/home': (_) => const Scaffold(body: Text('ROUTE_HOME')),
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).last, 'sambekar416@gmail.com');
      await tester.pump();
      await tester.tap(find.text('Verify'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Verify Instantly with Google'), findsOneWidget);

      await tester.tap(find.byKey(const Key('verify_email_with_google_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_HOME'), findsOneWidget);
    });

    testWidgets('Firebase free email link fallback renders confirm button and completes verification', (tester) async {
      final repo = _FirebaseLinkEmailAuthRepo();
      await tester.runAsync(() async {
        DI.authRepo = repo;
        await DI.authRepo.sendOtp('9860048271');
        await DI.authRepo.verifyOtp('9860048271', '123456');
        final user = await DI.authRepo.getCurrentUser();
        await DI.userRepo.upsertUserProfile(
          userId: user!.id,
          role: 'CUSTOMER',
          phone: '9860048271',
          fullName: 'Sam',
        );
        await DI.userRepo.markPhoneVerified(userId: user.id, phone: '9860048271');
        LocalStorageService.setString('active_user_id', user.id);
        LocalStorageService.setString('active_session_phone', '9860048271');
        LocalStorageService.setBool('customer_is_complete_${user.id}', true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/home': (_) => const Scaffold(body: Text('ROUTE_HOME')),
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).last, 'sambekar416@gmail.com');
      await tester.pump();
      await tester.tap(find.text('Verify'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('confirm_email_link_button')), findsOneWidget);

      // Before clicking email link, displays helpful prompt
      await tester.tap(find.byKey(const Key('confirm_email_link_button')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('not confirmed yet'), findsOneWidget);

      // Simulate user clicking link in inbox, then tapping confirm
      repo.linkConfirmed = true;
      await tester.tap(find.byKey(const Key('confirm_email_link_button')));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_HOME'), findsOneWidget);
    });

    test('Phone user reclaims un-phoned orphan email stub onto existing account without creating duplicate', () async {
      // Simulate prior verification attempt leaving an un-phoned email stub row
      await DI.userRepo.upsertUserProfile(
        userId: 'orphan_google_stub_id',
        role: 'CUSTOMER',
        phone: '',
        fullName: 'nowshorts93',
      );
      await DI.userRepo.markEmailVerified(
        userId: 'orphan_google_stub_id',
        email: 'nowshorts93@gmail.com',
      );

      // User's primary phone-verified account (e.g., 9860048271)
      await DI.userRepo.upsertUserProfile(
        userId: 'phone_account_9860',
        role: 'CUSTOMER',
        phone: '9860048271',
        fullName: 'Sam',
      );
      await DI.userRepo.markPhoneVerified(userId: 'phone_account_9860', phone: '9860048271');

      // Linking must be allowed (not blocked by orphan stub)
      await AuthIdentityService.instance.ensureEmailAvailableForUser(
        email: 'nowshorts93@gmail.com',
        currentUserId: 'phone_account_9860',
        expectedRole: 'CUSTOMER',
        currentPhone: '9860048271',
      );

      // Completing Google verification claims the email onto phone_account_9860 and removes the orphan stub
      LocalStorageService.setString('pending_google_link_user_id', 'phone_account_9860');
      LocalStorageService.setString('pending_google_link_phone', '9860048271');
      final googleUser = _fakeGoogleUser(
        id: 'fresh_google_oauth_uid',
        email: 'nowshorts93@gmail.com',
        fullName: 'Sam',
      );

      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: googleUser,
        portalRole: 'CUSTOMER',
      );

      expect(res.effectiveUserId, equals('phone_account_9860'));
      expect(res.email, equals('nowshorts93@gmail.com'));
      expect(res.emailVerified, isTrue);
      expect(res.phoneVerified, isTrue);
      expect(await DI.userRepo.findUserByEmail('nowshorts93@gmail.com'),
          containsPair('id', 'phone_account_9860'));

      // Still blocks claiming an email already owned by a DIFFERENT mobile-verified account
      await DI.userRepo.upsertUserProfile(
        userId: 'other_mobile_user',
        role: 'CUSTOMER',
        phone: '9911223344',
        fullName: 'Other User',
      );
      await DI.userRepo.markPhoneVerified(userId: 'other_mobile_user', phone: '9911223344');
      await DI.userRepo.markEmailVerified(
        userId: 'other_mobile_user',
        email: 'taken.by.other@gmail.com',
      );

      await expectLater(
        () => AuthIdentityService.instance.ensureEmailAvailableForUser(
          email: 'taken.by.other@gmail.com',
          currentUserId: 'phone_account_9860',
          expectedRole: 'CUSTOMER',
          currentPhone: '9860048271',
        ),
        throwsA(isA<Exception>()),
      );
    });

    testWidgets('New unregistered Customer redirects off Verify Primary Identity to onboarding form', (tester) async {
      await tester.runAsync(() async {
        await DI.authRepo.verifyOtp('9223344556', '123456');
        final cust = await DI.authRepo.getCurrentUser();
        await DI.userRepo.upsertUserProfile(
          userId: cust!.id,
          role: 'CUSTOMER',
          phone: '9223344556',
          fullName: 'User 4556',
        );
        await DI.userRepo.markPhoneVerified(userId: cust.id, phone: '9223344556');
        LocalStorageService.setString('active_user_id', cust.id);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/onboarding': (_) => const Scaffold(body: Text('ROUTE_CUSTOMER_ONBOARDING')),
            '/worker/registration': (_) => const Scaffold(body: Text('ROUTE_WORKER_REGISTRATION')),
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ROUTE_CUSTOMER_ONBOARDING'), findsOneWidget);
    });

    testWidgets('New unregistered Google Worker redirects off Verify Primary Identity to registration form', (tester) async {
      final freshWorkerGoogle = _fakeGoogleUser(
        id: 'mock_user_new_worker_001',
        email: 'new.worker@gmail.com',
        fullName: 'New Partner',
      );
      final res = await tester.runAsync(() => AuthIdentityService.instance.resolveGoogleSignIn(
            user: freshWorkerGoogle,
            portalRole: 'WORKER',
          ));
      expect(res!.isWorkerRegistered, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'WORKER'),
          routes: {
            '/customer/onboarding': (_) => const Scaffold(body: Text('ROUTE_CUSTOMER_ONBOARDING')),
            '/worker/registration': (_) => const Scaffold(body: Text('ROUTE_WORKER_REGISTRATION')),
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ROUTE_WORKER_REGISTRATION'), findsOneWidget);
    });
  });

  group('Strict Single-Account Login Isolation (Customer & Worker)', () {
    test('Customer Google login strictly resolves own email account and never inherits prior phone session', () async {
      // Simulate prior Customer A phone session in local storage
      await DI.userRepo.upsertUserProfile(
        userId: 'cust_phone_a',
        role: 'CUSTOMER',
        phone: '9888777666',
        fullName: 'Customer A',
      );
      await DI.userRepo.markPhoneVerified(userId: 'cust_phone_a', phone: '9888777666');
      await DI.userRepo.markEmailVerified(userId: 'cust_phone_a', email: 'cust.a@gmail.com');
      LocalStorageService.setString('active_user_id', 'cust_phone_a');
      LocalStorageService.setString('active_customer_id', 'cust_phone_a');
      LocalStorageService.setString('active_session_phone', '9888777666');

      // Different user B logs in with Google (no pending_google_link_user_id)
      final custBGoogle = User.fromJson(<String, dynamic>{
        'id': 'google_uid_cust_b',
        'email': 'cust.b@gmail.com',
        'phone': '9888777666', // Even if stale phone metadata is present
        'aud': 'authenticated',
        'email_confirmed_at': DateTime.now().toIso8601String(),
        'app_metadata': <String, dynamic>{'provider': 'google'},
        'user_metadata': <String, dynamic>{
          'email': 'cust.b@gmail.com',
          'full_name': 'Customer B',
        },
        'created_at': DateTime.now().toIso8601String(),
      })!;

      final resB = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: custBGoogle,
        portalRole: 'CUSTOMER',
      );

      expect(resB.effectiveUserId, equals('google_uid_cust_b'));
      expect(resB.effectiveUserId, isNot(equals('cust_phone_a')));
      expect(resB.email, equals('cust.b@gmail.com'));
      expect(resB.phone, isEmpty);
      expect(LocalStorageService.getString('active_user_id'), equals('google_uid_cust_b'));
      expect(LocalStorageService.getString('active_session_method'), equals('google'));
      expect(LocalStorageService.getString('active_session_phone'), isNull);
    });

    test('Worker registered via Google + linked Phone logs into exact same Worker account via Phone or Google', () async {
      final workerGoogle = _fakeGoogleUser(
        id: 'google_worker_exact_01',
        email: 'worker.exact@gmail.com',
        fullName: 'Ramesh Exact',
      );
      final firstRes = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: workerGoogle,
        portalRole: 'WORKER',
      );
      expect(firstRes.effectiveUserId, equals('google_worker_exact_01'));

      // Link phone during registration
      await DI.userRepo.markPhoneVerified(
        userId: 'google_worker_exact_01',
        phone: '9111222333',
      );

      // Simulate another unrelated worker also present
      await DI.userRepo.upsertUserProfile(
        userId: 'google_worker_other_02',
        role: 'WORKER',
        phone: '9444555666',
        fullName: 'Other Worker',
      );

      // Now sign in via phone 9111222333
      await DI.authRepo.logout();
      final verified = await DI.authRepo.verifyOtp('9111222333', '123456');
      expect(verified, isTrue);

      final phoneUser = await DI.authRepo.getCurrentUser();
      final phoneOwner = await DI.userRepo.findUserByPhone('9111222333');
      expect(phoneOwner?['id'], equals('google_worker_exact_01'));
      expect(phoneUser?.id, equals('google_worker_exact_01'));
      expect(LocalStorageService.getString('active_session_method'), equals('phone'));

      // Now switch back to Google login with a fresh OAuth UID for worker.exact@gmail.com
      final reLoginGoogle = _fakeGoogleUser(
        id: 'different_oauth_session_uid',
        email: 'worker.exact@gmail.com',
        fullName: 'Ramesh Exact',
      );
      final secondRes = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: reLoginGoogle,
        portalRole: 'WORKER',
      );
      expect(secondRes.effectiveUserId, equals('google_worker_exact_01'));
      expect(secondRes.phone, contains('9111222333'));
    });

    test('Customer registered via Phone + linked Email logs into exact same Customer account when signing in with Google', () async {
      await DI.userRepo.upsertUserProfile(
        userId: 'phone_cust_exact_99',
        role: 'CUSTOMER',
        phone: '9222333444',
        fullName: 'Sita Exact',
      );
      await DI.userRepo.markPhoneVerified(userId: 'phone_cust_exact_99', phone: '9222333444');
      await DI.userRepo.markEmailVerified(
        userId: 'phone_cust_exact_99',
        email: 'sita.exact@gmail.com',
      );

      // Another account was previously active locally
      LocalStorageService.setString('active_user_id', 'unrelated_user_00');
      LocalStorageService.setString('active_session_phone', '9000000000');

      final googleRelogin = _fakeGoogleUser(
        id: 'fresh_google_uid_sita',
        email: 'sita.exact@gmail.com',
        fullName: 'Sita Exact',
      );
      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: googleRelogin,
        portalRole: 'CUSTOMER',
      );

      expect(res.effectiveUserId, equals('phone_cust_exact_99'));
      expect(LocalStorageService.getString('active_user_id'), equals('phone_cust_exact_99'));
      expect(LocalStorageService.getString('active_customer_id'), equals('phone_cust_exact_99'));
      expect(LocalStorageService.getString('active_session_phone'), contains('9222333444'));
    });

    test('Verified Worker with phone + linked email logging in via Google (even if orphan un-phoned OAuth stub exists) resolves verified Worker account', () async {
      // Seed verified worker row in public.users + public.workers (e.g. Devesh / 8668266766 / ACTIVE)
      await DI.userRepo.upsertUserProfile(
        userId: 'mock_worker_01',
        role: 'WORKER',
        phone: '8668266766',
        fullName: 'Devesh',
      );
      await DI.userRepo.markPhoneVerified(userId: 'mock_worker_01', phone: '8668266766');
      await DI.userRepo.markEmailVerified(
        userId: 'mock_worker_01',
        email: 'thedeeprootstudios@gmail.com',
      );

      // Seed an orphan un-phoned row created from an earlier OAuth redirect (e.g. Deep Root Studios)
      await DI.userRepo.upsertUserProfile(
        userId: 'orphan_google_oauth_uid',
        role: 'WORKER',
        phone: '',
        fullName: 'Deep Root Studios',
      );

      final googleOAuth = _fakeGoogleUser(
        id: 'orphan_google_oauth_uid',
        email: 'thedeeprootstudios@gmail.com',
        fullName: 'Deep Root Studios',
      );

      final res = await AuthIdentityService.instance.resolveGoogleSignIn(
        user: googleOAuth,
        portalRole: 'WORKER',
      );

      expect(res.effectiveUserId, equals('mock_worker_01'));
      expect(res.fullName, equals('Devesh'));
      expect(res.phone, contains('8668266766'));
      expect(res.emailVerified, isTrue);
      expect(res.phoneVerified, isTrue);
      expect(res.workerStatus, equals('ACTIVE'));
      expect(res.isWorkerRegistered, isTrue);
      expect(LocalStorageService.getString('active_user_id'), equals('mock_worker_01'));
    });

    testWidgets('Already verified email does not need re-verification via Brevo and auto-continues off verify screen', (tester) async {
      await tester.runAsync(() async {
        await DI.authRepo.verifyOtp('9860048271', '123456');
        final user = await DI.authRepo.getCurrentUser();
        await DI.userRepo.upsertUserProfile(
          userId: user!.id,
          role: 'CUSTOMER',
          phone: '9860048271',
          fullName: 'Sam',
        );
        await DI.userRepo.markPhoneVerified(userId: user.id, phone: '9860048271');
        await DI.userRepo.markEmailVerified(
          userId: user.id,
          email: 'nowshorts93@gmail.com',
        );
        LocalStorageService.setString('active_user_id', user.id);
        LocalStorageService.setBool('customer_is_complete_${user.id}', true);

        final dispatch = await DI.authRepo.sendEmailVerificationOtp('nowshorts93@gmail.com');
        expect(dispatch.alreadyVerified, isTrue);
        expect(dispatch.sent, isTrue);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: const IdentityVerificationScreen(roleOverride: 'CUSTOMER'),
          routes: {
            '/customer/home': (_) => const Scaffold(body: Text('ROUTE_CUSTOMER_HOME')),
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_CUSTOMER_HOME'), findsOneWidget);
      expect(find.text('Continue to Account'), findsNothing);
    });
  });
}
