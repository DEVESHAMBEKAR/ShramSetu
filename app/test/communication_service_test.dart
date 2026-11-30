import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/booking_status.dart';
import 'package:app/core/models/communication_models.dart';
import 'package:app/core/repositories/mock_communication_repository.dart';
import 'package:app/core/services/communication_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/features/customer/presentation/screens/customer_live_tracking_screen.dart';
import 'package:app/features/worker/presentation/screens/worker_job_detail_screen.dart';
import 'package:app/shared/widgets/booking_communication_sheet.dart';

void main() {
  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    SharedBookingStore.instance.resetDemoData();
  });

  group('Communication Models & Repository Unit Tests', () {
    test('BookingChatMessage serializes and parses roles and types cleanly', () {
      final ts = DateTime.utc(2026, 11, 29, 10, 30, 0);
      final msg = BookingChatMessage(
        id: 'm1',
        bookingId: 'b-101',
        senderId: 'w-99',
        senderName: 'Devesh Rider',
        senderRole: CommunicationRole.worker,
        recipientId: 'c-12',
        recipientRole: CommunicationRole.customer,
        message: 'Reached main gate',
        messageType: CommunicationMessageType.quickPreset,
        isRead: true,
        createdAt: ts,
      );

      final json = msg.toJson();
      final decoded = BookingChatMessage.fromJson(json);

      expect(decoded.id, 'm1');
      expect(decoded.bookingId, 'b-101');
      expect(decoded.senderRole, CommunicationRole.worker);
      expect(decoded.recipientRole, CommunicationRole.customer);
      expect(decoded.messageType, CommunicationMessageType.quickPreset);
      expect(decoded.isRead, isTrue);
      expect(decoded.createdAt, ts);

      expect(CommunicationRole.fromDb('RIDER'), CommunicationRole.worker);
      expect(CommunicationRole.fromDb('USER'), CommunicationRole.customer);
      expect(CommunicationRole.fromDb('FEDERATION_ADMIN'), CommunicationRole.admin);
    });

    test('QuickMessagePreset provides role-specific suggestions for customer, worker, and admin', () {
      final customerPresets = QuickMessagePreset.forRole(CommunicationRole.customer);
      final workerPresets = QuickMessagePreset.forRole(CommunicationRole.worker);
      final adminPresets = QuickMessagePreset.forRole(CommunicationRole.admin);

      expect(customerPresets.isNotEmpty, isTrue);
      expect(workerPresets.any((p) => p.label == 'On my way'), isTrue);
      expect(adminPresets.any((p) => p.label.contains('dispatch')), isTrue);
    });

    test('MockCommunicationRepository streams real-time messages, call logs, and read receipts across roles', () async {
      final repo = MockCommunicationRepository();
      const bookingId = 'booking-chat-001';
      final emissions = <List<BookingChatMessage>>[];
      final sub = repo.watchMessages(bookingId).listen(emissions.add);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(emissions.last, isEmpty);

      await repo.sendMessage(
        bookingId: bookingId,
        senderId: 'cust-1',
        senderName: 'Ananya',
        senderRole: CommunicationRole.customer,
        recipientId: 'work-1',
        recipientRole: CommunicationRole.worker,
        message: 'Are you nearby?',
      );
      await repo.sendMessage(
        bookingId: bookingId,
        senderId: 'work-1',
        senderName: 'Devesh',
        senderRole: CommunicationRole.worker,
        recipientId: 'cust-1',
        recipientRole: CommunicationRole.customer,
        message: 'Yes, 3 mins away on Sinhagad Road.',
      );
      await repo.logCallInitiated(
        bookingId: bookingId,
        callerId: 'admin-1',
        callerName: 'Pune Federation Desk',
        callerRole: CommunicationRole.admin,
        calleeName: 'Devesh',
        phoneNumber: '+91 98765 43210',
        calleeId: 'work-1',
        calleeRole: CommunicationRole.worker,
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final latest = emissions.last;
      expect(latest.length, 3);
      expect(latest[0].senderRole, CommunicationRole.customer);
      expect(latest[1].senderRole, CommunicationRole.worker);
      expect(latest[2].messageType, CommunicationMessageType.callLog);

      // Worker marks thread read -> Customer & Admin items become read; Worker item unchanged
      await repo.markThreadAsRead(
        bookingId: bookingId,
        viewerRole: CommunicationRole.worker,
      );
      final afterRead = await repo.getMessages(bookingId);
      expect(afterRead[0].isRead, isTrue);
      expect(afterRead[1].isRead, isFalse);
      expect(afterRead[2].isRead, isTrue);

      await sub.cancel();
    });

    test('CommunicationService routes sends and reads through DI.communicationRepo', () async {
      const bookingId = 'svc-thread-1';
      await CommunicationService.instance.sendTextMessage(
        bookingId: bookingId,
        senderName: 'Ramesh',
        senderRole: CommunicationRole.worker,
        recipientRole: CommunicationRole.customer,
        message: 'On the way now',
      );
      final items = await CommunicationService.instance.loadBookingThread(bookingId);
      expect(items.length, 1);
      expect(items.first.message, 'On the way now');
      expect(items.first.senderId.isNotEmpty, isTrue);
    });
  });

  group('BookingCommunicationSheet & Portal Integration Widget Tests', () {
    testWidgets('BookingCommunicationSheet renders empty state, sends quick preset & typed message, and receives reply', (tester) async {
      const bookingId = 'ui-chat-101';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    BookingCommunicationSheet.show(
                      context,
                      bookingId: bookingId,
                      currentUserRole: CommunicationRole.customer,
                      currentUserName: 'Sneha',
                      currentUserId: 'cust-ui-1',
                      counterpartName: 'Devesh',
                      counterpartRole: CommunicationRole.worker,
                      counterpartId: 'work-ui-1',
                      counterpartPhone: '+91 86682 66766',
                      serviceName: 'Tap & Valve Repair',
                    );
                  },
                  child: const Text('Open Chat'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Chat'));
      await tester.pumpAndSettle();

      expect(find.text('Direct Cooperative Messaging'), findsOneWidget);
      expect(find.text('Rider / Artisan'), findsOneWidget);

      // Send via quick preset chip
      await tester.tap(find.text('Share live ETA'));
      await tester.pumpAndSettle();

      expect(find.textContaining('estimated arrival time'), findsOneWidget);

      // Simulate worker/rider live reply on the shared stream
      await DI.communicationRepo.sendMessage(
        bookingId: bookingId,
        senderId: 'work-ui-1',
        senderName: 'Devesh',
        senderRole: CommunicationRole.worker,
        recipientId: 'cust-ui-1',
        recipientRole: CommunicationRole.customer,
        message: 'Arriving in 4 minutes!',
      );
      await tester.pumpAndSettle();

      expect(find.text('Arriving in 4 minutes!'), findsOneWidget);

      // Type and send manual text message
      await tester.enterText(find.byType(TextField), 'Thank you, gate is open');
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.text('Thank you, gate is open'), findsOneWidget);

      // Test call dialog trigger from header icon + Copy & Dial log
      await tester.tap(find.byIcon(Icons.call));
      await tester.pumpAndSettle();
      expect(find.text('Call Devesh'), findsOneWidget);

      await tester.tap(find.text('Copy & Dial'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.textContaining('Devesh (+91 86682 66766)'), findsOneWidget);
    });

    testWidgets('CustomerLiveTrackingScreen opens BookingCommunicationSheet on Message tap', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const bookingId = 'booking_comm_cust_test';
      SharedBookingStore.instance.addExternalBooking({
        'id': bookingId,
        'worker_id': 'w-mock-1',
        'worker_name': 'Rohan Rider',
        'worker_phone': '+91 98111 22334',
        'worker_avatar': '',
        'customer_id': 'cust-ui-2',
        'customer_name': 'Ananya',
        'service_name': 'Pipe Leak Fix',
        'status': 'accepted',
        'base_amount': 450,
        'labor_allowance': 35,
        'workers': {
          'id': 'w-mock-1',
          'location_tag': 'Kothrud, Pune',
          'users': {
            'full_name': 'Rohan Rider',
            'phone': '+91 98111 22334',
            'avatar_url': '',
          },
        },
        'services': {'name': 'Pipe Leak Fix'},
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: CustomerLiveTrackingScreen(bookingId: bookingId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));

      final msgFinder = find.text('Message');
      expect(msgFinder, findsOneWidget);
      await tester.ensureVisible(msgFinder);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(msgFinder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Direct Cooperative Messaging'), findsOneWidget);
      expect(find.text('Share live ETA'), findsOneWidget);
    });

    testWidgets('WorkerJobDetailScreen opens BookingCommunicationSheet for customer contact', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final jobs = await tester.runAsync(() => DI.workerRepo.getWorkerBookings());
      final jobId = (jobs != null && jobs.isNotEmpty) ? jobs.first.id : 'mock_job_1';
      await tester.runAsync(() => DI.workerRepo.updateBookingStatus(jobId, BookingStatus.onTheWay));

      await tester.pumpWidget(
        MaterialApp(
          home: WorkerJobDetailScreen(jobId: jobId),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));

      final msgFinder = find.text('Message');
      expect(msgFinder, findsOneWidget);
      await tester.ensureVisible(msgFinder);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(msgFinder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Direct Cooperative Messaging'), findsOneWidget);
      expect(find.text('On my way'), findsOneWidget);
    });
  });
}
