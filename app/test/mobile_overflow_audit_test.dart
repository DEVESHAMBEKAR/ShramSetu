import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_analytics_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_bookings_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_complaints_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_customers_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_demand_forecast_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_payments_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_profile_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_services_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_welfare_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_workers_screen.dart';
import 'package:app/features/admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:app/features/customer/presentation/screens/customer_bookings_screen.dart';
import 'package:app/features/customer/presentation/screens/customer_home_screen.dart';
import 'package:app/features/customer/presentation/screens/worker_discovery_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_dashboard_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_earnings_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_job_requests_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_profile_settings_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_registration_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_verify_screen.dart';
import 'package:app/features/worker/presentation/widgets/worker_id_card_widget.dart';

WorkerProfile _sampleAuditWorker() {
  return WorkerProfile(
    id: 'w-audit-1',
    name: 'Rohit Shinde Very Long Name Check',
    profileImage: '',
    phone: '9876543210',
    skills: const ['Electrical Repair & Installation', 'AC Installation'],
    trade: 'Electrician & Appliance Technician',
    primarySkill: 'Electrical Repair & Installation',
    experience: '5 Years',
    rating: 4.9,
    completedJobs: 42,
    earnings: 24500,
    isVerified: true,
    verificationStatus: VerificationStatus.approved,
    isAvailable: true,
    serviceLocation: 'Katraj, Pimpri-Chinchwad, Hinjewadi Phase 2',
    serviceAreas: const ['Katraj', 'Pimpri-Chinchwad', 'Hinjewadi Phase 2'],
    guildName: 'Pune District Labour Cooperative Federation',
    guildId: 'SS-IN-PUN-000245',
    membershipId: 'SS-IN-PUN-000245',
    workerSerial: 245,
    workerCode: 'SS-IN-PUN-000245',
    countryCode: 'IN',
    verificationToken: 'SSV-AUDIT-PUN-000245',
    bankAccountHolder: 'Rohit Rajeshwar Shinde',
    bankName: 'State Bank of India',
    bankAccountNumber: '457381451928',
    ifscCode: 'SBIN0004189',
    bankVerified: false,
    bankVerificationStatus: 'PENDING',
    registeredAt: DateTime(2026, 3, 10),
  );
}

void _auditScreen(String screenName, Widget Function() builder) {
  testWidgets('$screenName renders without RenderFlex overflow on 360x800', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final List<String> errors = [];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      final msg = details.exceptionAsString();
      if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
        errors.add(msg);
      }
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);

    await tester.pumpWidget(MaterialApp(home: builder()));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(
      errors,
      isEmpty,
      reason: '$screenName overflowed on mobile Size(360, 800): ${errors.join('\n')}',
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    MockWorkerRepository.sharedWelfareStore.clear();
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('Mobile Size(360x800) RenderFlex Overflow Audit', () {
    _auditScreen('CustomerHomeScreen', () => const CustomerHomeScreen());
    _auditScreen('CustomerBookingsScreen', () => const CustomerBookingsScreen());
    _auditScreen('WorkerDiscoveryScreen', () => const WorkerDiscoveryScreen());

    _auditScreen('WorkerDashboardScreen', () => const WorkerDashboardScreen());
    _auditScreen('WorkerJobRequestsScreen', () => const WorkerJobRequestsScreen());
    _auditScreen('WorkerEarningsScreen', () => const WorkerEarningsScreen());
    _auditScreen('WorkerProfileSettingsScreen', () => const WorkerProfileSettingsScreen());
    _auditScreen('WorkerRegistrationScreen', () => const WorkerRegistrationScreen());
    _auditScreen('WorkerVerifyScreen', () {
      final worker = _sampleAuditWorker();
      return WorkerVerifyScreen(
        identifier: worker.verificationToken!,
        fallbackWorker: worker,
      );
    });

    testWidgets('WorkerIdCardModal (Front & Back) renders without RenderFlex overflow on 360x800', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final List<String> errors = [];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        final msg = details.exceptionAsString();
        if (msg.contains('overflowed') || msg.contains('RenderFlex')) {
          errors.add(msg);
        }
        originalOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalOnError);

      final worker = _sampleAuditWorker();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showWorkerIdCardModal(context, worker),
                  child: const Text('Open ID'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open ID'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Back Side'));
      await tester.pumpAndSettle();

      expect(errors, isEmpty, reason: 'WorkerIdCardModal overflowed: ${errors.join('\n')}');
    });

    _auditScreen('AdminDashboardScreen', () => const AdminDashboardScreen());
    _auditScreen('SuperAdminDashboardScreen', () => const SuperAdminDashboardScreen());
    _auditScreen('AdminAnalyticsScreen', () => const AdminAnalyticsScreen());
    _auditScreen('AdminDemandForecastScreen', () => const AdminDemandForecastScreen());
    _auditScreen('AdminWorkersScreen', () => const AdminWorkersScreen(isSuperAdmin: true));
    _auditScreen(
      'AdminWorkerVerificationDetailScreen',
      () => AdminWorkerVerificationDetailScreen(worker: _sampleAuditWorker(), isSuperAdmin: true),
    );
    _auditScreen('AdminWelfareScreen', () => const AdminWelfareScreen());
    _auditScreen('AdminServicesScreen', () => const AdminServicesScreen());
    _auditScreen('AdminBookingsScreen', () => const AdminBookingsScreen(isSuperAdmin: true));
    _auditScreen('AdminPaymentsScreen', () => const AdminPaymentsScreen(isSuperAdmin: true));
    _auditScreen('AdminProfileScreen', () => const AdminProfileScreen());
    _auditScreen('AdminComplaintsScreen', () => const AdminComplaintsScreen(isSuperAdmin: true));
    _auditScreen('AdminCustomersScreen', () => const AdminCustomersScreen(isSuperAdmin: true));
  });
}
