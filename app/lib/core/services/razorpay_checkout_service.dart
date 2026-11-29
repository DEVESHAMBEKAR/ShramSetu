import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../config/dependency_injection.dart';
import '../models/payment_models.dart';
import 'razorpay_web_stub.dart'
    if (dart.library.js_interop) 'razorpay_web_interop.dart';

/// Unified Razorpay Checkout service supporting both Android/iOS (`razorpay_flutter`)
/// and Web (`checkout.js`). Separates payment gateway orchestration from UI screens.
class RazorpayCheckoutService {
  Razorpay? _razorpay;

  void Function(String bookingId)? _onVerified;
  void Function(String message)? _onError;
  void Function(String walletName)? _onExternalWallet;
  String? _activeBookingId;
  String? _activeOrderId;

  RazorpayCheckoutService() {
    if (!kIsWeb) {
      _razorpay = Razorpay();
      _razorpay!.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleMobileSuccess);
      _razorpay!.on(Razorpay.EVENT_PAYMENT_ERROR, _handleMobileError);
      _razorpay!.on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    }
  }

  void dispose() {
    _razorpay?.clear();
    _razorpay = null;
  }

  /// Creates an order via [DI.paymentRepo], opens Razorpay Checkout, and verifies payment.
  Future<void> startCheckout({
    required String bookingId,
    required String description,
    String? prefillContact,
    String? prefillEmail,
    required void Function(String bookingId) onVerified,
    required void Function(String message) onError,
    void Function(String walletName)? onExternalWallet,
  }) async {
    _activeBookingId = bookingId;
    _onVerified = onVerified;
    _onError = onError;
    _onExternalWallet = onExternalWallet;

    final PaymentOrderResult orderResult = await DI.paymentRepo.createPaymentOrder(bookingId);
    _activeOrderId = orderResult.orderId;

    final options = <String, dynamic>{
      'key': orderResult.keyId,
      'amount': orderResult.amountPaise,
      'currency': orderResult.currency,
      if (orderResult.orderId.isNotEmpty) 'order_id': orderResult.orderId,
      'name': 'ShramSetu',
      'description': description,
      'prefill': {
        'contact': prefillContact ?? '',
        'email': prefillEmail ?? '',
      },
      'notes': {
        'booking_id': bookingId,
      },
      'theme': {'color': '#0B2545'},
    };

    if (kIsWeb) {
      openRazorpayWebCheckout(
        options: options,
        onSuccess: (paymentId, orderId, signature) {
          _verifyAndComplete(
            paymentId: paymentId,
            orderId: orderId.isNotEmpty ? orderId : (_activeOrderId ?? ''),
            signature: signature,
          );
        },
        onError: (msg) {
          _activeBookingId = null;
          _onError?.call(msg);
        },
      );
    } else {
      _razorpay!.open(options);
    }
  }

  void _handleMobileSuccess(PaymentSuccessResponse response) {
    _verifyAndComplete(
      paymentId: response.paymentId ?? '',
      orderId: (response.orderId != null && response.orderId!.isNotEmpty)
          ? response.orderId!
          : (_activeOrderId ?? ''),
      signature: response.signature ?? '',
    );
  }

  void _handleMobileError(PaymentFailureResponse response) {
    _activeBookingId = null;
    final msg = response.message ?? 'Payment cancelled or failed';
    _onError?.call(msg);
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    _onExternalWallet?.call(response.walletName ?? 'External Wallet');
  }

  Future<void> _verifyAndComplete({
    required String paymentId,
    required String orderId,
    required String signature,
  }) async {
    final bookingId = _activeBookingId;
    if (bookingId == null) return;

    try {
      final verified = await DI.paymentRepo.verifyPayment(
        bookingId: bookingId,
        razorpayOrderId: orderId,
        razorpayPaymentId: paymentId,
        razorpaySignature: signature,
      );

      _activeBookingId = null;
      if (verified) {
        _onVerified?.call(bookingId);
      } else {
        _onError?.call('Payment verification failed. Please contact support.');
      }
    } catch (e) {
      _activeBookingId = null;
      _onError?.call('Verification error: $e');
    }
  }
}
