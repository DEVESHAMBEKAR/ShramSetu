import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/customer/data/models/customer_models.dart';
import 'package:app/features/customer/presentation/screens/worker_profile_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/shared/widgets/document_viewer/document_viewer_modal.dart';

void main() {
  setUp(() {
    DI.setup();
  });

  group('Generated Worker ID Only (No Internal UUID / No Random Hash)', () {
    test('Worker model returns generated SS-* code and null when unassigned', () {
      const assigned = Worker(
        id: '1e7a5156-0b49-4531-a71f-e4171273d738',
        name: 'Atharva',
        categoryId: 'c1',
        rate: 349,
        rating: 0.0,
        reviewCount: 0,
        jobsCompleted: 0,
        distanceKm: 1.2,
        experience: '1 yrs exp',
        availability: 'Available Today',
        specializations: ['Electrical'],
        locationTag: 'Sinhagad Road, Pune',
        imageUrl: '',
        workerCode: 'SS-IN-PUN-000003',
        workerSerial: 3,
      );
      expect(assigned.generatedWorkerId, equals('SS-IN-PUN-000003'));

      const unassigned = Worker(
        id: '1e7a5156-0b49-4531-a71f-e4171273d738',
        name: 'Unassigned Worker',
        categoryId: 'c1',
        rate: 349,
        rating: 0.0,
        reviewCount: 0,
        jobsCompleted: 0,
        distanceKm: 1.2,
        experience: '1 yrs exp',
        availability: 'Available Today',
        specializations: ['Electrical'],
        locationTag: 'Sinhagad Road, Pune',
        imageUrl: '',
      );
      expect(unassigned.generatedWorkerId, isNull);
    });

    test('WorkerProfile.formattedWorkerId does not synthesize random hash IDs', () {
      final unassigned = WorkerProfile(
        id: '1e7a5156-0b49-4531-a71f-e4171273d738',
        name: 'Atharva',
        profileImage: '',
        phone: '8625032942',
        skills: ['Electrical'],
        experience: '1 Years',
        rating: 0.0,
        completedJobs: 0,
        earnings: 0.0,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        isAvailable: true,
        serviceLocation: 'Sinhagad Road, Pune',
        guildName: 'Pune District Labour Cooperative Federation',
        guildId: 'Pending Assignment',
      );
      expect(unassigned.formattedWorkerId, equals('Pending Assignment'));
    });

    testWidgets('WorkerProfileScreen displays generated Worker ID instead of Member #uuid', (tester) async {
      const worker = Worker(
        id: '1e7a5156-0b49-4531-a71f-e4171273d738',
        name: 'Atharva',
        categoryId: 'c1',
        rate: 349,
        rating: 0.0,
        reviewCount: 0,
        jobsCompleted: 0,
        distanceKm: 1.0,
        experience: '1 yrs exp',
        availability: 'Available Today',
        specializations: ['Electrical & Home Wiring'],
        locationTag: 'Sinhagad Road, Pune',
        imageUrl: '',
        workerCode: 'SS-IN-PUN-000003',
        workerSerial: 3,
      );
      const category = ServiceCategory(
        id: 'c1',
        name: 'Electrical',
        iconData: 'electrical_services',
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerProfileScreen(worker: worker, category: category),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1e7a5156-0b49-4531-a71f-e4171273d738'), findsNothing);
      expect(find.textContaining('Member #'), findsNothing);
      expect(find.text('Worker ID: SS-IN-PUN-000003 • Sinhagad Road, Pune'), findsOneWidget);
    });

    testWidgets('AdminWorkerVerificationDetailScreen displays generated Worker ID instead of UUID prefix', (tester) async {
      final profile = WorkerProfile(
        id: '19b8e615-d600-4945-8ecf-173a6e6d079e',
        name: 'Devesh',
        profileImage: '',
        phone: '8668266766',
        skills: const ['Plumbing & Pipe Fitting'],
        experience: '3 Years',
        rating: 0.0,
        completedJobs: 0,
        earnings: 0.0,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        isAvailable: true,
        serviceLocation: 'Katraj & Dhankawadi, Pune',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        guildId: 'SS-IN-PUN-000002',
        workerCode: 'SS-IN-PUN-000002',
        workerSerial: 2,
        district: 'Pune',
        city: 'Pune',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(worker: profile),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Worker ID: 19b8e615-d60'), findsNothing);
      expect(find.textContaining('Worker ID: SS-IN-PUN-000002'), findsWidgets);
    });

    testWidgets('DocumentViewerModal omits raw UUID worker_id and shows generated worker_code', (tester) async {
      final doc = {
        'id': '11111111-2222-3333-4444-555555555555',
        'worker_id': '1e7a5156-0b49-4531-a71f-e4171273d738',
        'worker_code': 'SS-IN-PUN-000003',
        'file_name': 'aadhaar.pdf',
        'document_type': 'IDENTITY',
        'storage_path': '',
        'file_size': 0,
        'mime_type': 'application/pdf',
        'status': 'APPROVED',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => DocumentViewerModal.show(ctx, doc: doc),
                child: const Text('Open Doc'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Doc'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.textContaining('1e7a5156-0b49-4531-a71f-e4171273d738'), findsNothing);
      expect(find.textContaining('11111111-2222-3333-4444-555555555555'), findsNothing);
      expect(find.text('SS-IN-PUN-000003'), findsOneWidget);
    });
  });
}
