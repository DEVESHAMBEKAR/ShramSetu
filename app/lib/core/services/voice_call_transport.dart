import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Transport abstraction for ShramSetu P2P Internet Data Voice Calls.
/// Uses WebRTC on Android/Web live builds and a deterministic mock transport in tests.
abstract class VoiceCallTransport {
  Future<bool> ensureAudioPermission();

  Future<Map<String, dynamic>> createOffer({
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  });

  Future<Map<String, dynamic>> acceptOffer({
    required Map<String, dynamic> offer,
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  });

  Future<void> setRemoteAnswer(Map<String, dynamic> answer);

  Future<void> addRemoteIceCandidate(Map<String, dynamic> candidate);

  Future<void> setMuted(bool muted);

  Future<void> setSpeakerphone(bool speakerOn);

  /// Optional invisible audio sink widget required on Flutter Web so browsers play remote audio.
  Widget? buildRemoteAudioRendererWidget() => null;

  Future<void> dispose();
}

/// Real WebRTC audio-over-data transport using STUN NAT traversal and Supabase signaling.
class WebRtcVoiceCallTransport implements VoiceCallTransport {
  static const MethodChannel _nativeAudioChannel = MethodChannel('com.shramsetu/voice_call');

  static Map<String, dynamic> _buildRtcConfig() {
    final iceServers = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
      // Public OpenRelay TURN servers for mobile carrier CGNAT / laptop Wi-Fi traversal
      {
        'urls': [
          'turn:openrelay.metered.ca:80',
          'turn:openrelay.metered.ca:443',
          'turn:openrelay.metered.ca:443?transport=tcp',
          'turns:openrelay.metered.ca:443?transport=tcp',
        ],
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      },
    ];

    try {
      final customTurn = dotenv.maybeGet('VOICE_TURN_URL')?.trim();
      final customUser = dotenv.maybeGet('VOICE_TURN_USERNAME')?.trim();
      final customPass = dotenv.maybeGet('VOICE_TURN_CREDENTIAL')?.trim();
      if (customTurn != null && customTurn.isNotEmpty) {
        iceServers.add({
          'urls': customTurn,
          if (customUser != null && customUser.isNotEmpty) 'username': customUser,
          if (customPass != null && customPass.isNotEmpty) 'credential': customPass,
        });
      }
    } catch (_) {}

    return {
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
      'iceCandidatePoolSize': 4,
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
    };
  }

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  RTCVideoRenderer? _remoteAudioRenderer;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingIceCandidates = [];
  final Set<String> _addedCandidateStrings = {};
  Timer? _failureGraceTimer;
  bool _isConnected = false;
  bool _disposed = false;

  @override
  Future<bool> ensureAudioPermission() async {
    if (kIsWeb) {
      return true;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final granted = await _nativeAudioChannel.invokeMethod<bool>(
          'ensureMicrophonePermission',
        );
        return granted ?? false;
      } catch (e) {
        debugPrint('[VoiceTransport] Native mic permission check skipped: $e');
      }
    }
    return true;
  }

  Future<void> _initPeerConnection({
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  }) async {
    final permOk = await ensureAudioPermission();
    if (!permOk) {
      throw Exception('Microphone permission is required for internet voice calls.');
    }

    if (kIsWeb && _remoteAudioRenderer == null) {
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      _remoteAudioRenderer = renderer;
    }

    final pc = await createPeerConnection(_buildRtcConfig());
    _pc = pc;

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (_disposed || candidate.candidate == null || candidate.candidate!.trim().isEmpty) return;
      unawaited(onIceCandidate({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }));
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (_disposed) return;
      if (event.streams.isNotEmpty && _remoteAudioRenderer != null) {
        _remoteAudioRenderer!.srcObject = event.streams.first;
      }
    };

    pc.onAddStream = (MediaStream stream) {
      if (_disposed) return;
      if (_remoteAudioRenderer != null) {
        _remoteAudioRenderer!.srcObject = stream;
      }
    };

    void scheduleFailureGrace(Future<void> Function(String state) cb, int ms) {
      if (_disposed || _isConnected) return;
      _failureGraceTimer?.cancel();
      _failureGraceTimer = Timer(Duration(milliseconds: ms), () {
        if (!_disposed && !_isConnected) {
          unawaited(cb('failed'));
        }
      });
    }

    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (_disposed) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _isConnected = true;
        _failureGraceTimer?.cancel();
        unawaited(onConnectionState('connected'));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        scheduleFailureGrace(onConnectionState, 2200);
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(onConnectionState('disconnected'));
      }
    };

    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (_disposed) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _isConnected = true;
        _failureGraceTimer?.cancel();
        unawaited(onConnectionState('connected'));
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateChecking) {
        _failureGraceTimer?.cancel();
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        scheduleFailureGrace(onConnectionState, 4000);
      }
    };

    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    _localStream = stream;

    for (final track in stream.getAudioTracks()) {
      await pc.addTrack(track, stream);
    }

    // Default to earpiece for private WhatsApp-like voice calls.
    await setSpeakerphone(false);
  }

  Future<void> _flushPendingIce() async {
    final pc = _pc;
    if (pc == null || !_remoteDescriptionSet) return;
    while (_pendingIceCandidates.isNotEmpty) {
      final candidate = _pendingIceCandidates.removeAt(0);
      try {
        await pc.addCandidate(candidate);
      } catch (e) {
        debugPrint('[VoiceTransport] Error flushing ICE candidate: $e');
      }
    }
  }

  @override
  Future<Map<String, dynamic>> createOffer({
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  }) async {
    await _initPeerConnection(
      onIceCandidate: onIceCandidate,
      onConnectionState: onConnectionState,
    );
    final pc = _pc!;
    final offer = await pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await pc.setLocalDescription(offer);
    return {
      'sdp': offer.sdp,
      'type': offer.type ?? 'offer',
    };
  }

  @override
  Future<Map<String, dynamic>> acceptOffer({
    required Map<String, dynamic> offer,
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  }) async {
    await _initPeerConnection(
      onIceCandidate: onIceCandidate,
      onConnectionState: onConnectionState,
    );
    final pc = _pc!;
    await pc.setRemoteDescription(
      RTCSessionDescription(
        offer['sdp']?.toString(),
        offer['type']?.toString() ?? 'offer',
      ),
    );
    _remoteDescriptionSet = true;
    await _flushPendingIce();

    final answer = await pc.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': false,
    });
    await pc.setLocalDescription(answer);
    return {
      'sdp': answer.sdp,
      'type': answer.type ?? 'answer',
    };
  }

  @override
  Future<void> setRemoteAnswer(Map<String, dynamic> answer) async {
    final pc = _pc;
    if (pc == null) return;
    await pc.setRemoteDescription(
      RTCSessionDescription(
        answer['sdp']?.toString(),
        answer['type']?.toString() ?? 'answer',
      ),
    );
    _remoteDescriptionSet = true;
    await _flushPendingIce();
  }

  @override
  Future<void> addRemoteIceCandidate(Map<String, dynamic> candidate) async {
    final rawCand = candidate['candidate']?.toString();
    if (rawCand == null || rawCand.isEmpty) return;
    if (_addedCandidateStrings.contains(rawCand)) return;
    _addedCandidateStrings.add(rawCand);
    final ice = RTCIceCandidate(
      rawCand,
      candidate['sdpMid']?.toString(),
      (candidate['sdpMLineIndex'] as num?)?.toInt(),
    );
    if (_pc == null || !_remoteDescriptionSet) {
      _pendingIceCandidates.add(ice);
      return;
    }
    try {
      await _pc!.addCandidate(ice);
    } catch (e) {
      debugPrint('[VoiceTransport] addRemoteIceCandidate error: $e');
    }
  }

  @override
  Future<void> setMuted(bool muted) async {
    final tracks = _localStream?.getAudioTracks() ?? const <MediaStreamTrack>[];
    for (final t in tracks) {
      t.enabled = !muted;
    }
  }

  @override
  Future<void> setSpeakerphone(bool speakerOn) async {
    if (kIsWeb) return;
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _nativeAudioChannel.invokeMethod('setSpeakerphone', {'enabled': speakerOn});
      } catch (_) {}
    }
  }

  @override
  Widget? buildRemoteAudioRendererWidget() {
    final renderer = _remoteAudioRenderer;
    if (!kIsWeb || renderer == null) return null;
    return SizedBox(
      width: 1,
      height: 1,
      child: Opacity(
        opacity: 0.01,
        child: RTCVideoView(renderer),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _failureGraceTimer?.cancel();
    _failureGraceTimer = null;
    try {
      final tracks = _localStream?.getTracks() ?? const <MediaStreamTrack>[];
      for (final track in tracks) {
        await track.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;
    try {
      await _pc?.close();
      await _pc?.dispose();
    } catch (_) {}
    _pc = null;
    try {
      _remoteAudioRenderer?.srcObject = null;
      await _remoteAudioRenderer?.dispose();
    } catch (_) {}
    _remoteAudioRenderer = null;
    _pendingIceCandidates.clear();
    _addedCandidateStrings.clear();
  }
}

/// Deterministic zero-hardware transport used in Mock Mode and automated widget/unit tests.
class MockVoiceCallTransport implements VoiceCallTransport {
  bool isMuted = false;
  bool isSpeakerOn = false;
  bool allowPermission;
  final List<Map<String, dynamic>> receivedIceCandidates = [];
  Map<String, dynamic>? lastRemoteAnswer;

  MockVoiceCallTransport({this.allowPermission = true});

  @override
  Future<bool> ensureAudioPermission() async => allowPermission;

  @override
  Future<Map<String, dynamic>> createOffer({
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  }) async {
    if (!allowPermission) {
      throw Exception('Microphone permission denied');
    }
    return const {'type': 'offer', 'sdp': 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'};
  }

  @override
  Future<Map<String, dynamic>> acceptOffer({
    required Map<String, dynamic> offer,
    required Future<void> Function(Map<String, dynamic> candidate) onIceCandidate,
    required Future<void> Function(String state) onConnectionState,
  }) async {
    if (!allowPermission) {
      throw Exception('Microphone permission denied');
    }
    Future<void>.delayed(const Duration(milliseconds: 20), () {
      unawaited(onConnectionState('connected'));
    });
    return const {'type': 'answer', 'sdp': 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n'};
  }

  @override
  Future<void> setRemoteAnswer(Map<String, dynamic> answer) async {
    lastRemoteAnswer = answer;
  }

  @override
  Future<void> addRemoteIceCandidate(Map<String, dynamic> candidate) async {
    receivedIceCandidates.add(candidate);
  }

  @override
  Future<void> setMuted(bool muted) async {
    isMuted = muted;
  }

  @override
  Future<void> setSpeakerphone(bool speakerOn) async {
    isSpeakerOn = speakerOn;
  }

  @override
  Widget? buildRemoteAudioRendererWidget() => null;

  @override
  Future<void> dispose() async {}
}
