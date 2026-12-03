import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/notification_preferences.dart';
import 'package:app/core/services/lifecycle_notification_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/core/services/worker_active_order_overlay_service.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/worker/data/models/worker_models.dart';
import 'package:app/features/worker/data/repositories/mock_worker_repository.dart';
import 'package:app/features/worker/presentation/widgets/worker_active_order_overlay_widget.dart';
import 'package:app/shared/widgets/notification_preferences_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    DI.setup();
    MockAdminRepository().resetForTesting();
    LifecycleNotificationService.instance.clearForTesting();
    WorkerActiveOrderOverlayService.instance.setActiveJobForTesting(null);
    LocalStorageService.remove('welcome_mail_claimed_u-cust-1');
    LocalStorageService.remove('notif_prefs_u-cust-1');
    LocalStorageService.remove('notif_prefs_w-worker-1');
  });

  group('Multi-Channel Lifecycle Emails, Phone SMS & Stage Alerts', () {
    test('Account creation & worker registration trigger Email + Phone SMS + Push idempotently', () async {
      await LifecycleNotificationService.instance.notifyAccountCreated(
        userId: 'u-cust-1',
        fullName: 'Ananya Deshmukh',
        role: 'CUSTOMER',
        email: 'ananya@example.com',
        phone: '+91 9876543210',
      );

      // Duplicate call for same userId is ignored idempotently
      await LifecycleNotificationService.instance.notifyAccountCreated(
        userId: 'u-cust-1',
        fullName: 'Ananya Deshmukh',
        role: 'CUSTOMER',
        email: 'ananya@example.com',
        phone: '+91 9876543210',
      );

      final logsAfterCustomer = LifecycleNotificationService.instance.recentLocalLogs;
      expect(logsAfterCustomer.where((l) => l.eventType == 'account_created' && l.channel == 'EMAIL').length, equals(1));
      expect(logsAfterCustomer.where((l) => l.eventType == 'account_created' && l.channel == 'SMS').length, equals(1));
      expect(logsAfterCustomer.where((l) => l.eventType == 'account_created' && l.channel == 'PUSH').length, equals(1));

      await MockWorkerRepository().registerWorker(
        workerId: 'w-worker-1',
        fullName: 'Rohit Shinde',
        phone: '9822001122',
        email: 'rohit.worker@example.com',
        skill: 'Plumbing & Pipe Fitting',
        experienceYears: 4,
        serviceLocation: 'Kothrud, Pune',
      );

      final regLogs = LifecycleNotificationService.instance.recentLocalLogs
          .where((l) => l.eventType == 'worker_registration_submitted')
          .toList();
      expect(regLogs.any((l) => l.channel == 'EMAIL'), isTrue);
      expect(regLogs.any((l) => l.channel == 'SMS'), isTrue);
    });

    test('All worker approval stages emit Email + Phone SMS + Push alerts', () async {
      final adminRepo = MockAdminRepository();
      final workers = await adminRepo.getWorkers();
      final pendingWorker = workers.firstWhere((w) => !w.isVerified);

      await adminRepo.startReview(pendingWorker.id, remarks: 'Checking KYC docs');
      await adminRepo.requestChanges(pendingWorker.id, remarks: 'Upload clearer Aadhaar front');
      await adminRepo.approveWorker(pendingWorker.id, remarks: 'KYC verified');

      final logs = LifecycleNotificationService.instance.recentLocalLogs;
      expect(
        logs.any((l) => l.stageKey == LifecycleStageKey.approvalStages && l.subject.contains('Under Admin Review') && l.channel == 'SMS'),
        isTrue,
      );
      expect(
        logs.any((l) => l.stageKey == LifecycleStageKey.approvalStages && l.subject.contains('Action Needed') && l.channel == 'SMS'),
        isTrue,
      );
      expect(
        logs.any((l) => l.stageKey == LifecycleStageKey.approvalStages && l.subject.contains('Account Approved') && l.channel == 'PUSH'),
        isTrue,
      );
    });

    test('Order placed, Worker Dispatch (onTheWay), Arrived, InProgress, and Completed trigger alerts', () async {
      final bookingId = await SharedBookingStore.instance.createBooking(
        customerId: 'u-cust-1',
        customerName: 'Aarav Kulkarni',
        customerPhone: '9876500001',
        workerId: 'w-worker-1',
        workerName: 'Rohit Shinde',
        serviceId: 'c1',
        serviceName: 'Electrical Repair',
        scheduledDate: 'Today',
        scheduledTime: '02:00 PM',
        amount: 450,
      );

      await SharedBookingStore.instance.updateBookingStatus(bookingId, BookingStatus.accepted);
      await SharedBookingStore.instance.updateBookingStatus(bookingId, BookingStatus.onTheWay);
      await SharedBookingStore.instance.updateBookingStatus(bookingId, BookingStatus.arrived);
      await SharedBookingStore.instance.updateBookingStatus(bookingId, BookingStatus.inProgress);
      await SharedBookingStore.instance.updateBookingStatus(bookingId, BookingStatus.completed);

      final logs = LifecycleNotificationService.instance.recentLocalLogs;
      expect(logs.any((l) => l.eventType == 'order_placed'), isTrue);
      expect(logs.any((l) => l.eventType == 'worker_new_order'), isTrue);
      expect(logs.any((l) => l.eventType == 'worker_dispatched' && l.stageKey == LifecycleStageKey.workerDispatch), isTrue);
      expect(logs.any((l) => l.eventType == 'booking_stage_arrived'), isTrue);
      expect(logs.any((l) => l.eventType == 'booking_stage_in_progress'), isTrue);
      expect(logs.any((l) => l.eventType == 'booking_stage_completed'), isTrue);
    });

    test('Disabling Phone SMS or Dispatch Stage respects user notification preferences', () async {
      await LifecycleNotificationService.instance.updatePreferences(
        'u-cust-1',
        NotificationPreferences.defaults()
            .copyWith(phoneSmsEnabled: false)
            .withStageToggle(LifecycleStageKey.workerDispatch, false),
      );

      await LifecycleNotificationService.instance.notifyBookingStageChanged(
        bookingId: 'bk-pref-1',
        statusKey: 'onTheWay',
        serviceName: 'Plumbing',
        customerId: 'u-cust-1',
        customerEmail: 'cust@example.com',
        customerPhone: '9999988888',
        workerId: 'w-other',
      );

      final custLogs = LifecycleNotificationService.instance.recentLocalLogs
          .where((l) => l.recipientUserId == 'u-cust-1');
      expect(custLogs, isEmpty);

      // Re-enable Dispatch Stage (keep SMS off, keep Email & Push on)
      await LifecycleNotificationService.instance.updatePreferences(
        'u-cust-1',
        NotificationPreferences.defaults().copyWith(phoneSmsEnabled: false),
      );
      await LifecycleNotificationService.instance.notifyBookingStageChanged(
        bookingId: 'bk-pref-2',
        statusKey: 'onTheWay',
        serviceName: 'Plumbing',
        customerId: 'u-cust-1',
        customerEmail: 'cust@example.com',
        customerPhone: '9999988888',
        workerId: 'w-other',
      );

      final updatedCustLogs = LifecycleNotificationService.instance.recentLocalLogs
          .where((l) => l.recipientUserId == 'u-cust-1')
          .toList();
      expect(updatedCustLogs.any((l) => l.channel == 'EMAIL'), isTrue);
      expect(updatedCustLogs.any((l) => l.channel == 'PUSH'), isTrue);
      expect(updatedCustLogs.any((l) => l.channel == 'SMS'), isFalse);
    });
  });

  group('Worker Floating Active-Order Overlay & Preferences UI on Mobile (360x800)', () {
    testWidgets('WorkerActiveOrderOverlayWidget shows active dispatched job bar cleanly and expands without overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final List<String> errors = [];
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) {
          errors.add(details.exceptionAsString());
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      final job = JobRequest(
        id: 'job-overlay-1',
        customerId: 'u-cust-1',
        customerName: 'Sneha Joshi',
        customerLocation: 'Kothrud, Pune',
        customerPhone: '+91 9876543210',
        serviceName: 'AC Servicing & Gas Refill',
        date: 'Today',
        time: '04:30 PM',
        baseAmount: 600,
        laborAllowance: 50,
        status: BookingStatus.onTheWay,
        createdAt: 'Just now',
      );
      WorkerActiveOrderOverlayService.instance.setActiveJobForTesting(job);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(child: SizedBox.expand()),
                WorkerActiveOrderOverlayWidget(),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('DISPATCHED • ON THE WAY'), findsOneWidget);
      expect(find.textContaining('AC Servicing'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);

      // Tap bar to expand background overlay info
      await tester.tap(find.text('DISPATCHED • ON THE WAY'));
      await tester.pumpAndSettle();
      expect(find.text('₹650'), findsOneWidget);
      expect(errors, isEmpty);

      // Completing job dismisses overlay widget immediately
      WorkerActiveOrderOverlayService.instance.setActiveJobForTesting(null);
      await tester.pumpAndSettle();
      expect(find.text('DISPATCHED • ON THE WAY'), findsNothing);
    });

    testWidgets('NotificationPreferencesSheet toggles Email/SMS/Stages/Overlay without mobile overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final List<String> errors = [];
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('overflowed')) {
          errors.add(details.exceptionAsString());
        }
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showNotificationPreferencesSheet(
                    context,
                    userId: 'w-worker-1',
                    fullName: 'Rohit Shinde',
                    email: 'rohit@example.com',
                    phone: '9822001122',
                    isWorker: true,
                  ),
                  child: const Text('Open Alert Controls'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Alert Controls'));
      await tester.pumpAndSettle();

      expect(find.text('Email, Phone SMS & Alert Controls'), findsOneWidget);
      expect(find.text('Enable Message to Phone (SMS Alerts)'), findsOneWidget);
      expect(find.text('Active Order Floating Overlay Popup'), findsOneWidget);
      expect(find.text('Worker Dispatch (On The Way)'), findsOneWidget);
      expect(find.text('Send Test Email & Phone Alert'), findsNothing);
      expect(errors, isEmpty);
    });

    test('Login OTP verification does NOT emit email, SMS, or push notifications', () async {
      await DI.authRepo.sendOtp('9822001199');
      await DI.authRepo.verifyOtp('9822001199', '123456');
      await DI.userRepo.markPhoneVerified(userId: 'u-otp-test', phone: '9822001199');
      await DI.userRepo.markEmailVerified(userId: 'u-otp-test', email: 'otp@example.com');

      await LifecycleNotificationService.instance.dispatchLifecycleEvent(
        recipientUserId: 'u-otp-test',
        eventType: 'login_otp_verified',
        stageKey: LifecycleStageKey.approvalStages,
        stageLabel: 'Phone Verified',
        title: 'Mobile Number Verified',
        body: 'Should never be sent.',
        recipientEmail: 'otp@example.com',
        recipientPhone: '9822001199',
      );

      expect(LifecycleNotificationService.instance.recentLocalLogs, isEmpty);
    });
  });
}
