import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_payments_screen.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_profile_settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    LocalStorageService.remove('shramsetu_skill_change_tickets_v1');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('Trade Skill Tickets, Federation UTR Payouts & Privacy Guard', () {
    test('raiseSkillChangeTicket leaves active trade unchanged until Admin verifies certificate', () async {
      const workerId = 'W1';
      await MockWorkerRepository().registerWorker(
        workerId: workerId,
        fullName: 'Ganesh Shinde',
        phone: '9876543210',
        skill: 'Plumbing & Pipe Fitting',
        trade: 'Plumbing & Pipe Fitting',
        experienceYears: 5,
        serviceLocation: 'Pune West',
      );

      await DI.workerRepo.raiseSkillChangeTicket(
        workerId: workerId,
        requestedTrade: 'Electrician',
        requestedSkill: 'Electrician',
        supportingDocPath: '$workerId/SKILL_CERTIFICATE-1.pdf',
        supportingDocName: 'iti_wireman_cert.pdf',
        reason: 'Completed ITI Wireman practical exam',
      );

      final beforeApproval = await DI.workerRepo.getWorkerProfile(workerId);
      expect(beforeApproval.trade, equals('Plumbing & Pipe Fitting'));

      final pendingTickets = await DI.adminRepo.getSkillChangeTickets();
      final ticket = pendingTickets.firstWhere((t) => t['worker_id'] == workerId);
      expect(ticket['status'], equals('PENDING'));
      expect(ticket['supporting_doc_name'], equals('iti_wireman_cert.pdf'));

      await DI.adminRepo.resolveSkillChangeTicket(
        ticketId: ticket['id'].toString(),
        workerId: workerId,
        isApproved: true,
        requestedTrade: 'Electrician',
        requestedSkill: 'Electrician',
        remarks: 'ITI certificate verified',
      );

      final afterApproval = await DI.workerRepo.getWorkerProfile(workerId);
      expect(afterApproval.trade, equals('Electrician'));

      final docs = await DI.adminRepo.getWorkerDocuments(workerId);
      final skillCert = docs.firstWhere((d) => d['document_type'] == 'SKILL_CERTIFICATE');
      expect(skillCert['status'], equals('APPROVED'));
    });

    test('releasePaymentPayout enforces verified bank and stores Transfer ID + UTR number', () async {
      const workerId = 'W1';
      await DI.adminRepo.updateWorkerBankVerificationStatus(
        workerId,
        status: 'PENDING',
        remarks: 'Reset for test',
      );

      expect(
        () => DI.adminRepo.releasePaymentPayout(
          paymentId: 'P1',
          utrNumber: 'UTR9988776655',
        ),
        throwsException,
      );

      await DI.adminRepo.updateWorkerBankVerificationStatus(
        workerId,
        status: 'APPROVED',
        remarks: 'Passbook verified',
      );

      final released = await DI.adminRepo.releasePaymentPayout(
        paymentId: 'P1',
        transferId: 'TRF-2026-PUNE01',
        utrNumber: 'utr4298123409',
      );

      expect(released.isPayoutReleased, isTrue);
      expect(released.allocatedTransferId, equals('TRF-2026-PUNE01'));
      expect(released.utrNumber, equals('UTR4298123409'));
    });

    test('MockAdminRepository redacts worker dob and gender from admin list', () async {
      final workers = await DI.adminRepo.getWorkers();
      expect(workers, isNotEmpty);
      for (final w in workers) {
        expect(w.dob, isNull);
        expect(w.gender, isNull);
      }
    });

    testWidgets('AdminWorkerVerificationDetailScreen hides Gender/DOB and shows Trade Skill Ticket', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.raiseSkillChangeTicket(
        workerId: 'W_INSPECT_SKILL',
        requestedTrade: 'Carpentry & Woodwork',
        requestedSkill: 'Carpentry & Woodwork',
        supportingDocPath: 'W_INSPECT_SKILL/cert.pdf',
        supportingDocName: 'carpentry_guild_cert.pdf',
        reason: 'Guild carpentry certification obtained',
      );

      final worker = WorkerProfile(
        id: 'W_INSPECT_SKILL',
        name: 'Suresh Kulkarni',
        profileImage: '',
        phone: '9876511122',
        skills: const ['Plumbing & Pipe Fitting'],
        trade: 'Plumbing & Pipe Fitting',
        experience: '5 Years',
        serviceLocation: 'Kothrud, Pune',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-01',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.7,
        completedJobs: 10,
        earnings: 4000,
        isAvailable: true,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        dob: '1994-03-15',
        gender: 'Male',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(
            worker: worker,
            isSuperAdmin: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Date of Birth'), findsNothing);
      expect(find.text('Gender'), findsNothing);
      expect(find.text('1994-03-15'), findsNothing);
      expect(find.text('Pending Trade Skill Change Ticket'), findsOneWidget);
      expect(find.text('Verify Cert & Apply Skill'), findsOneWidget);
    });

    testWidgets('WorkerProfileSettingsScreen Trade Skills requires raising ticket with certificate', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.registerWorker(
        workerId: 'w-skill-ui-1',
        fullName: 'Prakash More',
        phone: '9876599900',
        skill: 'Plumbing & Pipe Fitting',
        trade: 'Plumbing & Pipe Fitting',
        experienceYears: 4,
        serviceLocation: 'Kothrud, Pune',
      );
      LocalStorageService.setString('active_user_id', 'w-skill-ui-1');

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerProfileSettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Certificate Required'), findsOneWidget);
      await tester.tap(find.text('Trade Skills'));
      await tester.pumpAndSettle();

      expect(find.text('Request Trade Skill Change'), findsOneWidget);
      expect(find.text('Supporting Skill Certificate *'), findsOneWidget);
      expect(find.text('Raise Trade Skill Ticket'), findsOneWidget);
    });

    testWidgets('AdminPaymentsScreen shows Transfer ID and releases payout with UTR once bank verified', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.adminRepo.updateWorkerBankVerificationStatus(
        'W1',
        status: 'APPROVED',
        remarks: 'Bank verified for payout test',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AdminPaymentsScreen(isSuperAdmin: false),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Transfer ID: TRF-'), findsAtLeastNWidgets(1));
      expect(find.text('Release Payment & Enter UTR'), findsOneWidget);

      await tester.tap(find.text('Release Payment & Enter UTR'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Bank UTR / Reference Number *'),
        'UTR2026991122',
      );
      await tester.tap(find.text('Release Payout'));
      await tester.pumpAndSettle();

      expect(find.text('UTR Number: UTR2026991122'), findsOneWidget);
    });
  });
}
