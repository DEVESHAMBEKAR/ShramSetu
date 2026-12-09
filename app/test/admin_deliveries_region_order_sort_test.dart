import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/config/dependency_injection.dart';
import 'package:app/core/models/booking_status.dart';
import 'package:app/core/services/shared_booking_store.dart';
import 'package:app/core/utils/order_id_formatter.dart';
import 'package:app/features/admin/presentation/screens/admin_bookings_screen.dart';
import 'package:app/shared/widgets/live_delivery_map_widget.dart';

void main() {
  setUp(() {
    DI.setup();
  });

  group('AdminBookingsScreen Region, Specific Order & Sort Controls', () {
    testWidgets('Super Admin can filter all deliveries by specific region and specific order (syncs fleet map)', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nashikId = await SharedBookingStore.instance.createBooking(
        workerId: 'W-NSK-1',
        serviceId: 'c1',
        serviceName: 'Nashik MCB Work',
        workerName: 'Vikram Pawar',
        scheduledDate: 'Today',
        scheduledTime: '11:00 AM',
        amount: 299.0,
        customerId: 'c-nsk-1',
        customerName: 'Nashik Client',
        customerLocation: 'College Road, Nashik',
        paymentMethod: 'RAZORPAY',
        status: BookingStatus.onTheWay.toDbString(),
      );

      final puneId = await SharedBookingStore.instance.createBooking(
        workerId: 'W-PUN-1',
        serviceId: 'c2',
        serviceName: 'Pune Pipe Leak',
        workerName: 'Devesh',
        scheduledDate: 'Today',
        scheduledTime: '02:00 PM',
        amount: 550.0,
        customerId: 'c-pun-1',
        customerName: 'Pune Client',
        customerLocation: 'Kothrud, Pune',
        paymentMethod: 'CASH',
        status: BookingStatus.inProgress.toDbString(),
      );

      await tester.pumpWidget(
        const MaterialApp(home: AdminBookingsScreen(isSuperAdmin: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Both deliveries appear initially and LiveFleetMapWidget is present
      expect(find.byType(LiveFleetMapWidget), findsOneWidget);
      expect(find.textContaining('Nashik Client'), findsOneWidget);
      expect(find.textContaining('Pune Client'), findsOneWidget);

      // 1. Filter to Nashik region
      await tester.tap(find.text('All Regions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nashik').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Nashik Client'), findsOneWidget);
      expect(find.textContaining('Pune Client'), findsNothing);
      final mapAfterRegion = tester.widget<LiveFleetMapWidget>(find.byType(LiveFleetMapWidget));
      expect(mapAfterRegion.deliveries.every((d) => d.bookingId == nashikId), isTrue);

      // Reset filters
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pune Client'), findsOneWidget);

      // 2. Search specifically for the Pune Order ID
      final puneDisplayId = OrderIdFormatter.display(puneId);
      await tester.enterText(find.byType(TextField), puneDisplayId);
      await tester.pumpAndSettle();

      expect(find.textContaining('Pune Client'), findsOneWidget);
      expect(find.textContaining('Nashik Client'), findsNothing);
      final mapAfterOrder = tester.widget<LiveFleetMapWidget>(find.byType(LiveFleetMapWidget));
      expect(mapAfterOrder.deliveries.length, equals(1));
      expect(mapAfterOrder.deliveries.first.bookingId, equals(puneId));
    });

    testWidgets('Federation Admin sees ward/area filter, sort options, and renders cleanly on 360x800 mobile', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: AdminBookingsScreen(isSuperAdmin: false)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull);
      expect(find.text('All Areas'), findsOneWidget);
      expect(find.text('Newest First'), findsOneWidget);

      // Switch Sort order to Amount: High to Low
      await tester.tap(find.text('Newest First'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Amount: High to Low').last);
      await tester.pumpAndSettle();

      expect(find.text('Amount: High to Low'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
