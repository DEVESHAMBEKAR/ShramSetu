import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/models/invoice_models.dart';
import 'package:app/core/utils/order_id_formatter.dart';
import 'package:app/features/customer/presentation/dialogs/invoice_view_dialog.dart';

void main() {
  group('InvoiceModel.fromBooking', () {
    test('parses Supabase nested workers.users, services, and string numeric base_amount', () {
      final booking = <String, dynamic>{
        'id': 'd392b7aa-1111-2222-3333-444455556666',
        'status': 'completed',
        'scheduled_date': '2026-11-15',
        'scheduled_time': '13:00:00',
        'base_amount': '484',
        'customer_location': 'Vadgaon Budruk, Sinhagad Road, Pune',
        'created_at': '2026-11-15T10:30:00Z',
        'services': {'id': 'srv-1', 'name': 'Electrical Wiring Repair'},
        'workers': {
          'id': 'wrk-1',
          'trade': 'Master Electrician',
          'federation_name': 'Pune Central Co-op Federation',
          'users': {'full_name': 'Devesh Ambekar'},
        },
        'customers': {'full_name': 'Priya Kulkarni', 'phone': '+91 98220 12345'},
        'payments': [
          {
            'status': 'paid',
            'payment_method': 'RAZORPAY_UPI',
            'razorpay_payment_id': 'pay_Q123456',
          },
        ],
      };

      final invoice = InvoiceModel.fromBooking(
        booking,
        worker: booking['workers'] as Map<String, dynamic>,
        customer: booking['customers'] as Map<String, dynamic>,
        payment: (booking['payments'] as List).first as Map<String, dynamic>,
      );

      expect(
        invoice.invoiceNumber,
        equals('INV-${OrderIdFormatter.format('d392b7aa-1111-2222-3333-444455556666')}'),
      );
      expect(invoice.artisanName, 'Devesh Ambekar');
      expect(invoice.workerTrade, 'Master Electrician');
      expect(invoice.serviceName, 'Electrical Wiring Repair');
      expect(invoice.customerName, 'Priya Kulkarni');
      expect(invoice.customerPhone, '+91 98220 12345');
      expect(invoice.serviceAddress, 'Vadgaon Budruk, Sinhagad Road, Pune');
      expect(invoice.totalAmount, 484.0);
      expect(invoice.baseAmount, 400.0);
      expect(invoice.welfareCessAmount, 12.0);
      expect(invoice.gstAmount, 72.0);
      expect(invoice.paymentStatus, 'PAID');
      expect(invoice.paymentMode, 'RAZORPAY_UPI');
      expect(invoice.razorpayPaymentId, 'pay_Q123456');
      expect(invoice.isPaid, true);
    });
  });

  group('InvoiceViewDialog UI', () {
    testWidgets('renders invoice breakdown with Share Receipt and Download PDF actions', (tester) async {
      final invoice = InvoiceModel(
        invoiceId: 'INV-2026-D392B7',
        bookingId: 'd392b7',
        customerName: 'Ananya Sharma',
        customerPhone: '+91 91234 56789',
        workerName: 'Devesh Ambekar',
        workerTrade: 'Electrician',
        federationName: 'Pune Central Co-op Federation',
        federationRegNo: 'MH-COOP-01',
        serviceName: 'Electrical Repair',
        serviceLocation: 'Vadgaon Budruk, Pune',
        scheduledDate: '2026-11-15',
        scheduledTime: '13:00:00',
        baseAmount: 400.0,
        cessAmount: 12.0,
        gstAmount: 72.0,
        totalAmount: 484.0,
        paymentStatus: 'PAID',
        paymentMethod: 'UPI / Escrow',
        transactionRef: 'pay_ABC123',
        issuedAt: DateTime(2026, 11, 15, 13, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InvoiceViewDialog(invoice: invoice),
          ),
        ),
      );

      expect(find.text('Tax Invoice & Receipt'), findsOneWidget);
      expect(find.text('INV-2026-D392B7'), findsOneWidget);
      expect(find.text('Devesh Ambekar'), findsOneWidget);
      expect(find.text('Share Receipt'), findsOneWidget);
      expect(find.text('Download PDF'), findsOneWidget);
    });
  });
}
