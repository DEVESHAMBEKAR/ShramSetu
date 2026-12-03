import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/widgets/role_guard.dart';
import 'package:app/features/auth/presentation/screens/customer_login_screen.dart';
import 'package:app/features/auth/presentation/screens/worker_login_screen.dart';
import 'package:app/features/worker/data/repositories/supabase_worker_repository.dart';

Widget _buildTestRouter({required Widget home}) {
  return MaterialApp(
    home: home,
    routes: {
      '/login/customer': (_) => const CustomerLoginScreen(),
      '/login/worker': (_) => const WorkerLoginScreen(),
      '/customer/home': (_) => const Scaffold(body: Text('ROUTE_CUSTOMER_HOME')),
      '/customer/onboarding': (_) => const Scaffold(body: Text('ROUTE_CUSTOMER_ONBOARDING')),
      '/worker/dashboard': (_) => const Scaffold(body: Text('ROUTE_WORKER_DASHBOARD')),
      '/worker/registration': (_) => const Scaffold(body: Text('ROUTE_WORKER_REGISTRATION')),
      '/worker/under-verification': (_) => const Scaffold(body: Text('ROUTE_WORKER_UNDER_VERIFICATION')),
    },
  );
}

void main() {
  setUp(() {
    LocalStorageService.clear();
    DI.setup();
  });

  tearDown(() {
    LocalStorageService.clear();
  });

  group('Auth Isolation, Sign In / Create Account & Cross-Role Permissions', () {
    testWidgets('CustomerLoginScreen renders Sign In and Create Account tabs and toggles mode', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const CustomerLoginScreen()));

      expect(find.byKey(const Key('customer_sign_in_tab')), findsOneWidget);
      expect(find.byKey(const Key('customer_create_account_tab')), findsOneWidget);
      expect(find.text('Customer Sign-in'), findsOneWidget);
      expect(find.text('Send Verification OTP'), findsOneWidget);

      await tester.tap(find.byKey(const Key('customer_create_account_tab')));
      await tester.pumpAndSettle();

      expect(find.text('Create Customer account'), findsOneWidget);
      expect(find.text('Send OTP & Create Account'), findsOneWidget);
    });

    testWidgets('Customer Sign In rejects unregistered phone and offers Switch to Create Account', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const CustomerLoginScreen()));

      await tester.enterText(find.byType(TextField).first, '9111222333');
      await tester.pump();

      await tester.ensureVisible(find.text('Send Verification OTP'));
      await tester.tap(find.text('Send Verification OTP'));
      await tester.pumpAndSettle();

      expect(find.textContaining('No Customer account found'), findsOneWidget);
      expect(find.text('→ Switch to Create Account'), findsOneWidget);
      expect(find.text('Resend via SMS'), findsNothing);

      await tester.tap(find.text('→ Switch to Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Create Customer account'), findsOneWidget);
    });

    testWidgets('Customer portal rejects registered WORKER phone (no cross-portal permission)', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const CustomerLoginScreen()));

      // 9800012345 is pre-seeded as WORKER in MockUserRepository
      await tester.enterText(find.byType(TextField).first, '9800012345');
      await tester.pump();
      await tester.ensureVisible(find.text('Send Verification OTP'));
      await tester.tap(find.text('Send Verification OTP'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Access denied'), findsOneWidget);
      expect(find.textContaining('Worker Partner'), findsWidgets);

      // Even in Create Account mode, WORKER phone is rejected
      await tester.ensureVisible(find.byKey(const Key('customer_create_account_tab')));
      await tester.tap(find.byKey(const Key('customer_create_account_tab')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send OTP & Create Account'));
      await tester.tap(find.text('Send OTP & Create Account'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Access denied'), findsOneWidget);
    });

    testWidgets('Customer Create Account rejects already registered CUSTOMER phone', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const CustomerLoginScreen()));

      await tester.ensureVisible(find.byKey(const Key('customer_create_account_tab')));
      await tester.tap(find.byKey(const Key('customer_create_account_tab')));
      await tester.pumpAndSettle();

      // 9876543210 is pre-seeded as CUSTOMER (Priya Sharma) in MockUserRepository
      await tester.enterText(find.byType(TextField).first, '9876543210');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP & Create Account'));
      await tester.tap(find.text('Send OTP & Create Account'));
      await tester.pumpAndSettle();

      expect(find.textContaining('already exists'), findsOneWidget);
      expect(find.text('→ Switch to Sign In'), findsOneWidget);
    });

    testWidgets('Customer Create Account with new phone creates isolated account and routes to onboarding', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const CustomerLoginScreen()));

      await tester.ensureVisible(find.byKey(const Key('customer_create_account_tab')));
      await tester.tap(find.byKey(const Key('customer_create_account_tab')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '9111222333');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP & Create Account'));
      await tester.tap(find.text('Send OTP & Create Account'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.text('Verify your number'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_CUSTOMER_ONBOARDING'), findsOneWidget);
      expect(LocalStorageService.getString('active_session_phone'), equals('9111222333'));
      expect(LocalStorageService.getString('user_role_9111222333'), equals('CUSTOMER'));
      expect(LocalStorageService.getString('active_user_id'), isNot(equals('mock_customer_01')));
      expect(await DI.userRepo.getUserRoleByPhone('9111222333'), equals('CUSTOMER'));
    });

    testWidgets('WorkerLoginScreen renders Sign In / Create Account tabs, blocks CUSTOMER, creates new WORKER', (tester) async {
      await tester.pumpWidget(_buildTestRouter(home: const WorkerLoginScreen()));

      expect(find.byKey(const Key('worker_sign_in_tab')), findsOneWidget);
      expect(find.byKey(const Key('worker_create_account_tab')), findsOneWidget);

      // Unregistered number cannot Sign In
      await tester.enterText(find.byType(TextField).first, '9111444555');
      await tester.pump();
      await tester.ensureVisible(find.text('Send Partner OTP'));
      await tester.tap(find.text('Send Partner OTP'));
      await tester.pumpAndSettle();

      expect(find.textContaining('No Worker Partner account found'), findsOneWidget);
      expect(find.text('→ Switch to Create Account'), findsOneWidget);

      // CUSTOMER number 9876543210 cannot access Worker portal
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, '9876543210');
      await tester.pump();
      await tester.ensureVisible(find.text('Send Partner OTP'));
      await tester.tap(find.text('Send Partner OTP'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Access denied'), findsOneWidget);

      // Switch to Create Account with fresh phone 9111444555 -> routes to worker registration
      await tester.ensureVisible(find.byKey(const Key('worker_create_account_tab')));
      await tester.tap(find.byKey(const Key('worker_create_account_tab')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField).first);
      await tester.enterText(find.byType(TextField).first, '9111444555');
      await tester.pump();
      await tester.ensureVisible(find.text('Send OTP & Create Partner'));
      await tester.tap(find.text('Send OTP & Create Partner'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.text('Verify partner mobile'), findsOneWidget);

      await tester.ensureVisible(find.byType(TextField).last);
      await tester.enterText(find.byType(TextField).last, '123456');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_WORKER_REGISTRATION'), findsOneWidget);
      expect(LocalStorageService.getString('active_session_phone'), equals('9111444555'));
      expect(LocalStorageService.getString('user_role_9111444555'), equals('WORKER'));
      expect(await DI.userRepo.getUserRoleByPhone('9111444555'), equals('WORKER'));
    });

    testWidgets('RoleGuard blocks CUSTOMER user from WORKER route', (tester) async {
      await tester.runAsync(() => DI.authRepo.verifyOtp('9876543210', '123456'));

      await tester.pumpWidget(_buildTestRouter(
        home: const RoleGuard(
          requiredRole: 'WORKER',
          fallbackRoute: '/login/worker',
          child: Scaffold(body: Text('SECRET_WORKER_PORTAL')),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('SECRET_WORKER_PORTAL'), findsNothing);
      expect(find.text('Partner Sign-in'), findsOneWidget);
    });

    test('SupabaseWorkerRepository.matchSessionWorkerIds isolates new worker from Devesh ID', () {
      const deveshId = '19b8e615-d600-4945-8ecf-173a6e6d079e';
      const newWorkerId = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
      final ids = SupabaseWorkerRepository.matchSessionWorkerIds(
        candidateRows: [
          {
            'id': deveshId,
            'users': {'id': deveshId, 'full_name': 'Devesh', 'phone': '8668266766'},
          },
          {
            'id': newWorkerId,
            'users': {'id': newWorkerId, 'full_name': 'Suresh Kale', 'phone': '9111444555'},
          },
        ],
        authUserId: newWorkerId,
        sessionPhone: '9111444555',
        sessionName: 'Suresh Kale',
      );

      expect(ids, contains(newWorkerId));
      expect(ids, isNot(contains(deveshId)));
    });

    testWidgets('RoleGuard preserves active session across reload using persisted role keys', (tester) async {
      await tester.runAsync(() async {
        await DI.authRepo.verifyOtp('9876543210', '123456');
        final user = await DI.authRepo.getCurrentUser();
        LocalStorageService.setString('active_user_id', user!.id);
        LocalStorageService.setString('active_session_phone', '9876543210');
        LocalStorageService.setString('active_session_role', 'CUSTOMER');
      });

      await tester.pumpWidget(_buildTestRouter(
        home: const RoleGuard(
          requiredRole: 'CUSTOMER',
          fallbackRoute: '/login/customer',
          child: Scaffold(body: Text('SAVED_CUSTOMER_WORKSPACE')),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('SAVED_CUSTOMER_WORKSPACE'), findsOneWidget);
      expect(find.byType(CustomerLoginScreen), findsNothing);
    });
  });
}
