import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/presentation/screens/admin_login_screen.dart';

Widget _buildAdminTestApp() {
  return MaterialApp(
    home: const AdminLoginScreen(),
    routes: {
      '/onboarding': (_) => const Scaffold(body: Text('ROUTE_ONBOARDING')),
      '/admin/home': (_) => const Scaffold(body: Text('ROUTE_ADMIN_HOME')),
      '/super-admin/home': (_) => const Scaffold(body: Text('ROUTE_SUPER_ADMIN_HOME')),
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

  group('AdminLoginScreen Interactive Console Tests', () {
    testWidgets('Desktop split layout renders scope switcher, password toggle, live readiness, and Access Help', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildAdminTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Cooperative Admin Console'), findsOneWidget);
      expect(find.text('Worker KYC & Trade Onboarding'), findsOneWidget);
      expect(find.text('Access Console'), findsOneWidget);

      // Switch tier interactively to Super Admin
      await tester.tap(find.byKey(const Key('tier_super_tab')));
      await tester.pumpAndSettle();

      expect(find.text('Multi-Federation Command Center'), findsOneWidget);
      expect(find.text('Access Super Console'), findsOneWidget);

      // Toggle password visibility interactively
      final pwFieldBefore = tester.widget<TextField>(find.byType(TextField).last);
      expect(pwFieldBefore.obscureText, isTrue);

      await tester.tap(find.byKey(const Key('admin_toggle_password_visibility')));
      await tester.pump();
      final pwFieldAfter = tester.widget<TextField>(find.byType(TextField).last);
      expect(pwFieldAfter.obscureText, isFalse);

      // Enter valid admin email and password -> live indicator switches to Credentials ready
      await tester.enterText(find.byType(TextField).first, 'admin@shramsetu.in');
      await tester.enterText(find.byType(TextField).last, 'admin123');
      await tester.pump();
      expect(find.text('Credentials ready'), findsOneWidget);

      // Open interactive Access Help dialog
      await tester.tap(find.text('Access Help?'));
      await tester.pumpAndSettle();
      expect(find.text('Console Access Guide'), findsOneWidget);
      await tester.tap(find.text('Got It'));
      await tester.pumpAndSettle();

      // Dismissible validation error check on bad email
      await tester.enterText(find.byType(TextField).first, 'bad-email');
      await tester.pump();
      await tester.tap(find.byKey(const Key('admin_access_console_button')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a valid admin email address.'), findsOneWidget);

      // Valid admin login navigates to /admin/home
      await tester.enterText(find.byType(TextField).first, 'admin@shramsetu.in');
      await tester.enterText(find.byType(TextField).last, 'secret123');
      await tester.pump();
      await tester.tap(find.byKey(const Key('admin_access_console_button')));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE_ADMIN_HOME'), findsOneWidget);
    });

    testWidgets('Mobile viewport renders cleanly and routes SUPER_ADMIN to super-admin console', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_buildAdminTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tier_super_tab')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'super@shramsetu.in');
      await tester.enterText(find.byType(TextField).last, 'secret123');
      await tester.pump();
      await tester.tap(find.byKey(const Key('admin_access_console_button')));
      await tester.pumpAndSettle();

      expect(find.text('ROUTE_SUPER_ADMIN_HOME'), findsOneWidget);
    });
  });
}
