import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';

@JS('AudioContext')
extension type _AudioContextJS._(JSObject _) implements JSObject {
  external factory _AudioContextJS();
  external _OscillatorNodeJS createOscillator();
  external _GainNodeJS createGain();
  external JSObject get destination;
  external double get currentTime;
  external String get state;
  external JSPromise resume();
}

@JS()
extension type _OscillatorNodeJS._(JSObject _) implements JSObject {
  external set type(String value);
  external _AudioParamJS get frequency;
  external void connect(JSObject destination);
  external void start([double when]);
  external void stop([double when]);
}

@JS()
extension type _GainNodeJS._(JSObject _) implements JSObject {
  external _AudioParamJS get gain;
  external void connect(JSObject destination);
}

@JS()
extension type _AudioParamJS._(JSObject _) implements JSObject {
  external set value(double v);
  external void setValueAtTime(double value, double startTime);
  external void exponentialRampToValueAtTime(double value, double endTime);
}

/// Web Audio API synthesizer for outgoing ringback and incoming ringtone in Laptop/Mobile browsers.
class PlatformVoiceRingtoneAdapter {
  _AudioContextJS? _ctx;
  Timer? _loopTimer;
  final List<_OscillatorNodeJS> _activeOscs = [];

  _AudioContextJS? _ensureCtx() {
    try {
      if (_ctx == null) {
        if (globalContext.hasProperty('AudioContext'.toJS).toDart) {
          _ctx = _AudioContextJS();
        }
      }
      final c = _ctx;
      if (c != null && c.state == 'suspended') {
        c.resume();
      }
      return c;
    } catch (e) {
      debugPrint('[VoiceRingtoneWeb] AudioContext unavailable: $e');
      return null;
    }
  }

  void _playDualTone({
    required double freqA,
    required double freqB,
    required double durationSec,
    required double volume,
    double delaySec = 0.0,
  }) {
    final ctx = _ensureCtx();
    if (ctx == null) return;
    try {
      final now = ctx.currentTime + delaySec;
      for (final freq in [freqA, freqB]) {
        final osc = ctx.createOscillator();
        final gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(freq, now);
        gain.gain.setValueAtTime(0.0001, now);
        gain.gain.exponentialRampToValueAtTime(volume, now + 0.03);
        gain.gain.exponentialRampToValueAtTime(volume, now + durationSec - 0.05);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + durationSec);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + durationSec + 0.02);
        _activeOscs.add(osc);
      }
    } catch (_) {}
  }

  Future<void> startOutgoingRingback() async {
    await stopAll();
    void pulse() {
      // Classic Indian/global ringback cadence: gentle 440Hz+480Hz pulse
      _playDualTone(freqA: 440.0, freqB: 480.0, durationSec: 0.45, volume: 0.06, delaySec: 0.0);
      _playDualTone(freqA: 440.0, freqB: 480.0, durationSec: 0.45, volume: 0.06, delaySec: 0.6);
    }

    pulse();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 2800), (_) => pulse());
  }

  Future<void> startIncomingRingtone() async {
    await stopAll();
    void chime() {
      // Pleasant double-ring chime for Laptop/Browser incoming calls
      _playDualTone(freqA: 523.25, freqB: 659.25, durationSec: 0.35, volume: 0.14, delaySec: 0.0);
      _playDualTone(freqA: 659.25, freqB: 783.99, durationSec: 0.45, volume: 0.14, delaySec: 0.42);
      _playDualTone(freqA: 523.25, freqB: 659.25, durationSec: 0.35, volume: 0.14, delaySec: 1.05);
      _playDualTone(freqA: 659.25, freqB: 783.99, durationSec: 0.45, volume: 0.14, delaySec: 1.47);
    }

    chime();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 2600), (_) => chime());
  }

  Future<void> stopAll() async {
    _loopTimer?.cancel();
    _loopTimer = null;
    for (final osc in _activeOscs) {
      try {
        osc.stop(0.0);
      } catch (_) {}
    }
    _activeOscs.clear();
  }
}
