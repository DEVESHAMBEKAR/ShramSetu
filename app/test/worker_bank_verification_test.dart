import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/federation_models.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/data/repositories/supabase_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_profile_settings_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_registration_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
  });

  group('Worker Bank Account Payload, Update & Admin Verification Flow', () {
    test('buildRegistrationWorkerPayload persists bank details with PENDING verification status', () {
      final fed = FederationModel.defaultFederations.first;
      final payload = SupabaseWorkerRepository.buildRegistrationWorkerPayload(
        workerId: 'w-bank-payload-1',
        structuredBio: 'Certified Electrical artisan',
        experienceYears: 3,
        serviceLocation: 'Kothrud, Pune',
        serviceAreas: const ['Kothrud, Pune'],
        targetFederation: fed,
        effectiveTrade: 'Electrical',
        effectiveSkill: 'Wiring & Panels',
        membershipId: 'FED-PUN-9001',
        bankAccountHolder: 'Ganesh Shinde',
        bankAccountNumber: '1234 5678 9012',
        ifscCode: 'sbin0001234',
        bankName: 'State Bank of India',
        branchName: 'Kothrud Branch',
        upiId: 'ganesh@okicici',
      );

      expect(payload['bank_account_holder'], equals('Ganesh Shinde'));
      expect(payload['bank_account_number'], equals('123456789012'));
      expect(payload['ifsc_code'], equals('SBIN0001234'));
      expect(payload['bank_name'], equals('State Bank of India'));
      expect(payload['branch_name'], equals('Kothrud Branch'));
      expect(payload['upi_id'], equals('ganesh@okicici'));
      expect(payload['bank_verified'], isFalse);
      expect(payload['bank_verification_status'], equals('PENDING'));
    });

    test('buildRegistrationWorkerPayload omits blank optional bank fields', () {
      final fed = FederationModel.defaultFederations.first;
      final payload = SupabaseWorkerRepository.buildRegistrationWorkerPayload(
        workerId: 'w-bank-payload-2',
        structuredBio: 'Artisan bio',
        experienceYears: 1,
        serviceLocation: 'Kothrud',
        serviceAreas: const ['Kothrud'],
        targetFederation: fed,
        effectiveTrade: 'Plumbing',
        effectiveSkill: 'Pipe Repair',
        membershipId: 'FED-PUN-9002',
        bankAccountHolder: '  ',
        bankAccountNumber: '',
        ifscCode: ' ',
        bankName: null,
        branchName: '  ',
        upiId: '',
      );

      expect(payload.containsKey('bank_account_holder'), isFalse);
      expect(payload.containsKey('bank_account_number'), isFalse);
      expect(payload.containsKey('ifsc_code'), isFalse);
      expect(payload.containsKey('bank_name'), isFalse);
      expect(payload.containsKey('branch_name'), isFalse);
      expect(payload.containsKey('upi_id'), isFalse);
      expect(payload.containsKey('bank_verified'), isFalse);
    });

    test('MockWorkerRepository saves and updates bank details and resets verification to PENDING', () async {
      await DI.workerRepo.registerWorker(
        workerId: 'w-bank-update-1',
        fullName: 'Ramesh Patil',
        phone: '9876501234',
        skill: 'Plumbing',
        experienceYears: 4,
        serviceLocation: 'Pune',
        bankAccountHolder: 'Ramesh Patil',
        bankAccountNumber: '987654321012',
        ifscCode: 'MAHB0000123',
        bankName: 'Bank of Maharashtra',
      );

      final initial = await DI.workerRepo.getWorkerProfile('w-bank-update-1');
      expect(initial.hasBankDetails, isTrue);
      expect(initial.maskedAccountNumber, equals('•••• 1012'));
      expect(initial.bankVerified, isFalse);
      expect(initial.bankVerificationStatus, equals('PENDING'));

      await DI.adminRepo.updateWorkerBankVerificationStatus(
        'w-bank-update-1',
        status: 'APPROVED',
        remarks: 'Verified passbook front page',
      );

      final verifiedProfile = await DI.workerRepo.getWorkerProfile('w-bank-update-1');
      expect(verifiedProfile.bankVerified, isTrue);
      expect(verifiedProfile.bankVerificationStatus, equals('APPROVED'));

      await DI.workerRepo.updateWorkerBankDetails(
        'w-bank-update-1',
        accountHolderName: 'Ramesh S Patil',
        accountNumber: '112233445566',
        ifscCode: 'icic0000456',
        bankName: 'ICICI Bank',
        branchName: 'Baner',
        upiId: 'ramesh@okicici',
      );

      final rePending = await DI.workerRepo.getWorkerProfile('w-bank-update-1');
      expect(rePending.bankAccountHolder, equals('Ramesh S Patil'));
      expect(rePending.bankName, equals('ICICI Bank'));
      expect(rePending.ifscCode, equals('ICIC0000456'));
      expect(rePending.upiId, equals('ramesh@okicici'));
      expect(rePending.bankVerified, isFalse);
      expect(rePending.bankVerificationStatus, equals('PENDING'));
    });

    test('MockAdminRepository updateWorkerBankVerificationStatus syncs BANK_PASSBOOK document and history', () async {
      const workerId = 'W1';
      await DI.workerRepo.registerWorker(
        workerId: workerId,
        fullName: 'Ganesh Shinde',
        phone: '9876543210',
        skill: 'Electrician',
        experienceYears: 5,
        serviceLocation: 'Pune West',
        bankAccountHolder: 'Ganesh Shinde',
        bankAccountNumber: '445566778899',
        ifscCode: 'SBIN0004567',
        bankName: 'State Bank of India',
      );
      await MockWorkerRepository().submitVerificationDocument(
        workerId,
        'BANK_PASSBOOK',
        '$workerId/passbook.jpg',
        'passbook_front.jpg',
        'image/jpeg',
        102400,
      );

      await DI.adminRepo.updateWorkerBankVerificationStatus(
        workerId,
        status: 'FLAGGED',
        remarks: 'Passbook IFSC code blurred, please re-upload',
      );

      final docsAfterFlag = await DI.adminRepo.getWorkerDocuments(workerId);
      final passbookFlagged = docsAfterFlag.firstWhere((d) => d['document_type'] == 'BANK_PASSBOOK');
      expect(passbookFlagged['status'], equals('FLAGGED'));

      await DI.adminRepo.updateWorkerBankVerificationStatus(
        workerId,
        status: 'APPROVED',
        remarks: 'Clear passbook uploaded and matched',
      );

      final docsAfterApprove = await DI.adminRepo.getWorkerDocuments(workerId);
      final passbookApproved = docsAfterApprove.firstWhere((d) => d['document_type'] == 'BANK_PASSBOOK');
      expect(passbookApproved['status'], equals('APPROVED'));

      final history = await DI.adminRepo.getVerificationHistory(workerId);
      expect(
        history.any((h) => h.action == 'BANK_VERIFIED' && (h.remarks ?? '').contains('Clear passbook')),
        isTrue,
      );
    });

    testWidgets('AdminWorkerVerificationDetailScreen shows bank inspection card and blocks approval until verified', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final worker = WorkerProfile(
        id: 'W_TEST_BANK_GATE',
        name: 'Vikram Joshi',
        profileImage: '',
        phone: '9988776655',
        skills: const ['Plumbing'],
        experience: '4+ years',
        serviceLocation: 'Kothrud, Pune',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-01',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.5,
        completedJobs: 0,
        earnings: 0,
        isAvailable: true,
        isVerified: false,
        verificationStatus: VerificationStatus.underReview,
        bankAccountHolder: 'Vikram Joshi',
        bankAccountNumber: '554433221100',
        ifscCode: 'SBIN0001122',
        bankName: 'State Bank of India',
        bankVerified: false,
        bankVerificationStatus: 'PENDING',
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

      expect(find.text('Bank & Payout Inspection'), findsOneWidget);
      expect(find.text('State Bank of India'), findsOneWidget);
      expect(find.text('SBIN0001122'), findsOneWidget);
      expect(find.text('Verify Bank & Passbook'), findsOneWidget);

      await tester.ensureVisible(find.text('Approve Worker'));
      await tester.tap(find.text('Approve Worker'));
      await tester.pumpAndSettle();

      expect(find.text('Complete Verification Before Approval'), findsOneWidget);
      expect(find.textContaining('BANK PASSBOOK'), findsAtLeastNWidgets(1));
    });

    testWidgets('WorkerRegistrationScreen displays payout bank account fields and passbook upload tile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerRegistrationScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('5. Payout Bank Account Details'), findsOneWidget);
      expect(find.text('Account Holder Name *'), findsOneWidget);
      expect(find.text('Bank Name *'), findsOneWidget);
      expect(find.text('Bank Account Number *'), findsOneWidget);
      expect(find.text('IFSC Code *'), findsOneWidget);
      expect(find.text('6. Verification Documents'), findsOneWidget);
      expect(find.text('22. Bank Passbook / Cancelled Cheque *'), findsOneWidget);
    });

    testWidgets('WorkerProfileSettingsScreen displays Bank & Payout Account tile and edit modal', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.registerWorker(
        workerId: 'w-profile-bank-test',
        fullName: 'Mahesh Kadam',
        phone: '9822001122',
        skill: 'Carpentry',
        experienceYears: 6,
        serviceLocation: 'Kothrud, Pune',
        bankAccountHolder: 'Mahesh Kadam',
        bankAccountNumber: '112233445566',
        ifscCode: 'SBIN0001234',
        bankName: 'State Bank of India',
      );
      LocalStorageService.setString('active_user_id', 'w-profile-bank-test');

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerProfileSettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bank & Payout Account'), findsOneWidget);
      expect(find.textContaining('State Bank of India (•••• 5566)'), findsOneWidget);
      expect(find.text('Pending Admin'), findsOneWidget);

      await tester.tap(find.text('Bank & Payout Account'));
      await tester.pumpAndSettle();

      expect(find.text('Bank Passbook / Cancelled Cheque'), findsOneWidget);
      expect(find.text('Save Bank Details'), findsOneWidget);
    });

    test('updateWorkerBankDetails creates a pending request and approval syncs docs, request, and worker profile', () async {
      await DI.workerRepo.updateWorkerBankDetails(
        'W1',
        accountHolderName: 'Devesh Ambekar',
        accountNumber: '457381451928',
        ifscCode: 'SBIN0004189',
        bankName: 'SBI',
        branchName: 'Katraj',
        upiId: 'devesh@oksbi',
      );

      final requests = await DI.adminRepo.getBankChangeRequests();
      final pending = requests.where((r) => r['worker_id'] == 'W1' && r['status'] == 'PENDING').toList();
      expect(pending, isNotEmpty);
      expect(pending.first['bank_account_holder'], equals('Devesh Ambekar'));
      expect(pending.first['bank_account_number'], equals('457381451928'));
      expect(pending.first['ifsc_code'], equals('SBIN0004189'));
      expect(pending.first['bank_name'], equals('SBI'));

      final details = await DI.adminRepo.getWorkerBankDetails('W1');
      expect(details?['bank_account_number'], equals('457381451928'));
      expect(details?['bank_verified'], isFalse);

      await DI.adminRepo.resolveBankChangeRequest(
        requestId: pending.first['id'].toString(),
        workerId: 'W1',
        status: 'APPROVED',
        remarks: 'Verified and matched passbook',
      );

      final afterApproval = await DI.adminRepo.getBankChangeRequests();
      final resolved = afterApproval.firstWhere((r) => r['worker_id'] == 'W1');
      expect(resolved['status'], equals('APPROVED'));

      final updatedWorker = (await DI.adminRepo.getWorkers()).firstWhere((w) => w.id == 'W1');
      expect(updatedWorker.bankVerified, isTrue);
      expect(updatedWorker.bankVerificationStatus, equals('APPROVED'));
      expect(updatedWorker.bankAccountNumber, equals('457381451928'));
    });

    test('updateDocumentStatus on BANK_PASSBOOK syncs bank verification status and request state', () async {
      await DI.workerRepo.updateWorkerBankDetails(
        'W1',
        accountHolderName: 'Ganesh Shinde',
        accountNumber: '123456789000',
        ifscCode: 'SBIN0001111',
        bankName: 'State Bank of India',
      );
      await MockWorkerRepository().submitVerificationDocument(
        'W1',
        'BANK_PASSBOOK',
        'W1/passbook.png',
        'passbook.png',
        'image/png',
        12000,
      );

      final docs = await DI.adminRepo.getWorkerDocuments('W1');
      final passbookDoc = docs.firstWhere((d) => d['document_type'] == 'BANK_PASSBOOK');

      await DI.adminRepo.updateDocumentStatus(
        passbookDoc['id'].toString(),
        'APPROVED',
        remarks: 'Passbook verified',
      );

      final details = await DI.adminRepo.getWorkerBankDetails('W1');
      expect(details?['bank_verified'], isTrue);
      expect(details?['bank_verification_status'], equals('APPROVED'));
    });

    testWidgets('AdminWorkerVerificationDetailScreen hydrates bank details when initial worker omits them', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.updateWorkerBankDetails(
        'W_HYDRATE_BANK',
        accountHolderName: 'Devesh',
        accountNumber: '457381451928',
        ifscCode: 'SBIN0004189',
        bankName: 'SBI',
      );

      final bareWorker = WorkerProfile(
        id: 'W_HYDRATE_BANK',
        name: 'Devesh',
        profileImage: '',
        phone: '8668266766',
        skills: const ['Plumbing & Pipe Fitting'],
        experience: '3 Years',
        serviceLocation: 'Katraj, Pune',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'SS-IN-PUN-000002',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.8,
        completedJobs: 1,
        earnings: 0,
        isAvailable: true,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(
            worker: bareWorker,
            isSuperAdmin: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bank & Payout Inspection'), findsOneWidget);
      expect(find.text('SBI'), findsOneWidget);
      expect(find.text('457381451928'), findsOneWidget);
      expect(find.text('SBIN0004189'), findsOneWidget);
      expect(find.text('Not provided'), findsNothing);
    });
  });
}
