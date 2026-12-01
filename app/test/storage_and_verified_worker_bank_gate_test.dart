import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/repositories/i_storage_repository.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_dashboard_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_job_requests_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_main_layout.dart';
import 'package:app/shared/widgets/document_viewer/document_viewer_modal.dart';

class _Failing404StorageRepository implements IStorageRepository {
  @override
  Future<void> deleteFile({required StorageBucket bucket, required String path}) async {}

  @override
  Future<String> getSignedUrl({
    required StorageBucket bucket,
    required String path,
    int expiresIn = 3600,
  }) async {
    throw Exception(
      'StorageException(message: Object not found, statusCode: 404, error: not_found)',
    );
  }

  @override
  Future<String> uploadFile({
    required StorageBucket bucket,
    required String path,
    required Uint8List fileBytes,
    String? mimeType,
  }) async =>
      path;
}

WorkerProfile _buildWorker({
  required String id,
  required bool isVerified,
  String? bankAccountNumber,
  String? ifscCode,
  bool bankVerified = false,
  String bankVerificationStatus = 'UNSUBMITTED',
}) {
  return WorkerProfile(
    id: id,
    name: 'Test Artisan',
    profileImage: '',
    phone: '9876543210',
    skills: const ['Plumbing'],
    experience: '4+ years',
    rating: 4.8,
    completedJobs: 12,
    earnings: 4500,
    isAvailable: true,
    isVerified: isVerified,
    verificationStatus: isVerified ? VerificationStatus.approved : VerificationStatus.underReview,
    serviceLocation: 'Kothrud, Pune',
    guildName: 'Pune Plumbers Guild',
    guildId: 'MH-PUN-01',
    bankAccountHolder: bankAccountNumber != null ? 'Test Artisan' : null,
    bankAccountNumber: bankAccountNumber,
    ifscCode: ifscCode,
    bankName: bankAccountNumber != null ? 'State Bank of India' : null,
    bankVerified: bankVerified,
    bankVerificationStatus: bankVerificationStatus,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late WorkerProfile originalWorker;

  setUp(() async {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
    originalWorker = MockWorkerRepository().currentWorker;
  });

  tearDown(() async {
    MockWorkerRepository().currentWorker = originalWorker;
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
  });

  group('Verified Worker Bank Gate & Storage 404 Fallback', () {
    test('WorkerProfile.requiresBankVerificationForWork only locks verified workers missing verified bank details', () {
      final unverifiedWorker = _buildWorker(
        id: 'w-unverified',
        isVerified: false,
      );
      expect(unverifiedWorker.requiresBankVerificationForWork, isFalse);

      final verifiedMissingBank = _buildWorker(
        id: 'w-verified-nobank',
        isVerified: true,
      );
      expect(verifiedMissingBank.requiresBankVerificationForWork, isTrue);

      final verifiedPendingBank = _buildWorker(
        id: 'w-verified-pendingbank',
        isVerified: true,
        bankAccountNumber: '123456789012',
        ifscCode: 'SBIN0001234',
        bankVerified: false,
        bankVerificationStatus: 'PENDING',
      );
      expect(verifiedPendingBank.requiresBankVerificationForWork, isTrue);

      final verifiedWithApprovedBank = _buildWorker(
        id: 'w-verified-bank-ok',
        isVerified: true,
        bankAccountNumber: '123456789012',
        ifscCode: 'SBIN0001234',
        bankVerified: true,
        bankVerificationStatus: 'APPROVED',
      );
      expect(verifiedWithApprovedBank.requiresBankVerificationForWork, isFalse);
    });

    testWidgets('WorkerMainLayout shows Bank tab & auto-opens popup for currently verified worker without bank details', (tester) async {
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      MockWorkerRepository().currentWorker = _buildWorker(
        id: 'w-main-unbanked',
        isVerified: true,
      );
      LocalStorageService.setString('active_user_id', 'w-main-unbanked');
      LocalStorageService.setString('active_worker_id', 'w-main-unbanked');

      await tester.pumpWidget(const MaterialApp(home: WorkerMainLayout()));
      await tester.pumpAndSettle();

      // Popup auto-opens on initial load
      expect(find.text('Add Payout Bank Account'), findsOneWidget);
      expect(find.text('Action Required: Bank Details Missing'), findsOneWidget);

      // Dismiss popup and confirm the 5th Bank navigation item is present
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bank Setup (Required)'), findsOneWidget);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Job Requests'), findsOneWidget);
      expect(find.text('Earnings & Payouts'), findsOneWidget);
      expect(find.text('Profile & Guild'), findsOneWidget);
    });

    testWidgets('WorkerMainLayout hides Bank tab and popup once bank account is verified by Admin', (tester) async {
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      MockWorkerRepository().currentWorker = _buildWorker(
        id: 'w-main-banked',
        isVerified: true,
        bankAccountNumber: '112233445566',
        ifscCode: 'SBIN0001234',
        bankVerified: true,
        bankVerificationStatus: 'APPROVED',
      );
      LocalStorageService.setString('active_user_id', 'w-main-banked');
      LocalStorageService.setString('active_worker_id', 'w-main-banked');

      await tester.pumpWidget(const MaterialApp(home: WorkerMainLayout()));
      await tester.pumpAndSettle();

      expect(find.text('Add Payout Bank Account'), findsNothing);
      expect(find.text('Bank Verification Required'), findsNothing);
      expect(find.text('Bank Setup (Required)'), findsNothing);
      expect(find.text('Dashboard'), findsOneWidget);
    });

    testWidgets('WorkerDashboardScreen locks duty toggle and shows bank lock banner when verified worker lacks verified bank', (tester) async {
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      MockWorkerRepository().currentWorker = _buildWorker(
        id: 'w-dash-bank-lock',
        isVerified: true,
      );
      LocalStorageService.setString('active_user_id', 'w-dash-bank-lock');
      LocalStorageService.setString('active_worker_id', 'w-dash-bank-lock');

      await tester.pumpWidget(const MaterialApp(home: WorkerDashboardScreen()));
      await tester.pumpAndSettle();

      expect(find.text('BANK LOCKED'), findsOneWidget);
      expect(find.text('Bank Account Missing — Work Paused'), findsOneWidget);

      await tester.tap(find.text('BANK LOCKED'));
      await tester.pumpAndSettle();
      expect(find.text('Add Payout Bank Account'), findsOneWidget);
    });

    testWidgets('WorkerJobRequestsScreen shows bank lock banner and blocks pending job taps', (tester) async {
      await tester.binding.setSurfaceSize(const Size(850, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      MockWorkerRepository().currentWorker = _buildWorker(
        id: 'w-jobs-bank-lock',
        isVerified: true,
      );
      LocalStorageService.setString('active_user_id', 'w-jobs-bank-lock');
      LocalStorageService.setString('active_worker_id', 'w-jobs-bank-lock');

      await tester.pumpWidget(const MaterialApp(home: WorkerJobRequestsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Bank Account Missing — New Jobs Blocked'), findsOneWidget);
      expect(find.text('Add Bank Account Now'), findsOneWidget);

      await tester.tap(find.text('Add Bank Account Now'));
      await tester.pumpAndSettle();
      expect(find.text('Add Payout Bank Account'), findsOneWidget);
    });

    testWidgets('DocumentViewerModal falls back gracefully to digital certificate on Storage 404', (tester) async {
      DI.storageRepo = _Failing404StorageRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  DocumentViewerModal.show(
                    ctx,
                    doc: {
                      'document_type': 'ADDRESS',
                      'file_name': 'address_proof.jpeg',
                      'storage_path': 'worker-1/ADDRESS-123.jpeg',
                      'status': 'APPROVED',
                      'file_size': 78643,
                    },
                  );
                },
                child: const Text('Open Doc'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Doc'));
      await tester.pumpAndSettle();

      // Should show graceful digital KYC fallback rather than dead-end red error screen
      expect(find.text('Retry Cloud Preview'), findsOneWidget);
      expect(find.text('Document Preview Unavailable'), findsNothing);
    });
  });
}
