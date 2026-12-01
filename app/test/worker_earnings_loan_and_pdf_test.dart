import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/insurance_models.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/worker_earnings_slip_service.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_earnings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    MockWorkerRepository.sharedWelfareStore.clear();
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
  });

  group('Worker Tool Upgrade Loan & Tax Slip PDF Tests', () {
    test('WorkerEarningsSlipService builds valid PDF bytes with settled items, cess, and loan status', () async {
      final worker = WorkerProfile(
        id: 'w-pdf-test-1',
        name: 'Devesh Ambekar',
        profileImage: '',
        phone: '9876543210',
        skills: const ['Plumbing & Pipe Fitting'],
        trade: 'Plumbing & Pipe Fitting',
        experience: '4 Years',
        rating: 4.9,
        completedJobs: 18,
        earnings: 12450,
        isVerified: true,
        isAvailable: true,
        verificationStatus: VerificationStatus.approved,
        serviceLocation: 'Katraj, Pune',
        guildId: 'SS-IN-PUN-000002',
        guildName: 'Pune District Labour Cooperative Federation',
        workerCode: 'SS-IN-PUN-000002',
        bankAccountHolder: 'Devesh Ambekar',
        bankName: 'SBI',
        bankAccountNumber: '457381451928',
        ifscCode: 'SBIN0004189',
        bankVerified: true,
        bankVerificationStatus: 'APPROVED',
      );

      final ins = WorkerInsuranceModel(
        id: 'ins-1',
        workerId: worker.id,
        providerName: 'Maharashtra Welfare Pool',
        policyNumber: 'POL-2026-0001-4821',
        requestSerial: 1,
        policySeries: 'POL-2026',
        coverageType: 'Accidental & Medical Health Cover',
        coverageAmount: 500000,
        startDate: DateTime(2026, 12, 1),
        expiryDate: DateTime(2027, 12, 1),
        status: InsuranceStatus.active,
        verificationStatus: InsuranceVerificationStatus.verified,
      );

      final bytes = await WorkerEarningsSlipService.buildEarningsSlipPdf(
        worker: worker,
        periodLabel: 'THIS MONTH',
        periodEarnings: 4850,
        periodJobsCount: 2,
        items: [
          EarningsSlipPayoutItem(
            title: 'Job #BK1001',
            bookingId: 'BK1001',
            subtitle: 'Escrow Released | Transfer: TRF-1001 | UTR: UTR88219922',
            amount: 2450,
            date: DateTime(2026, 12, 1),
          ),
          EarningsSlipPayoutItem(
            title: 'Job #BK1002',
            bookingId: 'BK1002',
            subtitle: 'Escrow Released | Transfer: TRF-1002 | UTR: UTR88219999',
            amount: 2400,
            date: DateTime(2026, 12, 2),
          ),
        ],
        insurance: ins,
        toolLoan: {'amount': 15000, 'status': 'APPROVED'},
        generatedAt: DateTime(2026, 12, 2),
      );

      expect(bytes.length, greaterThan(500));
      expect(ascii.decode(bytes.sublist(0, 5)), equals('%PDF-'));

      final emptyPeriodBytes = await WorkerEarningsSlipService.buildEarningsSlipPdf(
        worker: worker,
        periodLabel: 'TODAY',
        periodEarnings: 0,
        periodJobsCount: 0,
        items: const [],
        generatedAt: DateTime(2026, 12, 2),
      );
      expect(ascii.decode(emptyPeriodBytes.sublist(0, 5)), equals('%PDF-'));
    });

    test('Tool Upgrade Loan validates limits, surfaces in Admin welfare, and reflects approval', () async {
      await expectLater(
        DI.workerRepo.applyForToolLoan(
          workerId: 'w101',
          amount: 25000,
          purpose: 'Rotary drill kit',
        ),
        throwsException,
      );

      final applied = await DI.workerRepo.applyForToolLoan(
        workerId: 'w101',
        amount: 15000,
        purpose: 'Bosch rotary hammer drill and pipe crimping tools',
        toolCategory: 'Plumbing & Pipe Fitting Equipment',
      );
      expect(applied['status'], equals('PENDING'));
      expect(applied['amount'], equals(15000));

      // Duplicate concurrent application returns existing pending loan cleanly
      final secondCall = await DI.workerRepo.applyForToolLoan(
        workerId: 'w101',
        amount: 10000,
        purpose: 'Another toolkit',
      );
      expect(secondCall['id'], equals(applied['id']));

      // Visible in Admin Welfare & Benefits queue
      final adminRecords = await DI.adminRepo.getWelfareRecords();
      final match = adminRecords.where((r) => r.id == applied['id']).firstOrNull;
      expect(match, isNotNull);
      expect(match!.status, equals('PENDING'));
      expect(match.amount, equals(15000));

      // Admin approves request
      await DI.adminRepo.updateWelfareRecordStatus(
        match.id,
        status: 'APPROVED',
        sourceTable: 'welfare',
        workerId: 'w101',
        remarks: 'Sanctioned 0% cooperative equipment finance',
      );

      final workerLoans = await DI.workerRepo.getWelfareBenefits('w101');
      expect(workerLoans.first['status'], equals('APPROVED'));
      expect(workerLoans.first['admin_remarks'], equals('Sanctioned 0% cooperative equipment finance'));
    });

    testWidgets('WorkerEarningsScreen enables Tool Upgrade Loan application and Tax Slip PDF download button', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.registerWorker(
        workerId: 'w-earn-ui-1',
        fullName: 'Devesh',
        phone: '8668266766',
        skill: 'Plumbing & Pipe Fitting',
        experienceYears: 3,
        serviceLocation: 'Katraj, Pune',
      );
      LocalStorageService.setString('active_user_id', 'w-earn-ui-1');

      await tester.pumpWidget(const MaterialApp(home: WorkerEarningsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Tool Upgrade Loan'), findsOneWidget);
      expect(find.text('Eligible'), findsOneWidget);
      expect(find.text('Download Tax & Earnings Slip (PDF)'), findsOneWidget);

      await tester.ensureVisible(find.text('Tool Upgrade Loan'));
      await tester.tap(find.text('Tool Upgrade Loan'));
      await tester.pumpAndSettle();

      expect(find.text('Apply for Tool Upgrade Loan'), findsOneWidget);
      await tester.tap(find.text('₹15000'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Tools / Equipment Needed *'),
        'Pipe threading & inspection camera kit',
      );
      await tester.tap(find.text('Submit Loan Request'));
      await tester.pumpAndSettle();

      expect(find.text('Pending Review'), findsOneWidget);
      expect(find.text('₹15000'), findsOneWidget);
    });
  });
}
