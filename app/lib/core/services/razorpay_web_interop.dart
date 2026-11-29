import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('Razorpay')
extension type _RazorpayJS._(JSObject _) implements JSObject {
  external factory _RazorpayJS(JSObject options);
  external void open();
  external void on(String event, JSFunction callback);
}

String _readJsString(JSObject obj, String key) {
  final val = obj.getProperty<JSAny?>(key.toJS);
  if (val == null || val.isUndefinedOrNull) return '';
  return (val as JSString).toDart;
}

/// Opens Razorpay Standard Checkout in Flutter Web via checkout.js.
void openRazorpayWebCheckout({
  required Map<String, dynamic> options,
  required void Function(String paymentId, String orderId, String signature) onSuccess,
  required void Function(String message) onError,
}) {
  try {
    if (!globalContext.hasProperty('Razorpay'.toJS).toDart) {
      onError('Razorpay Web SDK is not loaded. Please check your connection and reload.');
      return;
    }

    final jsOptions = (options.jsify()) as JSObject;

    jsOptions.setProperty(
      'handler'.toJS,
      ((JSObject response) {
        final paymentId = _readJsString(response, 'razorpay_payment_id');
        final orderId = _readJsString(response, 'razorpay_order_id');
        final signature = _readJsString(response, 'razorpay_signature');
        onSuccess(paymentId, orderId, signature);
      }).toJS,
    );

    final modalObj = JSObject();
    modalObj.setProperty(
      'ondismiss'.toJS,
      (() {
        onError('Payment cancelled by user');
      }).toJS,
    );
    jsOptions.setProperty('modal'.toJS, modalObj);

    final rzp = _RazorpayJS(jsOptions);
    rzp.on(
      'payment.failed'.toJS.toDart,
      ((JSObject failure) {
        final err = failure.getProperty<JSObject?>('error'.toJS);
        final desc = err != null ? _readJsString(err, 'description') : '';
        onError(desc.isNotEmpty ? desc : 'Payment failed');
      }).toJS,
    );

    rzp.open();
  } catch (e) {
    onError('Could not launch Razorpay Checkout: $e');
  }
}
