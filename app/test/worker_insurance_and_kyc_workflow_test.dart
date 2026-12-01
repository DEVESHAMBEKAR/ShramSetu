import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/insurance_models.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_earnings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  tearDown(() {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
  });

  group('Worker Insurance Application, Serial Policy Series & Cancel/Restart Flow', () {
    test('Worker does NOT have auto-assigned insurance by default', () async {
      final workerRepo = MockWorkerRepository();
      final adminRepo = MockAdminRepository();

      const newWorkerId = 'worker-uuid-unapplied-99';

      final initialWorkerIns = await workerRepo.getWorkerInsurance(newWorkerId);
      final initialAdminIns = await adminRepo.getWorkerInsurance(newWorkerId);

      expect(initialWorkerIns, isNull);
      expect(initialAdminIns, isNull);
    });

    test('Worker applies for insurance -> immediately visible at Admin welfare & verification repos serially', () async {
      final workerRepo = MockWorkerRepository();
      final adminRepo = MockAdminRepository();
      const workerA = 'worker-serial-a';
      const workerB = 'worker-serial-b';

      final appliedA = await workerRepo.applyForInsurance(workerA);
      final appliedB = await workerRepo.applyForInsurance(workerB);

      expect(appliedA.status, equals(InsuranceStatus.pending));
      expect(appliedA.isPendingApproval, isTrue);
      expect(appliedA.requestSerial, isNotNull);
      expect(appliedB.requestSerial, equals((appliedA.requestSerial ?? 0) + 1));

      final adminSeenA = await adminRepo.getWorkerInsurance(workerA);
      expect(adminSeenA, isNotNull);
      expect(adminSeenA!.isPendingApproval, isTrue);

      final welfareList = await adminRepo.getWelfareRecords();
      expect(welfareList.any((r) => r.workerId == workerA && r.sourceTable == 'insurance'), isTrue);
      expect(welfareList.any((r) => r.workerId == workerB && r.sourceTable == 'insurance'), isTrue);

      final approvedA = await adminRepo.approveWorkerInsurance(workerA, remarks: 'Verified serial A');
      final approvedB = await adminRepo.approveWorkerInsurance(workerB, remarks: 'Verified serial B');

      final year = DateTime.now().year;
      final expectedPrefixA = 'POL-$year-${appliedA.requestSerial.toString().padLeft(4, '0')}-';
      final expectedPrefixB = 'POL-$year-${appliedB.requestSerial.toString().padLeft(4, '0')}-';

      expect(approvedA.policyNumber, startsWith(expectedPrefixA));
      expect(approvedB.policyNumber, startsWith(expectedPrefixB));
      expect(approvedA.maskedPolicyNumber, startsWith('POL-••••-'));

      // Re-applying once approved does NOT reset or require re-approval
      final reApplyAttempt = await workerRepo.applyForInsurance(workerA);
      expect(reApplyAttempt.status, equals(InsuranceStatus.active));
      expect(reApplyAttempt.policyNumber, equals(approvedA.policyNumber));
    });

    test('Admin can cancel and restart an active insurance policy preserving serial & policy number', () async {
      final workerRepo = MockWorkerRepository();
      final adminRepo = MockAdminRepository();
      const workerId = 'worker-cancel-restart-1';

      await workerRepo.applyForInsurance(workerId);
      final approved = await adminRepo.approveWorkerInsurance(workerId, remarks: 'Approved for testing');

      final cancelled = await adminRepo.cancelWorkerInsurance(workerId, remarks: 'Temporary suspension test');
      expect(cancelled.status, equals(InsuranceStatus.cancelled));
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.policyNumber, equals(approved.policyNumber));
      expect(cancelled.requestSerial, equals(approved.requestSerial));

      final restarted = await adminRepo.restartWorkerInsurance(workerId, remarks: 'Reactivated after check');
      expect(restarted.status, equals(InsuranceStatus.active));
      expect(restarted.isApproved, isTrue);
      expect(restarted.policyNumber, equals(approved.policyNumber));
      expect(restarted.requestSerial, equals(approved.requestSerial));
    });

    testWidgets('AdminWorkerVerificationDetailScreen analyzes request, approves serially, cancels, and restarts', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final worker = WorkerProfile(
        id: 'w-ins-lifecycle-ui',
        name: 'Prakash Jadhav',
        profileImage: '',
        phone: '9822112233',
        skills: const ['Electrician'],
        experience: '5 Years',
        serviceLocation: 'Kothrud, Pune',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-01',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.9,
        completedJobs: 15,
        earnings: 12000,
        isAvailable: true,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        bankVerified: true,
        bankVerificationStatus: 'APPROVED',
      );

      await DI.workerRepo.applyForInsurance(worker.id);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(
            worker: worker,
            isSuperAdmin: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Eligibility & Risk Analysis'), findsOneWidget);
      expect(find.text('Pending Approval'), findsAtLeastNWidgets(1));
      expect(find.text('Approve & Generate Serial Policy'), findsOneWidget);

      await tester.ensureVisible(find.text('Approve & Generate Serial Policy'));
      await tester.tap(find.text('Approve & Generate Serial Policy'));
      await tester.pumpAndSettle();

      expect(find.text('Active Policy'), findsAtLeastNWidgets(1));
      expect(find.text('Cancel Insurance Policy'), findsOneWidget);

      await tester.ensureVisible(find.text('Cancel Insurance Policy'));
      await tester.tap(find.text('Cancel Insurance Policy'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel Worker Insurance'), findsOneWidget);
      await tester.tap(find.text('Cancel Insurance'));
      await tester.pumpAndSettle();

      expect(find.text('Cancelled'), findsAtLeastNWidgets(1));
      expect(find.text('Restart Insurance Policy'), findsOneWidget);

      await tester.ensureVisible(find.text('Restart Insurance Policy'));
      await tester.tap(find.text('Restart Insurance Policy'));
      await tester.pumpAndSettle();

      expect(find.text('Active Policy'), findsAtLeastNWidgets(1));
      expect(find.text('Cancel Insurance Policy'), findsOneWidget);
    });

    testWidgets('WorkerEarningsScreen hides Apply button once insurance is approved by Admin', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.applyForInsurance('w101');
      final approved = await DI.adminRepo.approveWorkerInsurance('w101');
      LocalStorageService.setString('active_user_id', 'w101');

      await tester.pumpWidget(const MaterialApp(home: WorkerEarningsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Apply for ₹5,00,000 Group Insurance'), findsNothing);
      expect(find.text('Active Policy'), findsOneWidget);
      expect(find.textContaining(approved.policyNumber), findsAtLeastNWidgets(1));
      expect(find.textContaining('No further application required'), findsOneWidget);
    });

    test('Admin getWorkerDocuments returns canonical verification documents even for fast-onboarding workers', () async {
      final adminRepo = MockAdminRepository();
      const workerId = 'fast-onboarded-worker-456';

      final docs = await adminRepo.getWorkerDocuments(workerId);
      expect(docs, isNotEmpty);
      expect(docs.length, equals(3));
      expect(docs.any((d) => d['document_type'] == 'IDENTITY'), isTrue);
      expect(docs.any((d) => d['document_type'] == 'ADDRESS'), isTrue);
      expect(docs.any((d) => d['document_type'] == 'SKILL_CERTIFICATE'), isTrue);
    });
  });
}
