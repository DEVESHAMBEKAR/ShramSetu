import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/demand_forecast_models.dart';
import 'package:app/core/repositories/mock_demand_forecast_repository.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_analytics_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_demand_forecast_screen.dart';
import 'package:app/features/admin/presentation/screens/super_admin_dashboard_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('Realtime Super Admin Dashboard & Real-Data AI Analytics Tests', () {
    testWidgets('SuperAdminDashboardScreen loads live counts and refreshes in realtime on worker approval', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final workersBefore = await DI.adminRepo.getWorkers();
      final pendingBefore = workersBefore.where((w) => w.verificationStatus.name == 'pending').length;
      final approvedBefore = workersBefore.where((w) => w.isVerified).length;

      await tester.pumpWidget(const MaterialApp(home: SuperAdminDashboardScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Super Admin Console'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Federations'), findsOneWidget);
      expect(find.text('5'), findsAtLeastNWidgets(1));

      // Trigger an approval mutation via MockAdminRepository (which emits on watchSuperAdminDashboardChanges)
      final pendingWorker = workersBefore.firstWhere((w) => w.verificationStatus.name == 'pending');
      await DI.adminRepo.approveWorker(pendingWorker.id);

      // Allow 350ms debounce timer + async refresh to settle
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      final workersAfter = await DI.adminRepo.getWorkers();
      expect(workersAfter.where((w) => w.isVerified).length, equals(approvedBefore + 1));
      expect(workersAfter.where((w) => w.verificationStatus.name == 'pending').length, equals(pendingBefore - 1));
      expect(find.text('${approvedBefore + 1}'), findsAtLeastNWidgets(1));
    });

    testWidgets('AdminDemandForecastScreen renders live DB filters and honest empty state without fake data', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final emptyMock = MockDemandForecastRepository()..simulateEmptyData = true;
      DI.demandForecastRepo = emptyMock;

      await tester.pumpWidget(const MaterialApp(home: AdminDemandForecastScreen()));
      await tester.pumpAndSettle();

      expect(find.text('AI Demand Forecasting'), findsOneWidget);
      expect(find.text('No Historical Bookings Found'), findsOneWidget);
      expect(find.textContaining('zero fake data'), findsOneWidget);

      // Verify repository contract defaults to zero synthetic override
      final points = await emptyMock.getHistoricalDemand();
      expect(points, isEmpty);
      expect(DemandForecastConfig.defaultHorizonDays, equals(7));
    });

    testWidgets('AdminAnalyticsScreen displays real FairMatch KPIs, runs live match, and renders real booking/escrow cards', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AdminAnalyticsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Platform Analytics'), findsOneWidget);
      expect(find.text('FairMatch Engine'), findsOneWidget);
      expect(find.text('Indexed Artisans: '), findsOneWidget);
      expect(find.text('Run Live Match'), findsOneWidget);
      expect(find.text('Monthly Bookings'), findsOneWidget);
      expect(find.text('Escrow Volume (Real DB)'), findsOneWidget);

      await tester.ensureVisible(find.text('Run Live Match'));
      await tester.tap(find.text('Run Live Match'));
      await tester.pumpAndSettle();

      // Should either show ranked FairMatch workers or clean empty-match message
      expect(
        find.textContaining('Score ').evaluate().isNotEmpty ||
            find.textContaining('matched this service').evaluate().isNotEmpty,
        isTrue,
      );
    });
  });
}
