import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const MethodChannel _voiceAudioChannel = MethodChannel('com.shramsetu/voice_call');

/// Platform adapter (Android/Desktop) using native MethodChannel audio/ringtone APIs.
class PlatformVoiceRingtoneAdapter {
  Future<void> startOutgoingRingback() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _voiceAudioChannel.invokeMethod('startOutgoingRingback');
      } catch (e) {
        debugPrint('[VoiceRingtone] Android startOutgoingRingback note: $e');
      }
    }
  }

  Future<void> startIncomingRingtone() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _voiceAudioChannel.invokeMethod('startIncomingRingtone');
      } catch (e) {
        debugPrint('[VoiceRingtone] Android startIncomingRingtone note: $e');
      }
    }
  }

  Future<void> stopAll() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _voiceAudioChannel.invokeMethod('stopRingtone');
      } catch (_) {}
    }
  }
}
