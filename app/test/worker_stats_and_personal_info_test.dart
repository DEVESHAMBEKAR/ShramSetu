import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/federation_models.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_worker_verification_detail_screen.dart';
import 'package:app/features/customer/data/repositories/mock_customer_repository.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/data/repositories/supabase_worker_repository.dart';
import 'package:app/features/worker/presentation/screens/worker_dashboard_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_profile_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.remove('active_user_id');
    LocalStorageService.remove('active_worker_id');
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  WorkerProfile buildRichWorker({
    String id = 'w-real-1',
    double rating = 4.2,
    int reviewCount = 6,
    int completedJobs = 7,
  }) {
    return WorkerProfile(
      id: id,
      name: 'Devesh Ambekar',
      profileImage: '',
      phone: '8668266766',
      email: 'devesh.artisan@shramsetu.in',
      skills: const ['Plumbing & Pipe Fitting'],
      experience: '6 Years',
      rating: rating,
      reviewCount: reviewCount,
      completedJobs: completedJobs,
      earnings: 4250.0,
      isVerified: true,
      verificationStatus: VerificationStatus.approved,
      isAvailable: true,
      serviceLocation: 'Katraj & Dhankawadi, Pune',
      serviceAreas: const ['Katraj & Dhankawadi, Pune', 'Vadgaon Budruk'],
      guildName: 'Pune District Labour Cooperative Federation',
      guildId: 'SS-IN-PUN-000002',
      dob: '1997-04-12',
      gender: 'Male',
      address: 'Flat 204, Shivneri Residency, Near Bharti Vidyapeeth',
      city: 'Pune',
      district: 'Pune',
      state: 'Maharashtra',
      pinCode: '411046',
      trade: 'Plumbing & Pipe Fitting',
      primarySkill: 'Plumbing & Pipe Fitting',
      skillLevel: 'Master Artisan',
      bio: 'Licensed residential & commercial plumbing specialist.',
      federationRefId: '11111111-0000-0000-0000-000000000001',
    );
  }

  group('Real Worker Job Counts, Ratings & Full Onboarding Personal Info', () {
    test('buildRegistrationWorkerPayload persists residential_address, pincode, district, city and skill_level', () {
      final fed = FederationModel.defaultFederations.first;
      final payload = SupabaseWorkerRepository.buildRegistrationWorkerPayload(
        workerId: '11111111-2222-3333-4444-555555555555',
        structuredBio: 'Certified Pipe Fitter',
        experienceYears: 5,
        serviceLocation: 'Kothrud',
        serviceAreas: const ['Kothrud', 'Karve Nagar'],
        targetFederation: fed,
        effectiveTrade: 'Plumbing & Pipe Fitting',
        effectiveSkill: 'Plumbing & Pipe Fitting',
        membershipId: 'FED-PUN-2601',
        dob: '1995-08-15',
        gender: 'Male',
        address: '42 Paud Road, Kothrud',
        city: 'Pune',
        district: 'Pune',
        pinCode: '411038',
        skillLevel: 'Expert',
      );

      expect(payload['residential_address'], equals('42 Paud Road, Kothrud'));
      expect(payload['pincode'], equals('411038'));
      expect(payload['city'], equals('Pune'));
      expect(payload['district'], equals('Pune'));
      expect(payload['state'], equals('Maharashtra'));
      expect(payload['skill_level'], equals('Expert'));
      expect(payload['dob'], equals('1995-08-15'));
      expect(payload['gender'], equals('Male'));
    });

    test('MockAdminRepository.approveWorker does not inject fake 4.85 rating or 15 reviews for unreviewed worker', () async {
      const wid = 'worker-unreviewed-1';
      await MockWorkerRepository().registerWorker(
        workerId: wid,
        fullName: 'Atharva Kulkarni',
        phone: '8625032942',
        email: 'atharva@example.com',
        skill: 'Plumbing & Pipe Fitting',
        trade: 'Plumbing & Pipe Fitting',
        experienceYears: 3,
        serviceLocation: 'Sinhagad Road, Pune',
        address: 'Plot 12, Anand Nagar',
        city: 'Pune',
        district: 'Pune',
        pinCode: '411051',
        bio: 'Sanitary & pipeline specialist',
      );

      final adminRepo = MockAdminRepository();
      await adminRepo.approveWorker(wid, remarks: 'Documents verified');

      final workers = await MockCustomerRepository().getAllWorkers();
      final approved = workers.firstWhere((w) => w.id == wid);
      expect(approved.rating, equals(0.0));
      expect(approved.reviewCount, equals(0));
      expect(approved.jobsCompleted, equals(0));
    });

    testWidgets('AdminWorkerVerificationDetailScreen renders full onboarding personal & address info without leaking DOB/Gender', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final worker = buildRichWorker();
      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(worker: worker),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Personal & Address Information'), findsOneWidget);
      expect(find.text('Devesh Ambekar'), findsWidgets);
      expect(find.text('8668266766'), findsWidgets);
      expect(find.text('devesh.artisan@shramsetu.in'), findsOneWidget);
      expect(find.text('Flat 204, Shivneri Residency, Near Bharti Vidyapeeth'), findsOneWidget);
      expect(find.text('Katraj & Dhankawadi, Pune, Vadgaon Budruk'), findsOneWidget);
      expect(find.text('Maharashtra'), findsOneWidget);
      expect(find.text('411046'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('4.2 ★ (6 reviews)'), findsOneWidget);
      expect(find.text('Licensed residential & commercial plumbing specialist.'), findsOneWidget);

      // Admin privacy guard preserved
      expect(find.text('Date of Birth'), findsNothing);
      expect(find.text('Gender'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AdminWorkerVerificationDetailScreen renders unreviewed worker cleanly without fake 5.0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final unreviewed = buildRichWorker(id: 'w-admin-new', rating: 0.0, reviewCount: 0, completedJobs: 0)
          .copyWith(name: 'Fresh Artisan', phone: '9000000001');

      final fetched = await MockAdminRepository().getWorkers();
      expect(fetched, isNotEmpty);
      expect(fetched.first.dob, isNull);
      expect(fetched.first.gender, isNull);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminWorkerVerificationDetailScreen(worker: unreviewed),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New (No reviews yet)'), findsOneWidget);
      expect(find.text('Instant UPI • ★ 5.0'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkerDashboardScreen never displays hardcoded Instant UPI 5.0 and shows real Jobs & Rating', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final worker = buildRichWorker(rating: 0.0, reviewCount: 0, completedJobs: 4);
      final repo = MockWorkerRepository();
      repo.currentWorker = worker;
      LocalStorageService.setString('active_user_id', worker.id);

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerDashboardScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('Instant UPI • ★ 5.0'), findsNothing);
      expect(find.text('New'), findsWidgets);
      expect(find.text('No reviews yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('WorkerProfileSettingsScreen displays real rating and full Personal & Address Details sheet', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final worker = buildRichWorker(rating: 4.4, reviewCount: 5, completedJobs: 8);
      final repo = MockWorkerRepository();
      repo.currentWorker = worker;
      LocalStorageService.setString('active_user_id', worker.id);

      await tester.pumpWidget(
        const MaterialApp(
          home: WorkerProfileSettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4.4 ★'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('Personal & Address Details'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Personal & Address Details'), 200);
      await tester.tap(find.text('Personal & Address Details'));
      await tester.pumpAndSettle();

      expect(find.text('Flat 204, Shivneri Residency, Near Bharti Vidyapeeth'), findsOneWidget);
      expect(find.text('411046'), findsOneWidget);
      expect(find.text('1997-04-12'), findsOneWidget);
      expect(find.text('Male'), findsOneWidget);
      expect(find.text('Licensed residential & commercial plumbing specialist.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
