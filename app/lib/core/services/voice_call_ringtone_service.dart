import 'voice_call_ringtone_stub.dart'
    if (dart.library.js_interop) 'voice_call_ringtone_web.dart';

/// Cross-platform outgoing ringback and incoming call ringtone controller.
/// Plays native Ringtone + ToneGenerator on Android and Web Audio API tones on Laptop/Web.
class VoiceCallRingtoneService {
  VoiceCallRingtoneService._();
  static final VoiceCallRingtoneService instance = VoiceCallRingtoneService._();

  final PlatformVoiceRingtoneAdapter _adapter = PlatformVoiceRingtoneAdapter();
  bool _isPlaying = false;

  bool get isPlaying => _isPlaying;

  Future<void> startOutgoingRingback() async {
    _isPlaying = true;
    await _adapter.startOutgoingRingback();
  }

  Future<void> startIncomingRingtone() async {
    _isPlaying = true;
    await _adapter.startIncomingRingtone();
  }

  Future<void> stopAll() async {
    _isPlaying = false;
    await _adapter.stopAll();
  }
}
