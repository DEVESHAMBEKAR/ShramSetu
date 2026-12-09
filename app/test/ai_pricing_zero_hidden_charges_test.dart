import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/services/ai_skill_pricing_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/features/booking/data/models/booking_models.dart';
import 'package:app/features/booking/presentation/screens/booking_details_screen.dart';
import 'package:app/features/customer/data/models/customer_models.dart';
import 'package:app/features/worker/presentation/screens/worker_job_detail_screen.dart';

void main() {
  setUp(() {
    DI.setup();
    bookingFlowState
      ..selectedCategory = null
      ..selectedWorker = null
      ..selectedServiceName = null
      ..selectedServiceRate = null
      ..selectedDate = null
      ..selectedTime = null;
  });

  group('AI Skill + FairMatch Best Pricing & Zero Hidden Charges', () {
    test('AiSkillPricingService recommends service-aware pricing based on skills & FairMatch proximity', () {
      const nearbyElectrician = Worker(
        id: 'w-elec-1',
        name: 'Ajay',
        categoryId: 'c1',
        rate: 349,
        rating: 4.8,
        reviewCount: 20,
        jobsCompleted: 30,
        distanceKm: 0.9,
        experience: '5 yrs exp',
        availability: 'Available Today',
        specializations: ['Switch & Socket', 'MCB Tripping', 'Wiring'],
        locationTag: 'Kothrud, Pune',
        imageUrl: '',
        isCoopMaster: true,
      );

      const seniorPainter = Worker(
        id: 'w-paint-1',
        name: 'Suresh',
        categoryId: 'c5',
        rate: 349,
        rating: 4.9,
        reviewCount: 40,
        jobsCompleted: 65,
        distanceKm: 2.8,
        experience: '10 yrs exp',
        availability: 'Available Today',
        specializations: ['Interior Painting', 'Primer', 'Texture Coat', 'Waterproofing'],
        locationTag: 'Karve Nagar, Pune',
        imageUrl: '',
        isCoopMaster: true,
        isUnionGold: true,
      );

      final elecRec = AiSkillPricingService.instance.recommend(
        categoryId: 'c1',
        worker: nearbyElectrician,
        fairMatchScore: 0.90,
        fairMatchRank: 1,
      );
      final paintRec = AiSkillPricingService.instance.recommend(
        categoryId: 'c5',
        worker: seniorPainter,
        fairMatchScore: 0.85,
        fairMatchRank: 1,
      );

      // Service-specific co-op bands instead of static flat ₹349
      expect(elecRec.bestPrice, inInclusiveRange(149, 299));
      expect(paintRec.bestPrice, inInclusiveRange(299, 599));
      expect(elecRec.bestPrice, lessThan(paintRec.bestPrice));
      expect(elecRec.extraCharges, equals(0));
      expect(elecRec.baseVisitComponent + elecRec.skillLaborComponent, equals(elecRec.bestPrice));
      expect(paintRec.baseVisitComponent + paintRec.skillLaborComponent, equals(paintRec.bestPrice));
    });

    test('Booking an explicit service price ₹352 costs exact ₹352 with zero hidden ₹35/₹50/₹9 extras', () async {
      final explicitRec = AiSkillPricingService.instance.recommend(
        categoryId: 'c2',
        serviceName: 'Pipe Repair',
        explicitServiceRate: 352.0,
      );
      expect(explicitRec.bestPrice, equals(352));
      expect(explicitRec.extraCharges, equals(0));
      expect(explicitRec.baseVisitComponent + explicitRec.skillLaborComponent, equals(352));

      final bookingId = await SharedBookingStore.instance.createBooking(
        workerId: 'w101',
        serviceId: 'c2',
        serviceName: 'Pipe Repair',
        workerName: 'Rahul Patil',
        scheduledDate: 'Today',
        scheduledTime: '11:00 AM',
        amount: explicitRec.bestPrice.toDouble(),
        customerId: 'cust-pricing-test',
        paymentMethod: 'CASH',
        status: BookingStatus.inProgress.toDbString(),
      );

      final jobs = SharedBookingStore.instance.getWorkerBookings();
      final job = jobs.firstWhere((j) => j.id == bookingId);

      // Must NOT balloon from 352 -> 393!
      expect(job.baseAmount, equals(352.0));
      expect(job.laborAllowance, equals(0.0));
      expect(job.totalAmount, equals(352.0));
    });

    testWidgets('BookingDetailsScreen checkout shows exact ₹352.00 total with ₹0.00 extra charges', (tester) async {
      bookingFlowState.selectedCategory = const ServiceCategory(
        id: 'c2',
        name: 'Plumbing',
        iconData: 'plumbing',
      );
      bookingFlowState.selectedServiceName = 'Custom Pipe Repair';
      bookingFlowState.selectedServiceRate = 352.0;
      bookingFlowState.selectedWorker = const Worker(
        id: 'w101',
        name: 'Rahul Patil',
        categoryId: 'c2',
        rate: 352,
        rating: 4.88,
        reviewCount: 42,
        jobsCompleted: 126,
        distanceKm: 1.1,
        experience: '5 yrs exp',
        availability: 'Available Today',
        specializations: ['Plumbing'],
        locationTag: 'Kothrud, Pune',
        imageUrl: '',
        workerCode: 'SS-IN-PUN-000001',
        workerSerial: 1,
      );

      await tester.pumpWidget(
        const MaterialApp(home: BookingDetailsScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('₹352.00'), findsWidgets);
      expect(find.text('₹361.00'), findsNothing);
      expect(find.text('₹393.00'), findsNothing);
    });

    testWidgets('WorkerJobDetailScreen displays ₹352.00 total without +35 hidden labor allowance', (tester) async {
      final bookingId = await SharedBookingStore.instance.createBooking(
        workerId: 'w101',
        serviceId: 'c2',
        serviceName: 'Pipe Repair',
        workerName: 'Rahul Patil',
        scheduledDate: 'Today',
        scheduledTime: '02:00 PM',
        amount: 352.0,
        customerId: 'cust-1',
        customerName: 'Suryakant',
        paymentMethod: 'CASH',
        status: BookingStatus.inProgress.toDbString(),
      );

      await tester.pumpWidget(
        MaterialApp(home: WorkerJobDetailScreen(jobId: bookingId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('₹352.00'), findsWidgets);
      expect(find.text('₹393.00'), findsNothing);
      expect(find.text('I have collected ₹352.00 in cash from Suryakant'), findsOneWidget);
    });
  });
}
