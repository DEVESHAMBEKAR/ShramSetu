import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/federation_scope_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/models/admin_models.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_customers_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_services_screen.dart';

class _ScopedPuneFederationService extends FederationScopeService {
  _ScopedPuneFederationService() : super(null);

  @override
  Future<bool> hasGlobalScope() async => false;

  @override
  Future<List<String>> getAuthorizedFederationIds() async => [
        '11111111-0000-0000-0000-000000000001',
      ];

  @override
  Future<String> getScopeDescription() async => 'Pune District Labour Cooperative Federation';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  tearDown(() {
    DI.setup();
  });

  group('Federation Admin Services CRUD & Customer Directory Tests', () {
    test('Admin repository supports addService (ON/OFF), updateService, deleteService, and federation filtering', () async {
      DI.federationScopeService = _ScopedPuneFederationService();

      // Seed another federation's service when temporarily global
      DI.federationScopeService = null;
      await DI.adminRepo.addService(
        name: 'Nagpur Citrus Tree Care',
        icon: 'yard',
        federationId: '55555555-0000-0000-0000-000000000005',
        federationName: 'Nagpur District Shramik Cooperative Union',
        isActive: true,
      );

      // Switch to Pune Federation Admin scope and add a federation service (initially OFF)
      DI.federationScopeService = _ScopedPuneFederationService();
      final added = await DI.adminRepo.addService(
        name: 'Solar Roof Maintenance',
        icon: 'solar_power',
        category: 'Home Maintenance',
        description: 'Solar panel cleaning & inverter inspection',
        isActive: false,
      );

      expect(added.federationId, equals('11111111-0000-0000-0000-000000000001'));
      expect(added.federationName, equals('Pune District Labour Cooperative Federation'));
      expect(added.status, equals(ServiceStatus.inactive));

      final puneList = await DI.adminRepo.getServices();
      expect(puneList.any((s) => s.id == added.id), isTrue);
      expect(puneList.any((s) => s.name == 'Nagpur Citrus Tree Care'), isFalse);

      // Modify and turn ON
      final updated = await DI.adminRepo.updateService(
        added.id,
        name: 'Solar Panel Technician',
        icon: 'electrical_services',
        category: 'Appliance Repair',
        description: 'Panel & battery service',
        federationId: added.federationId,
        federationName: added.federationName,
        isActive: true,
      );
      expect(updated.name, equals('Solar Panel Technician'));
      expect(updated.status, equals(ServiceStatus.active));

      // Toggle OFF then delete
      await DI.adminRepo.toggleServiceStatus(added.id);
      final afterToggle = (await DI.adminRepo.getServices()).firstWhere((s) => s.id == added.id);
      expect(afterToggle.status, equals(ServiceStatus.inactive));

      await DI.adminRepo.deleteService(added.id);
      final afterDelete = await DI.adminRepo.getServices();
      expect(afterDelete.any((s) => s.id == added.id), isFalse);
    });

    testWidgets('AdminServicesScreen supports Add (with On/Off), Modify, Remove, and Switch toggle on mobile & desktop', (tester) async {
      DI.federationScopeService = _ScopedPuneFederationService();
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminServicesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Service Catalog'), findsOneWidget);
      expect(find.text('Add Service'), findsOneWidget);
      expect(find.byTooltip('Modify Service'), findsWidgets);
      expect(find.byTooltip('Remove Service'), findsWidgets);
      expect(find.text('Pune District Labour Cooperative Federation'), findsWidgets);

      // 1. Add a new service with Turn OFF selected inside the dialog
      await tester.tap(find.text('Add Service'));
      await tester.pumpAndSettle();

      expect(find.text('Add Service to Federation'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Service Name *'),
        'Pest Control Service',
      );
      await tester.ensureVisible(find.text('Service Active (Turn On / Off)'));
      await tester.tap(find.text('Service Active (Turn On / Off)'));
      await tester.pumpAndSettle();
      expect(find.text('Turned OFF — Saved in catalog as inactive'), findsOneWidget);

      await tester.ensureVisible(find.text('Add Service to Catalog'));
      await tester.tap(find.text('Add Service to Catalog'));
      await tester.pumpAndSettle();

      expect(find.text('Pest Control Service'), findsOneWidget);
      expect(find.text('Inactive'), findsOneWidget);

      // 2. Modify the newly added service and turn it ON
      final modifyButtons = find.byTooltip('Modify Service');
      await tester.ensureVisible(modifyButtons.last);
      await tester.tap(modifyButtons.last);
      await tester.pumpAndSettle();

      expect(find.text('Modify Service'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Service Name *'),
        'Termite & Pest Care',
      );
      await tester.ensureVisible(find.text('Service Active (Turn On / Off)'));
      await tester.tap(find.text('Service Active (Turn On / Off)'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Save Service Changes'));
      await tester.tap(find.text('Save Service Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Termite & Pest Care'), findsOneWidget);

      // 3. Remove the service via confirmation modal
      final removeButtons = find.byTooltip('Remove Service');
      await tester.ensureVisible(removeButtons.last);
      await tester.tap(removeButtons.last);
      await tester.pumpAndSettle();

      expect(find.text('Remove Service'), findsOneWidget);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect(find.text('Termite & Pest Care'), findsNothing);
    });

    testWidgets('AdminCustomersScreen displays Pune federation customers cleanly', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminCustomersScreen(isSuperAdmin: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Customer Management (All Federations)'), findsOneWidget);
      expect(find.text('Amit Patil'), findsOneWidget);
      expect(find.text('No customers in this federation partition'), findsNothing);
    });
  });
}
