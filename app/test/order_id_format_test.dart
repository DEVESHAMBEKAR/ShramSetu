import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/invoice_models.dart';
import 'package:app/core/services/lifecycle_notification_service.dart';
import 'package:app/core/services/local_storage_service.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/core/utils/order_id_formatter.dart';
import 'package:app/features/admin/data/repositories/mock_admin_repository.dart';
import 'package:app/features/admin/presentation/screens/admin_bookings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LocalStorageService.clear();
    DI.setup();
    MockAdminRepository().resetForTesting();
    LifecycleNotificationService.instance.clearForTesting();
  });

  group('Canonical ShramSetu Order ID Formatting (SS-ORD-XXXXXX)', () {
    test('OrderIdFormatter produces deterministic SS-ORD-XXXXXX codes for UUIDs and mock IDs without leaking raw UUIDs', () {
      const uuid = 'b0799988-b38b-4e58-9358-3dc2f6dddfae';
      final formatted1 = OrderIdFormatter.format(uuid);
      final formatted2 = OrderIdFormatter.format(uuid);

      expect(formatted1, equals(formatted2));
      expect(formatted1, matches(RegExp(r'^SS-ORD-\d{6}$')));
      expect(OrderIdFormatter.display(uuid), equals('#$formatted1'));
      expect(OrderIdFormatter.format('BK-101'), equals('SS-ORD-000101'));
      expect(OrderIdFormatter.format('SS-ORD-649281'), equals('SS-ORD-649281'));
      expect(OrderIdFormatter.format(''), equals('SS-ORD-000000'));

      final invoice = InvoiceModel.fromBookingAndPayment(
        booking: {
          'id': uuid,
          'base_amount': 450,
        },
      );
      expect(invoice.invoiceId, equals('INV-$formatted1'));
    });

    test('Lifecycle notifications use canonical #SS-ORD-XXXXXX order code', () async {
      const uuid = 'b0799988-b38b-4e58-9358-3dc2f6dddfae';
      final expectedCode = OrderIdFormatter.format(uuid);

      await LifecycleNotificationService.instance.notifyOrderPlaced(
        bookingId: uuid,
        customerId: 'c1',
        customerName: 'Aarav',
        customerEmail: 'aarav@example.com',
        workerId: 'w1',
        workerName: 'Devesh',
        serviceName: 'Pipe Repair',
        scheduledDate: '2026-12-05',
        scheduledTime: '10:00 AM',
        amount: 393,
      );

      final logs = LifecycleNotificationService.instance.recentLocalLogs;
      expect(logs.any((l) => l.subject.contains('#$expectedCode')), isTrue);
      expect(logs.any((l) => l.subject.contains(uuid)), isFalse);
    });

    testWidgets('AdminBookingsScreen displays formatted Order #SS-ORD-XXXXXX instead of raw UUID', (tester) async {
      const rawUuid = 'b0799988-b38b-4e58-9358-3dc2f6dddfae';
      final expectedDisplay = OrderIdFormatter.display(rawUuid);

      SharedBookingStore.instance.addExternalBooking({
        'id': rawUuid,
        'customer_id': 'c-1',
        'customer_name': 'Suryakant',
        'customer_location': 'Kothrud, Pune',
        'customer_phone': '9822011111',
        'service_name': 'Tap & Mixer Repair',
        'scheduled_date': 'Today',
        'scheduled_time': '11:00 AM',
        'base_amount': 358.0,
        'labor_allowance': 35.0,
        'status': 'completed',
        'created_at': 'Just now',
        'worker_id': 'W1',
        'worker_name': 'Devesh',
        'federation_ref_id': '11111111-0000-0000-0000-000000000001',
      });

      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(const MaterialApp(home: AdminBookingsScreen()));
      await tester.pumpAndSettle();

      expect(find.textContaining('Order $expectedDisplay'), findsOneWidget);
      expect(find.textContaining(rawUuid), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
