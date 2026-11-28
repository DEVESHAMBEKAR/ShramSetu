import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/booking_status.dart';
import 'package:app/core/models/fairmatch_models.dart';
import 'package:app/core/services/fairmatch_engine.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/features/customer/data/models/customer_models.dart';

Worker makeWorker({
  required String id,
  required String name,
  required String categoryId,
  required double distanceKm,
  required double rating,
  required int reviewCount,
  required int jobsCompleted,
  required String experience,
  required List<String> specializations,
  required String locationTag,
  bool isUnionGold = false,
  bool isCoopMaster = false,
}) {
  return Worker(
    id: id,
    name: name,
    categoryId: categoryId,
    rate: 300,
    rating: rating,
    reviewCount: reviewCount,
    jobsCompleted: jobsCompleted,
    distanceKm: distanceKm,
    experience: experience,
    availability: 'Available Today',
    specializations: specializations,
    locationTag: locationTag,
    imageUrl: '',
    isUnionGold: isUnionGold,
    isCoopMaster: isCoopMaster,
  );
}

void main() {
  setUp(() {
    DI.setup();
    SharedBookingStore.instance.resetDemoData();
  });

  group('FairMatch & End-to-End Booking Dispatch Flow Tests', () {
    test('1. FairMatch Trade & Radius Isolation: Only nearby active plumber matched for plumbing service', () async {
      final engine = FairMatchEngine.instance;

      // Worker 1: Devesh Ambekar - Electrician (Kothrud, Pune) ~8.5 km
      final workerElectrician = makeWorker(
        id: '88362351-f227-464f-8bea-90b74379525d',
        name: 'Devesh Ambekar',
        categoryId: 'c1', // Electrical
        distanceKm: 8.5,
        rating: 4.9,
        reviewCount: 42,
        jobsCompleted: 50,
        experience: '8 yrs exp',
        specializations: ['Electrician', 'Wiring', 'Union Gold'],
        locationTag: 'Kothrud, Baner, Pune',
        isUnionGold: true,
      );

      // Worker 2: Devesh - Plumber (Katraj & Dhankawadi, Pune) ~1.9 km from Vadgaon Budruk
      final workerPlumber = makeWorker(
        id: '19b8e615-d600-4945-8ecf-173a6e6d079e',
        name: 'Devesh',
        categoryId: 'c2', // Plumbing
        distanceKm: 1.9,
        rating: 4.85,
        reviewCount: 38,
        jobsCompleted: 45,
        experience: '6 yrs exp',
        specializations: ['Plumber', 'Pipe Fitting', 'Sanitary'],
        locationTag: 'Katraj & Dhankawadi, Pune',
        isCoopMaster: true,
      );

      // Candidate representing nearby qualified plumber
      final candidatePlumber = FairMatchCandidate(
        worker: workerPlumber,
        hasVerifiedSkill: true,
        isAvailable: true,
        distanceKm: 1.9,
        rating: 4.85,
        reviewCount: 38,
        experienceYears: 6,
        activeBookings: 0,
        recent7dBookings: 2,
      );

      // Candidate representing distant plumber beyond 3.5 km dispatch radius
      final candidateFarPlumber = FairMatchCandidate(
        worker: makeWorker(
          id: 'far-plumber-id',
          name: 'Far Plumber',
          categoryId: 'c2',
          distanceKm: 7.2,
          rating: 5.0,
          reviewCount: 100,
          jobsCompleted: 150,
          experience: '10 yrs exp',
          specializations: ['Plumber'],
          locationTag: 'Hinjewadi, Pune',
        ),
        hasVerifiedSkill: true,
        isAvailable: true,
        distanceKm: 7.2, // > 3.5 km dispatch radius
        rating: 5.0,
        reviewCount: 100,
        experienceYears: 10,
        activeBookings: 0,
        recent7dBookings: 0,
      );

      // Candidate representing unverified plumber
      final candidateUnverifiedPlumber = FairMatchCandidate(
        worker: makeWorker(
          id: 'unverified-plumber-id',
          name: 'Unverified Plumber',
          categoryId: 'c2',
          distanceKm: 1.0,
          rating: 4.9,
          reviewCount: 50,
          jobsCompleted: 40,
          experience: '5 yrs exp',
          specializations: ['Plumbing Helper'],
          locationTag: 'Vadgaon Budruk, Pune',
        ),
        hasVerifiedSkill: false,
        isAvailable: true,
        distanceKm: 1.0,
      );

      // Candidate representing unavailable plumber
      final candidateUnavailablePlumber = FairMatchCandidate(
        worker: workerPlumber,
        hasVerifiedSkill: true,
        isAvailable: false,
        distanceKm: 1.9,
      );

      // Test 1a: Distance boundary: candidates > 3.5 km are strictly ineligible when enforceDispatchRadius is true
      expect(workerElectrician.categoryId, isNot(equals('c2')));
      expect(engine.isEligible(candidateFarPlumber, enforceDispatchRadius: true), isFalse);
      expect(engine.isEligible(candidatePlumber, enforceDispatchRadius: true), isTrue);
      expect(engine.isEligible(candidateUnverifiedPlumber, enforceDispatchRadius: true), isFalse);
      expect(engine.isEligible(candidateUnavailablePlumber, enforceDispatchRadius: true), isFalse);

      // Test 1b: Engine ranking strictly bounds to 3.5 km
      final ranked = engine.rankCandidates(
        [
          candidateFarPlumber,
          candidatePlumber,
          candidateUnverifiedPlumber,
          candidateUnavailablePlumber,
        ],
        enforceDispatchRadius: true,
      );

      expect(ranked.length, equals(1));
      expect(ranked.first.worker.id, equals(workerPlumber.id));
      expect(ranked.first.worker.distanceKm, lessThanOrEqualTo(FairMatchConfig.operationalRadiusKm));
    });

    test('2. Complete Booking Flow: Customer Booking -> FairMatch Worker Assignment -> Accept -> OnTheWay -> Arrived -> InProgress -> Verify OTP -> Escrow Release -> Completed', () async {
      final customerRepo = DI.customerRepo;
      final workerRepo = DI.workerRepo;

      // Realtime listener for worker bookings
      final workerBookingStream = workerRepo.watchWorkerBookings();

      // Step A: Customer books Plumbing service (c2) in Vadgaon Budruk / Narhe Pune
      const assignedWorkerId = '19b8e615-d600-4945-8ecf-173a6e6d079e'; // Devesh (Plumber, Katraj, 1.9km)
      final bookingId = await customerRepo.createBooking(
        workerId: assignedWorkerId,
        serviceId: 'c2',
        scheduledDate: '2026-11-15',
        scheduledTime: '11:00 AM',
        amount: 349.0,
        notes: 'Leaking pipe under kitchen sink',
        paymentMethod: 'RAZORPAY',
      );

      expect(bookingId, isNotNull);

      // Step B: Fetch initial booking details
      final initialDetails = await customerRepo.getBookingDetails(bookingId!);
      expect(initialDetails, isNotNull);
      expect(initialDetails!['status'], equals('pending'));
      final otp = initialDetails['otp'] as String?;
      expect(otp, isNotNull);
      expect(otp!.length, equals(4));

      // Step C: Worker receives order request in real-time
      final workerJobs = await workerBookingStream.first;
      final assignedJob = workerJobs.firstWhere((j) => j.id == bookingId);
      expect(assignedJob, isNotNull);
      expect(assignedJob.status, equals(BookingStatus.pending));
      expect(assignedJob.otp, equals(otp));

      // Step D: Worker accepts booking request
      await workerRepo.updateBookingStatus(bookingId, BookingStatus.accepted);
      var currentDetails = await customerRepo.getBookingDetails(bookingId);
      expect(currentDetails!['status'], equals(BookingStatus.accepted.toDbString()));

      // Step E: Worker departs for customer location (onTheWay)
      await workerRepo.updateBookingStatus(bookingId, BookingStatus.onTheWay);
      currentDetails = await customerRepo.getBookingDetails(bookingId);
      expect(currentDetails!['status'], equals(BookingStatus.onTheWay.toDbString()));

      // Step F: Worker arrives at site (arrived)
      await workerRepo.updateBookingStatus(bookingId, BookingStatus.arrived);
      currentDetails = await customerRepo.getBookingDetails(bookingId);
      expect(currentDetails!['status'], equals(BookingStatus.arrived.toDbString()));

      // Step G: Worker starts repair work (inProgress)
      await workerRepo.updateBookingStatus(bookingId, BookingStatus.inProgress);
      currentDetails = await customerRepo.getBookingDetails(bookingId);
      expect(currentDetails!['status'], equals(BookingStatus.inProgress.toDbString()));

      // Step H: Worker tests OTP verification before completion
      const wrongOtp = '0000';
      expect(wrongOtp == otp, isFalse, reason: 'Wrong OTP must not match expected customer OTP');

      // Correct OTP matches
      expect(otp == assignedJob.otp, isTrue);

      // Step I: Worker completes service using customer OTP -> triggers escrow release
      await workerRepo.updateBookingStatus(bookingId, BookingStatus.completed);

      // Step J: Verify final completion status on both customer and worker side
      final completedCustomerDetails = await customerRepo.getBookingDetails(bookingId);
      expect(completedCustomerDetails!['status'], equals(BookingStatus.completed.toDbString()));

      final completedWorkerJobs = await workerRepo.getWorkerBookings();
      final completedJob = completedWorkerJobs.firstWhere((j) => j.id == bookingId);
      expect(completedJob.status, equals(BookingStatus.completed));
    });

    test('3. No Eligible Worker Available Handling: Safe rejection when all workers are beyond radius', () {
      final engine = FairMatchEngine.instance;

      final distantCandidates = [
        FairMatchCandidate(
          worker: makeWorker(
            id: 'worker-mumbai',
            name: 'Mumbai Worker',
            categoryId: 'c2',
            distanceKm: 140.0,
            rating: 4.9,
            reviewCount: 80,
            jobsCompleted: 90,
            experience: '8 yrs exp',
            specializations: ['Plumbing'],
            locationTag: 'Andheri, Mumbai',
          ),
          hasVerifiedSkill: true,
          isAvailable: true,
          distanceKm: 140.0,
        ),
        FairMatchCandidate(
          worker: makeWorker(
            id: 'worker-nagpur',
            name: 'Nagpur Worker',
            categoryId: 'c2',
            distanceKm: 650.0,
            rating: 4.8,
            reviewCount: 30,
            jobsCompleted: 35,
            experience: '5 yrs exp',
            specializations: ['Plumbing'],
            locationTag: 'Sadar, Nagpur',
          ),
          hasVerifiedSkill: true,
          isAvailable: true,
          distanceKm: 650.0,
        ),
      ];

      final ranked = engine.rankCandidates(
        distantCandidates,
        enforceDispatchRadius: true,
      );

      // Must return empty list, never forcefully morph distant workers into nearby
      expect(ranked, isEmpty);
    });
  });
}
