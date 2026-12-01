import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/federation_scope_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_welfare_screen.dart';

class _ScopedPuneWelfareService extends FederationScopeService {
  _ScopedPuneWelfareService() : super(null);

  @override
  Future<bool> hasGlobalScope() async => false;

  @override
  Future<List<String>> getAuthorizedFederationIds() async => [
        '11111111-0000-0000-0000-000000000001',
      ];

  @override
  Future<String> getScopeDescription() async => 'Pune District Labour Cooperative Federation';
}

class _ScopedEmptyFedWelfareService extends FederationScopeService {
  _ScopedEmptyFedWelfareService() : super(null);

  @override
  Future<bool> hasGlobalScope() async => false;

  @override
  Future<List<String>> getAuthorizedFederationIds() async => [
        '44444444-0000-0000-0000-000000000004',
      ];

  @override
  Future<String> getScopeDescription() async => 'Chhatrapati Sambhajinagar Cooperative';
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

  group('AdminWelfareScreen Welfare & Benefits Tests', () {
    test('Repository scopes welfare records by federation and supports creating & approving benefits', () async {
      // Seed Nagpur worker benefit under global scope
      await DI.adminRepo.createWelfareRecord(
        workerId: 'W6',
        type: 'Medical Grant',
        amount: 25000,
        description: 'Nagpur hospital reimbursement',
        status: 'PENDING',
      );

      DI.federationScopeService = _ScopedPuneWelfareService();
      final puneRecords = await DI.adminRepo.getWelfareRecords();
      expect(puneRecords.any((r) => r.details.contains('Nagpur hospital reimbursement')), isFalse);
      expect(puneRecords.any((r) => r.title == 'Tool Loan Applications'), isTrue);

      final created = await DI.adminRepo.createWelfareRecord(
        workerId: 'W1',
        type: 'Tool Loan',
        amount: 12000,
        description: 'Pune electrician kit subsidy',
        status: 'PENDING',
      );
      expect(created.federationId, equals('11111111-0000-0000-0000-000000000001'));

      await DI.adminRepo.updateWelfareRecordStatus(
        created.id,
        status: 'APPROVED',
        sourceTable: created.sourceTable,
        workerId: created.workerId,
        remarks: 'Verified and approved by Pune committee',
      );
      final afterApprove = (await DI.adminRepo.getWelfareRecords()).firstWhere((r) => r.id == created.id);
      expect(afterApprove.status, equals('APPROVED'));
    });

    testWidgets('AdminWelfareScreen never renders blank page when a federation has 0 benefit applications', (tester) async {
      DI.federationScopeService = _ScopedEmptyFedWelfareService();
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AdminWelfareScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Welfare & Benefits'), findsOneWidget);
      expect(find.text('Active Cooperative Welfare Programs'), findsOneWidget);
      expect(find.text('Health & Accident Cover'), findsOneWidget);
      expect(find.text('No benefit applications in "All"'), findsOneWidget);
      expect(find.text('Issue Welfare Benefit'), findsOneWidget);
    });

    testWidgets('AdminWelfareScreen renders Pune records, supports issuing benefit & approving via inspect modal', (tester) async {
      DI.federationScopeService = _ScopedPuneWelfareService();
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AdminWelfareScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Welfare & Benefits'), findsOneWidget);
      expect(find.text('Tool Loan Applications'), findsOneWidget);
      expect(find.text('Hospitalization Cover Claim'), findsOneWidget);

      // Issue new benefit via AppBar CTA
      await tester.tap(find.text('Issue Benefit'));
      await tester.pumpAndSettle();
      expect(find.text('Issue Welfare Benefit'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Details / Purpose *'),
        'Safety harness & insulated ladder grant',
      );
      await tester.tap(find.text('Save & Issue Benefit'));
      await tester.pumpAndSettle();

      expect(find.text('Safety harness & insulated ladder grant'), findsOneWidget);

      // Inspect Tool Loan record and approve it
      await tester.tap(find.text('Tool Loan Applications'));
      await tester.pumpAndSettle();
      expect(find.text('Inspect Welfare Benefit'), findsOneWidget);

      await tester.tap(find.text('Approve Benefit'));
      await tester.pumpAndSettle();
      expect(find.text('APPROVED'), findsAtLeastNWidgets(1));
    });
  });
}
