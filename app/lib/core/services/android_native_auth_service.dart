import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class GoogleAccountPickResult {
  final String? email;
  final bool cancelled;

  const GoogleAccountPickResult({this.email, this.cancelled = false});
}

/// Bridges Android's in-app system Google Account selector (AccountManager)
/// so mobile users choose their Google account directly inside ShramSetu
/// without breaking external browser/Custom Tabs flows.
class AndroidNativeAuthService {
  static const MethodChannel _channel = MethodChannel('com.shramsetu/native_auth');

  static Future<GoogleAccountPickResult> pickGoogleAccount() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const GoogleAccountPickResult();
    }
    try {
      final res = await _channel.invokeMethod<String>('pickGoogleAccount');
      if (res == '__CANCELLED__') {
        return const GoogleAccountPickResult(cancelled: true);
      }
      final clean = res?.trim();
      if (clean != null && clean.contains('@')) {
        return GoogleAccountPickResult(email: clean);
      }
      return const GoogleAccountPickResult();
    } on MissingPluginException {
      return const GoogleAccountPickResult();
    } on PlatformException {
      return const GoogleAccountPickResult();
    } catch (_) {
      return const GoogleAccountPickResult();
    }
  }
}
