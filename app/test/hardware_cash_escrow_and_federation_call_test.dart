import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/federation_models.dart';
import 'package:app/core/models/payment_models.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_payments_screen.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/presentation/screens/worker_job_detail_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    MockAdminRepository().resetForTesting();
  });

  group('Dynamic Hardware Parts, Persistent Cash Toggle, Manual Weekly Escrow & Federation Phone Only', () {
    testWidgets('Hardware parts are dynamic (no default 140), cash checkbox toggles & persists, and liaison shows phone only without name', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.workerRepo.registerWorker(
        workerId: 'w-nashik-1',
        fullName: 'Vikram Pawar',
        phone: '9823001122',
        skill: 'Plumbing & Pipe Fitting',
        trade: 'Plumbing & Pipe Fitting',
        experienceYears: 4,
        serviceLocation: 'College Road, Nashik',
        federationId: FederationModel.defaultFederations[1].id,
        federationName: FederationModel.defaultFederations[1].name,
      );
      LocalStorageService.setString('active_user_id', 'w-nashik-1');
      LocalStorageService.setString('active_worker_id', 'w-nashik-1');

      final cashBookingId = await SharedBookingStore.instance.createBooking(
        workerId: 'w-nashik-1',
        serviceId: 'srv-pipe',
        serviceName: 'Pipe Leakage Repair',
        workerName: 'Vikram Pawar',
        scheduledDate: 'Today',
        scheduledTime: '03:00 PM',
        amount: 393.0,
        customerId: 'cust-1',
        customerName: 'Suryakant',
        customerLocation: 'College Road, Nashik',
        paymentMethod: 'CASH',
        status: BookingStatus.inProgress.toDbString(),
        otp: '1234',
      );
      // Zero hidden extra labor_allowance added -> totalAmount remains exact 393.0

      await tester.pumpWidget(
        MaterialApp(home: WorkerJobDetailScreen(jobId: cashBookingId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Default Brass Valve +140 must NOT exist
      expect(find.text('Extra Brass Valve & Washer Ring'), findsNothing);
      expect(find.textContaining('Kothrud'), findsNothing);
      expect(find.text('Rahul Patil'), findsNothing);

      // Nashik federation admin phone appears with NO person name ('Adil Atar' must not appear)
      expect(find.text('7822027271'), findsOneWidget);
      expect(find.textContaining('Adil'), findsNothing);
      expect(find.textContaining('coordinator'), findsNothing);

      // Add a dynamic hardware part
      await tester.ensureVisible(find.text('+ Add Hardware Parts Bill'));
      await tester.tap(find.text('+ Add Hardware Parts Bill'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Part / Material Name *'),
        'Concealed CPVC Union',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Qty *'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit Price (₹) *'),
        '150',
      );
      await tester.tap(find.text('Add Part'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Total becomes 393 + (2 * 150) = 693.00
      expect(find.textContaining('Concealed CPVC Union'), findsOneWidget);
      expect(find.text('₹693.00'), findsOneWidget);

      // Tap anywhere on Cash collection row to tick checkbox and verify persistence
      await tester.ensureVisible(find.text('I have collected ₹693.00 in cash from Suryakant'));
      await tester.tap(find.text('I have collected ₹693.00 in cash from Suryakant'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(LocalStorageService.getBool('cash_collected_booking_$cashBookingId'), isTrue);
      expect(find.textContaining('✓ Cash Received'), findsOneWidget);

      // Rebuild fresh widget to verify cash tick & hardware parts persist cleanly
      await tester.pumpWidget(
        MaterialApp(home: WorkerJobDetailScreen(jobId: cashBookingId)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('Concealed CPVC Union'), findsOneWidget);
      expect(find.text('₹693.00'), findsOneWidget);
      expect(find.textContaining('✓ Cash Received'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('Cash completion never releases escrow; Gateway completion stays HELD until Admin manually releases weekly batch w/ UTR', () async {
      // 1. Cash booking completion
      final cashId = await SharedBookingStore.instance.createBooking(
        workerId: 'W1',
        serviceId: 'srv-sw',
        serviceName: 'Switch Replacement',
        workerName: 'Ganesh Shinde',
        scheduledDate: 'Today',
        scheduledTime: '04:00 PM',
        amount: 343.0,
        customerId: 'c-1',
        customerName: 'Suryakant',
        paymentMethod: 'CASH',
        status: BookingStatus.inProgress.toDbString(),
      );

      await DI.workerRepo.updateBookingStatus(cashId, BookingStatus.completed);
      final cashPay = await DI.paymentRepo.getPaymentForBooking(cashId);
      expect(cashPay, isNull);
      expect(await DI.paymentRepo.releaseEscrow(cashId), isFalse);

      // 2. Online Gateway booking completion stays HELD (no auto-release!)
      final gwId = await SharedBookingStore.instance.createBooking(
        workerId: 'W1',
        serviceId: 'srv-mcb',
        serviceName: 'MCB Panel Servicing',
        workerName: 'Ganesh Shinde',
        scheduledDate: 'Today',
        scheduledTime: '05:00 PM',
        amount: 750.0,
        customerId: 'c-2',
        customerName: 'Neha Sharma',
        paymentMethod: 'RAZORPAY',
        status: BookingStatus.inProgress.toDbString(),
      );
      final order = await DI.paymentRepo.createPaymentOrder(gwId);
      await DI.paymentRepo.verifyPayment(
        bookingId: gwId,
        razorpayOrderId: order.orderId,
        razorpayPaymentId: 'pay_gw77',
        razorpaySignature: 'sig_gw77',
      );

      await SharedBookingStore.instance.updateBookingStatus(gwId, BookingStatus.completed);
      final afterComplete = await DI.paymentRepo.getPaymentForBooking(gwId);
      expect(afterComplete, isNotNull);
      expect(afterComplete!.escrowStatus, equals(EscrowStatus.held));
      expect(afterComplete.isEscrowReleased, isFalse);

      // 3. Federation Admin manually triggers weekly 1-click batch release showing UTRs
      await DI.adminRepo.updateWorkerBankVerificationStatus('W1', status: 'APPROVED', remarks: 'Verified');
      final batchReleased = await DI.adminRepo.releaseWeeklyEscrowBatch();
      expect(batchReleased, isNotEmpty);
      expect(batchReleased.every((p) => p.isGatewayEscrow && p.isPayoutReleased), isTrue);
      expect(batchReleased.every((p) => (p.utrNumber ?? '').startsWith('UTR')), isTrue);
    });

    testWidgets('AdminPaymentsScreen 1-click weekly release displays released UTRs cleanly on mobile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await DI.adminRepo.updateWorkerBankVerificationStatus('W1', status: 'APPROVED', remarks: 'Verified');

      await tester.pumpWidget(
        const MaterialApp(home: AdminPaymentsScreen(isSuperAdmin: false)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Release Weekly Escrow (1-Click UTR)'), findsOneWidget);
      await tester.tap(find.text('Release Weekly Escrow (1-Click UTR)'));
      await tester.pumpAndSettle();

      expect(find.text('Weekly Gateway Payouts Released'), findsOneWidget);
      expect(find.textContaining('UTR: UTR'), findsAtLeastNWidgets(1));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.textContaining('UTR Number: UTR'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    });
  });
}
