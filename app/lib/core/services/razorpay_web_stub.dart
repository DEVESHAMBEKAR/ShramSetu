/// Stub for Razorpay Web Checkout on mobile/desktop IO platforms.
void openRazorpayWebCheckout({
  required Map<String, dynamic> options,
  required void Function(String paymentId, String orderId, String signature) onSuccess,
  required void Function(String message) onError,
}) {
  onError('Web checkout is only supported on browser targets.');
}
