import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../config/dependency_injection.dart';
import '../models/booking_status.dart';
import '../models/communication_models.dart';
import '../models/voice_call_models.dart';
import 'communication_service.dart';
import 'notification_service.dart';
import 'shared_booking_store.dart';
import 'voice_call_ringtone_service.dart';
import 'voice_call_transport.dart';
import '../../shared/widgets/in_app_voice_call_screen.dart';

/// WhatsApp-style Internet Data Voice Call Manager for ShramSetu.
///
/// Strict security invariant:
/// Voice calls are ONLY allowed between a Customer and their **currently connected Worker**
/// on an active booking (`accepted`, `onTheWay`, `arrived`, `inProgress`).
class InAppVoiceCallService {
  InAppVoiceCallService._();
  static final InAppVoiceCallService instance = InAppVoiceCallService._();

  final ValueNotifier<VoiceCallSession?> activeCallNotifier = ValueNotifier<VoiceCallSession?>(null);
  final Random _rng = Random();

  VoiceCallTransport? _transport;
  VoiceCallTransport Function()? _transportFactoryOverride;

  RealtimeChannel? _sessionChannel;
  final Map<String, RealtimeChannel> _incomingUserChannels = {};
  RealtimeChannel? _dbCallsChannel;
  Timer? _ringTimeoutTimer;
  Timer? _durationTimer;
  Timer? _callSyncTimer;
  Timer? _incomingPollTimer;
  List<String> _incomingIdentityIds = <String>[];
  CommunicationRole? _incomingUserRole;
  bool _isCallScreenVisible = false;
  final Set<String> _handledCallIds = <String>{};
  final List<Map<String, dynamic>> _bufferedOutgoingIce = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _pendingIncomingIceBeforeAccept = <Map<String, dynamic>>[];
  final Set<String> _addedRemoteIceKeys = <String>{};
  bool _isCallRecordPersisted = false;

  @visibleForTesting
  void setTransportFactoryForTesting(VoiceCallTransport Function()? factory) {
    _transportFactoryOverride = factory;
  }

  @visibleForTesting
  void resetForTesting() {
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _callSyncTimer?.cancel();
    _incomingPollTimer?.cancel();
    _ringTimeoutTimer = null;
    _durationTimer = null;
    _callSyncTimer = null;
    _incomingPollTimer = null;
    _incomingIdentityIds = <String>[];
    _incomingUserRole = null;
    _bufferedOutgoingIce.clear();
    _pendingIncomingIceBeforeAccept.clear();
    _addedRemoteIceKeys.clear();
    _isCallRecordPersisted = false;
    unawaited(VoiceCallRingtoneService.instance.stopAll());
    unawaited(_cleanupTransportAndChannels());
    activeCallNotifier.value = null;
    _isCallScreenVisible = false;
    _handledCallIds.clear();
    _transportFactoryOverride = null;
  }

  VoiceCallTransport _createTransport() {
    if (_transportFactoryOverride != null) {
      return _transportFactoryOverride!();
    }
    if (AppConfig.useMockData) {
      return MockVoiceCallTransport();
    }
    return WebRtcVoiceCallTransport();
  }

  VoiceCallTransport? get currentTransport => _transport;

  String _generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  /// Checks whether a WhatsApp-style data voice call can be placed for this booking.
  BookingCallEligibilityResult checkEligibility({
    required String bookingId,
    required BookingStatus bookingStatus,
    required String? assignedWorkerId,
    required CommunicationRole callerRole,
    required CommunicationRole calleeRole,
    String? callerId,
    String? calleeId,
  }) {
    return BookingCallEligibility.check(
      bookingId: bookingId,
      bookingStatus: bookingStatus,
      assignedWorkerId: assignedWorkerId,
      callerRole: callerRole,
      calleeRole: calleeRole,
      callerId: callerId,
      calleeId: calleeId,
    );
  }

  /// Resolves connected status synchronously from SharedBookingStore first,
  /// then falls back to DI repository lookup.
  Future<BookingStatus?> _resolveKnownStatus(
    String bookingId,
    BookingStatus? passedStatus,
  ) async {
    if (passedStatus != null) return passedStatus;
    final local = SharedBookingStore.instance.getAllBookings();
    for (final b in local) {
      if (b.id == bookingId) return b.status;
    }
    try {
      final details = await DI.customerRepo.getBookingDetails(bookingId);
      if (details != null && details['status'] != null) {
        return BookingStatus.fromDbString(details['status']?.toString());
      }
    } catch (_) {}
    return null;
  }

  Future<BookingStatus> _resolveEffectiveStatus(
    String bookingId,
    BookingStatus? passedStatus,
  ) async {
    return await _resolveKnownStatus(bookingId, passedStatus) ?? BookingStatus.pending;
  }

  /// Starts a WhatsApp-style internet data voice call ONLY if connected to the assigned worker/customer.
  Future<VoiceCallSession?> startConnectedCall(
    BuildContext context, {
    required String bookingId,
    BookingStatus? bookingStatus,
    required String callerId,
    required String callerName,
    required CommunicationRole callerRole,
    required String? calleeId,
    required String calleeName,
    required CommunicationRole calleeRole,
    String? assignedWorkerId,
    String serviceName = 'Cooperative Service',
    bool pushCallScreen = true,
  }) async {
    if (activeCallNotifier.value?.status.isActive == true) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Another in-app voice call is already active.')),
        );
      }
      return activeCallNotifier.value;
    }

    final resolvedStatus = await _resolveEffectiveStatus(bookingId, bookingStatus);
    final effectiveWorkerId = assignedWorkerId ??
        (calleeRole == CommunicationRole.worker ? calleeId : callerId);
    final effectiveCalleeId = calleeId?.trim().isNotEmpty == true
        ? calleeId!.trim()
        : (effectiveWorkerId ?? '');

    final eligibility = checkEligibility(
      bookingId: bookingId,
      bookingStatus: resolvedStatus,
      assignedWorkerId: effectiveWorkerId,
      callerRole: callerRole,
      calleeRole: calleeRole,
      callerId: callerId,
      calleeId: effectiveCalleeId,
    );

    if (!eligibility.allowed) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF991B1B),
            content: Text(
              eligibility.denialReason ??
                  'In-app voice call is allowed only with your connected worker.',
            ),
          ),
        );
      }
      return null;
    }

    final callId = _generateUuidV4();
    var session = VoiceCallSession(
      callId: callId,
      bookingId: bookingId,
      callerId: callerId.trim(),
      callerName: callerName.trim().isNotEmpty ? callerName.trim() : 'ShramSetu Member',
      callerRole: callerRole,
      calleeId: effectiveCalleeId,
      calleeName: calleeName.trim().isNotEmpty ? calleeName.trim() : 'Connected Partner',
      calleeRole: calleeRole,
      serviceName: serviceName,
      status: VoiceCallStatus.ringing,
      isOutgoing: true,
      startedAt: DateTime.now(),
    );

    _bufferedOutgoingIce.clear();
    _pendingIncomingIceBeforeAccept.clear();
    _addedRemoteIceKeys.clear();
    _isCallRecordPersisted = false;

    activeCallNotifier.value = session;
    unawaited(VoiceCallRingtoneService.instance.startOutgoingRingback());

    final transport = _createTransport();
    _transport = transport;

    if (pushCallScreen && context.mounted) {
      _openCallScreenIfNeeded(context);
    }

    try {
      await _subscribeToCallSessionChannel(callId);

      final offer = await transport.createOffer(
        onIceCandidate: (cand) => _sendIceCandidateSignal(callId, 'caller', cand),
        onConnectionState: (state) async {
          if (state == 'connected') {
            _markConnected();
          } else if (state == 'failed') {
            await endCall(reason: 'Audio connection failed', terminalStatus: VoiceCallStatus.failed);
          }
        },
      );

      session = session.copyWith(sdpOffer: offer);
      activeCallNotifier.value = session;

      final initialCallerIce = List<Map<String, dynamic>>.from(_bufferedOutgoingIce);
      _bufferedOutgoingIce.clear();
      await _persistCallRecord(session, initialCallerIce: initialCallerIce);
      _isCallRecordPersisted = true;

      if (_bufferedOutgoingIce.isNotEmpty) {
        final trailing = List<Map<String, dynamic>>.from(_bufferedOutgoingIce);
        _bufferedOutgoingIce.clear();
        for (final cand in trailing) {
          await _persistIceCandidateToDb(callId, 'caller', cand);
        }
      }

      await _broadcastIncomingCall(session, effectiveWorkerId: effectiveWorkerId);
      _startCallSyncPoller(callId);

      // Push notification fallback so backgrounded worker/customer gets an instant alert
      try {
        await DI.notificationRepo.sendPushNotification(
          recipientUserId: effectiveCalleeId,
          type: 'incoming_voice_call',
          title: 'Incoming ShramSetu Voice Call',
          body: '${session.callerName} is calling via Internet Data for ${session.orderCode} ($serviceName)',
          data: {
            'call_id': callId,
            'booking_id': bookingId,
            'caller_name': session.callerName,
          },
        );
      } catch (_) {}

      _ringTimeoutTimer?.cancel();
      _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
        final cur = activeCallNotifier.value;
        if (cur != null && cur.callId == callId && cur.status == VoiceCallStatus.ringing) {
          unawaited(endCall(reason: 'No answer', terminalStatus: VoiceCallStatus.missed));
        }
      });

      return activeCallNotifier.value;
    } catch (e) {
      debugPrint('[InAppVoiceCall] Failed starting call: $e');
      unawaited(VoiceCallRingtoneService.instance.stopAll());
      activeCallNotifier.value = session.copyWith(
        status: VoiceCallStatus.failed,
        endReason: e.toString().replaceFirst('Exception: ', ''),
        endedAt: DateTime.now(),
      );
      await _cleanupTransportAndChannels();
      return activeCallNotifier.value;
    }
  }

  /// Subscribes to global incoming WhatsApp-style data calls for the logged-in Customer or Worker.
  Future<void> startListeningForIncomingCalls({
    required List<String> identityIds,
    required CommunicationRole currentUserRole,
  }) async {
    if (AppConfig.useMockData) return;

    final cleanIds = identityIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (cleanIds.isEmpty) return;

    _incomingIdentityIds = <String>{..._incomingIdentityIds, ...cleanIds}.toList();
    _incomingUserRole = currentUserRole;

    final client = AppConfig.supabaseClient;
    for (final uid in cleanIds) {
      if (_incomingUserChannels.containsKey(uid)) continue;
      final channel = client.channel('voice_call_user:$uid');
      channel
          .onBroadcast(
            event: 'incoming_call',
            callback: (payload) {
              final data = payload['payload'] is Map
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : Map<String, dynamic>.from(payload);
              unawaited(_handleIncomingSignal(data, currentUserRole: currentUserRole));
            },
          )
          .subscribe();
      _incomingUserChannels[uid] = channel;
    }

    if (_dbCallsChannel == null) {
      final dbChannel = client.channel('voice_calls_db_${cleanIds.first}');
      dbChannel
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'booking_voice_calls',
            callback: (payload) {
              final record = Map<String, dynamic>.from(payload.newRecord);
              final callee = record['callee_id']?.toString().trim() ?? '';
              if (_incomingIdentityIds.contains(callee) && record['status'] == 'ringing') {
                unawaited(_handleIncomingSignal(record, currentUserRole: currentUserRole));
              }
            },
          )
          .subscribe();
      _dbCallsChannel = dbChannel;
    }

    _startIncomingCallPoller();
  }

  Future<void> stopListeningForIncomingCalls() async {
    _incomingPollTimer?.cancel();
    _incomingPollTimer = null;
    _incomingIdentityIds = <String>[];
    _incomingUserRole = null;
    for (final ch in _incomingUserChannels.values) {
      try {
        await AppConfig.supabaseClient.removeChannel(ch);
      } catch (_) {}
    }
    _incomingUserChannels.clear();
    if (_dbCallsChannel != null) {
      try {
        await AppConfig.supabaseClient.removeChannel(_dbCallsChannel!);
      } catch (_) {}
      _dbCallsChannel = null;
    }
  }

  /// Exposed for unit/widget tests & real-time signaling handlers to simulate an incoming call.
  @visibleForTesting
  Future<void> simulateIncomingCallForTesting(
    Map<String, dynamic> payload, {
    required CommunicationRole currentUserRole,
  }) =>
      _handleIncomingSignal(payload, currentUserRole: currentUserRole);

  Future<void> _handleIncomingSignal(
    Map<String, dynamic> payload, {
    required CommunicationRole currentUserRole,
  }) async {
    final callId = (payload['id'] ?? payload['call_id'] ?? '').toString().trim();
    if (callId.isEmpty || _handledCallIds.contains(callId)) return;

    final status = VoiceCallStatus.fromDb(payload['status']?.toString());
    if (status != VoiceCallStatus.ringing) return;

    final incoming = VoiceCallSession.fromJson(payload, isOutgoing: false);
    if (incoming.calleeRole != currentUserRole) return;

    // Enforce connected booking eligibility on the receiver when booking status is known
    final knownStatus = await _resolveKnownStatus(incoming.bookingId, null);
    if (knownStatus != null) {
      final assignedWorker = incoming.callerRole == CommunicationRole.worker
          ? incoming.callerId
          : incoming.calleeId;
      final eligibility = checkEligibility(
        bookingId: incoming.bookingId,
        bookingStatus: knownStatus,
        assignedWorkerId: assignedWorker,
        callerRole: incoming.callerRole,
        calleeRole: incoming.calleeRole,
      );
      if (!eligibility.allowed) {
        return;
      }
    }

    if (activeCallNotifier.value?.status.isActive == true) {
      await _sendStatusSignal(callId, VoiceCallStatus.busy, endReason: 'On another call');
      return;
    }

    _handledCallIds.add(callId);
    _pendingIncomingIceBeforeAccept.clear();
    _addedRemoteIceKeys.clear();
    _bufferedOutgoingIce.clear();
    _isCallRecordPersisted = true;

    final initialCallerCands = payload['caller_ice_candidates'];
    if (initialCallerCands is List) {
      for (final item in initialCallerCands) {
        if (item is Map) {
          await _handleRemoteIceCandidate(Map<String, dynamic>.from(item));
        }
      }
    }

    activeCallNotifier.value = incoming;
    unawaited(VoiceCallRingtoneService.instance.startIncomingRingtone());
    await _subscribeToCallSessionChannel(callId);
    _startCallSyncPoller(callId);

    final navCtx = NotificationService.navigatorKey.currentContext;
    if (navCtx != null && navCtx.mounted) {
      _openCallScreenIfNeeded(navCtx);
    }
  }

  /// Accepts the active incoming data voice call and exchanges WebRTC Answer.
  Future<void> acceptIncomingCall() async {
    final session = activeCallNotifier.value;
    if (session == null || session.isOutgoing || session.status != VoiceCallStatus.ringing) {
      return;
    }

    _ringTimeoutTimer?.cancel();
    unawaited(VoiceCallRingtoneService.instance.stopAll());
    activeCallNotifier.value = session.copyWith(status: VoiceCallStatus.connecting);

    final transport = _transport ?? _createTransport();
    _transport = transport;

    try {
      if (_sessionChannel == null && !AppConfig.useMockData) {
        await _subscribeToCallSessionChannel(session.callId);
      }

      final dbRow = await _fetchCallRowFromDb(session.callId);
      if (dbRow != null) {
        final remoteStatus = VoiceCallStatus.fromDb(dbRow['status']?.toString());
        if (remoteStatus.isTerminal) {
          await endCall(
            reason: dbRow['end_reason']?.toString() ?? remoteStatus.displayLabel,
            terminalStatus: remoteStatus,
          );
          return;
        }
      }

      final offer = session.sdpOffer ??
          (dbRow != null && dbRow['sdp_offer'] is Map
              ? Map<String, dynamic>.from(dbRow['sdp_offer'] as Map)
              : null) ??
          await _fetchOfferFromDb(session.callId) ??
          const {'type': 'offer', 'sdp': ''};

      final answer = await transport.acceptOffer(
        offer: offer,
        onIceCandidate: (cand) => _sendIceCandidateSignal(session.callId, 'callee', cand),
        onConnectionState: (state) async {
          if (state == 'connected') {
            _markConnected();
          } else if (state == 'failed') {
            await endCall(reason: 'Audio connection failed', terminalStatus: VoiceCallStatus.failed);
          }
        },
      );

      final pending = List<Map<String, dynamic>>.from(_pendingIncomingIceBeforeAccept);
      _pendingIncomingIceBeforeAccept.clear();
      for (final cand in pending) {
        await _handleRemoteIceCandidate(cand);
      }

      final dbCallerCands = dbRow?['caller_ice_candidates'];
      if (dbCallerCands is List) {
        for (final item in dbCallerCands) {
          if (item is Map) {
            await _handleRemoteIceCandidate(Map<String, dynamic>.from(item));
          }
        }
      }

      final updated = session.copyWith(
        status: VoiceCallStatus.connecting,
        sdpOffer: offer,
        sdpAnswer: answer,
      );
      activeCallNotifier.value = updated;

      await _sendAnswerSignal(session.callId, answer);
      await _updateCallDbStatus(
        session.callId,
        status: 'connected',
        extra: {
          'sdp_answer': answer,
          'connected_at': DateTime.now().toUtc().toIso8601String(),
        },
      );
      _startCallSyncPoller(session.callId);

      // In mock/test mode, mark connected smoothly once answer is generated
      if (AppConfig.useMockData || _transportFactoryOverride != null) {
        _markConnected();
      }
    } catch (e) {
      debugPrint('[InAppVoiceCall] Accept failed: $e');
      await endCall(
        reason: e.toString().replaceFirst('Exception: ', ''),
        terminalStatus: VoiceCallStatus.failed,
      );
    }
  }

  /// Declines an incoming call cleanly.
  Future<void> declineIncomingCall() async {
    await endCall(
      reason: 'Declined by recipient',
      terminalStatus: VoiceCallStatus.declined,
    );
  }

  Future<void> toggleMute() async {
    final cur = activeCallNotifier.value;
    if (cur == null) return;
    final nextMute = !cur.isMuted;
    await _transport?.setMuted(nextMute);
    activeCallNotifier.value = cur.copyWith(isMuted: nextMute);
  }

  Future<void> toggleSpeaker() async {
    final cur = activeCallNotifier.value;
    if (cur == null) return;
    final nextSpeaker = !cur.isSpeakerOn;
    await _transport?.setSpeakerphone(nextSpeaker);
    activeCallNotifier.value = cur.copyWith(isSpeakerOn: nextSpeaker);
  }

  /// Ends the active call, notifies the remote peer, cleans up WebRTC, and writes a CALL_LOG entry.
  Future<void> endCall({
    String reason = 'Completed',
    VoiceCallStatus terminalStatus = VoiceCallStatus.ended,
  }) async {
    final cur = activeCallNotifier.value;
    if (cur == null) return;

    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _callSyncTimer?.cancel();
    _ringTimeoutTimer = null;
    _durationTimer = null;
    _callSyncTimer = null;
    unawaited(VoiceCallRingtoneService.instance.stopAll());

    if (!cur.status.isTerminal) {
      final finalSession = cur.copyWith(
        status: terminalStatus,
        endReason: reason,
        endedAt: DateTime.now(),
      );
      activeCallNotifier.value = finalSession;

      await _sendStatusSignal(
        cur.callId,
        terminalStatus,
        endReason: reason,
        durationSeconds: cur.durationSeconds,
      );
      await _updateCallDbStatus(
        cur.callId,
        status: terminalStatus.dbValue,
        extra: {
          'end_reason': reason,
          'duration_seconds': cur.durationSeconds,
          'ended_at': DateTime.now().toUtc().toIso8601String(),
        },
      );

      // Log into BookingCommunicationSheet timeline
      try {
        final summary = terminalStatus == VoiceCallStatus.declined
            ? 'In-app data voice call declined'
            : terminalStatus == VoiceCallStatus.missed
                ? 'Missed in-app data voice call'
                : 'In-app data voice call (${cur.formattedDuration})';
        await CommunicationService.instance.recordCallInitiated(
          bookingId: cur.bookingId,
          callerId: cur.callerId,
          callerName: cur.callerName,
          callerRole: cur.callerRole,
          calleeName: cur.calleeName,
          phoneNumber: summary,
          calleeId: cur.calleeId,
          calleeRole: cur.calleeRole,
        );
      } catch (_) {}
    }

    await _cleanupTransportAndChannels();
  }

  void _markConnected() {
    final cur = activeCallNotifier.value;
    if (cur == null || cur.status == VoiceCallStatus.connected || cur.status.isTerminal) {
      return;
    }
    _ringTimeoutTimer?.cancel();
    unawaited(VoiceCallRingtoneService.instance.stopAll());
    activeCallNotifier.value = cur.copyWith(
      status: VoiceCallStatus.connected,
      connectedAt: DateTime.now(),
    );
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final s = activeCallNotifier.value;
      if (s == null || s.status != VoiceCallStatus.connected) {
        _durationTimer?.cancel();
        return;
      }
      activeCallNotifier.value = s.copyWith(durationSeconds: s.durationSeconds + 1);
    });
  }

  void _openCallScreenIfNeeded(BuildContext context) {
    if (_isCallScreenVisible) return;
    _isCallScreenVisible = true;
    Navigator.of(context, rootNavigator: true)
        .push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const InAppVoiceCallScreen(),
      ),
    )
        .whenComplete(() {
      _isCallScreenVisible = false;
    });
  }

  @visibleForTesting
  Future<void> handleRemoteIceSignalForTesting(Map<String, dynamic> candidate) =>
      _handleRemoteIceCandidate(candidate);

  Future<void> _handleRemoteIceCandidate(Map<String, dynamic> cand) async {
    final candStr = cand['candidate']?.toString() ?? '';
    final mid = cand['sdpMid']?.toString() ?? '';
    final mline = cand['sdpMLineIndex']?.toString() ?? '';
    final key = '$candStr|$mid|$mline';
    if (candStr.isEmpty || _addedRemoteIceKeys.contains(key)) {
      return;
    }

    final transport = _transport;
    if (transport == null) {
      final alreadyPending = _pendingIncomingIceBeforeAccept.any(
        (c) => '${c['candidate']}|${c['sdpMid']}|${c['sdpMLineIndex']}' == key,
      );
      if (!alreadyPending) {
        _pendingIncomingIceBeforeAccept.add(Map<String, dynamic>.from(cand));
      }
      return;
    }

    _addedRemoteIceKeys.add(key);
    try {
      await transport.addRemoteIceCandidate(Map<String, dynamic>.from(cand));
    } catch (e) {
      debugPrint('[InAppVoiceCall] Remote ICE add note: $e');
    }
  }

  Future<void> _subscribeToCallSessionChannel(String callId) async {
    if (AppConfig.useMockData) return;
    try {
      final client = AppConfig.supabaseClient;
      if (_sessionChannel != null) {
        await client.removeChannel(_sessionChannel!);
      }
      final ch = client.channel('voice_call_session:$callId');
      final subCompleter = Completer<void>();
      ch
          .onBroadcast(
            event: 'answer',
            callback: (payload) async {
              final data = payload['payload'] is Map
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : Map<String, dynamic>.from(payload);
              final answer = data['sdp_answer'];
              if (answer is Map) {
                final cur = activeCallNotifier.value;
                if (cur != null && cur.callId == callId && cur.isOutgoing && cur.sdpAnswer == null) {
                  unawaited(VoiceCallRingtoneService.instance.stopAll());
                  final parsedAnswer = Map<String, dynamic>.from(answer);
                  activeCallNotifier.value = cur.copyWith(
                    status: VoiceCallStatus.connecting,
                    sdpAnswer: parsedAnswer,
                  );
                  await _transport?.setRemoteAnswer(parsedAnswer);
                  if (_transportFactoryOverride != null) _markConnected();
                }
              }
            },
          )
          .onBroadcast(
            event: 'ice_candidate',
            callback: (payload) async {
              final data = payload['payload'] is Map
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : Map<String, dynamic>.from(payload);
              final side = data['side']?.toString();
              final cur = activeCallNotifier.value;
              if (cur == null || cur.callId != callId) return;
              final expectedRemoteSide = cur.isOutgoing ? 'callee' : 'caller';
              if (side == expectedRemoteSide && data['candidate'] is Map) {
                await _handleRemoteIceCandidate(
                  Map<String, dynamic>.from(data['candidate'] as Map),
                );
              }
            },
          )
          .onBroadcast(
            event: 'status_update',
            callback: (payload) async {
              final data = payload['payload'] is Map
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : Map<String, dynamic>.from(payload);
              final nextStatus = VoiceCallStatus.fromDb(data['status']?.toString());
              final cur = activeCallNotifier.value;
              if (cur != null && cur.callId == callId && nextStatus.isTerminal && !cur.status.isTerminal) {
                _ringTimeoutTimer?.cancel();
                _durationTimer?.cancel();
                _callSyncTimer?.cancel();
                unawaited(VoiceCallRingtoneService.instance.stopAll());
                activeCallNotifier.value = cur.copyWith(
                  status: nextStatus,
                  endReason: data['end_reason']?.toString() ?? nextStatus.displayLabel,
                  endedAt: DateTime.now(),
                );
                await _cleanupTransportAndChannels();
              }
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'booking_voice_calls',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'id',
              value: callId,
            ),
            callback: (payload) async {
              final record = Map<String, dynamic>.from(payload.newRecord);
              await _applyDbCallSnapshot(callId, record);
            },
          )
          .subscribe((status, [error]) {
        if ((status == RealtimeSubscribeStatus.subscribed ||
                status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) &&
            !subCompleter.isCompleted) {
          subCompleter.complete();
        }
      });
      _sessionChannel = ch;
      await subCompleter.future.timeout(
        const Duration(milliseconds: 1600),
        onTimeout: () {},
      );
    } catch (e) {
      debugPrint('[InAppVoiceCall] Subscribe channel note: $e');
    }
  }

  Future<void> _applyDbCallSnapshot(String callId, Map<String, dynamic> record) async {
    final cur = activeCallNotifier.value;
    if (cur == null || cur.callId != callId) return;

    if (cur.isOutgoing && cur.sdpAnswer == null && record['sdp_answer'] is Map) {
      unawaited(VoiceCallRingtoneService.instance.stopAll());
      final answer = Map<String, dynamic>.from(record['sdp_answer'] as Map);
      activeCallNotifier.value = cur.copyWith(
        status: VoiceCallStatus.connecting,
        sdpAnswer: answer,
      );
      await _transport?.setRemoteAnswer(answer);
      if (_transportFactoryOverride != null) _markConnected();
    }

    final iceField = cur.isOutgoing ? 'callee_ice_candidates' : 'caller_ice_candidates';
    final cands = record[iceField];
    if (cands is List) {
      for (final item in cands) {
        if (item is Map) {
          await _handleRemoteIceCandidate(Map<String, dynamic>.from(item));
        }
      }
    }

    final nextStatus = VoiceCallStatus.fromDb(record['status']?.toString());
    final latest = activeCallNotifier.value;
    if (latest != null && nextStatus.isTerminal && !latest.status.isTerminal) {
      _ringTimeoutTimer?.cancel();
      _durationTimer?.cancel();
      _callSyncTimer?.cancel();
      unawaited(VoiceCallRingtoneService.instance.stopAll());
      activeCallNotifier.value = latest.copyWith(
        status: nextStatus,
        endReason: record['end_reason']?.toString() ?? nextStatus.displayLabel,
        endedAt: DateTime.now(),
      );
      await _cleanupTransportAndChannels();
    }
  }

  void _startCallSyncPoller(String callId) {
    _callSyncTimer?.cancel();
    if (AppConfig.useMockData || _transportFactoryOverride != null) return;
    _callSyncTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) async {
      final cur = activeCallNotifier.value;
      if (cur == null || cur.callId != callId || cur.status.isTerminal) {
        _callSyncTimer?.cancel();
        return;
      }
      final row = await _fetchCallRowFromDb(callId);
      if (row != null) {
        await _applyDbCallSnapshot(callId, row);
      }
    });
  }

  void _startIncomingCallPoller() {
    _incomingPollTimer?.cancel();
    if (AppConfig.useMockData || _transportFactoryOverride != null || _incomingIdentityIds.isEmpty) {
      return;
    }
    _incomingPollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) async {
      final role = _incomingUserRole;
      if (role == null || _incomingIdentityIds.isEmpty) return;
      final cur = activeCallNotifier.value;
      if (cur != null && !cur.status.isTerminal) {
        final navCtx = NotificationService.navigatorKey.currentContext;
        if (!cur.isOutgoing &&
            cur.status == VoiceCallStatus.ringing &&
            !_isCallScreenVisible &&
            navCtx != null &&
            navCtx.mounted) {
          _openCallScreenIfNeeded(navCtx);
        }
        return;
      }
      try {
        final rows = await AppConfig.supabaseClient
            .from('booking_voice_calls')
            .select()
            .eq('status', 'ringing')
            .inFilter('callee_id', _incomingIdentityIds)
            .order('started_at', ascending: false)
            .limit(3);
        for (final raw in rows) {
          final record = Map<String, dynamic>.from(raw);
          await _handleIncomingSignal(record, currentUserRole: role);
          break;
        }
      } catch (_) {}
    });
  }

  Future<void> _broadcastIncomingCall(
    VoiceCallSession session, {
    String? effectiveWorkerId,
  }) async {
    if (AppConfig.useMockData) return;
    final targetIds = <String>{session.calleeId};
    if (effectiveWorkerId != null && effectiveWorkerId.trim().isNotEmpty) {
      targetIds.add(effectiveWorkerId.trim());
    }
    final payload = session.toSignalPayload();
    for (final uid in targetIds) {
      try {
        final ch = AppConfig.supabaseClient.channel('voice_call_user:$uid');
        await ch.httpSend(
          event: 'incoming_call',
          payload: payload,
        );
      } catch (e) {
        debugPrint('[InAppVoiceCall] Broadcast incoming_call httpSend error ($uid): $e');
        try {
          final ch = AppConfig.supabaseClient.channel('voice_call_user:$uid');
          final c = Completer<void>();
          ch.subscribe((status, [err]) {
            if (status == RealtimeSubscribeStatus.subscribed && !c.isCompleted) {
              c.complete();
            }
          });
          await c.future.timeout(const Duration(milliseconds: 1200), onTimeout: () {});
          await ch.sendBroadcastMessage(event: 'incoming_call', payload: payload);
          await AppConfig.supabaseClient.removeChannel(ch);
        } catch (_) {}
      }
    }
  }

  Future<void> _sendAnswerSignal(String callId, Map<String, dynamic> answer) async {
    if (AppConfig.useMockData || _sessionChannel == null) return;
    try {
      await _sessionChannel!.httpSend(
        event: 'answer',
        payload: {'call_id': callId, 'sdp_answer': answer},
      );
    } catch (_) {
      try {
        await _sessionChannel!.sendBroadcastMessage(
          event: 'answer',
          payload: {'call_id': callId, 'sdp_answer': answer},
        );
      } catch (_) {}
    }
  }

  Future<void> _sendIceCandidateSignal(
    String callId,
    String side,
    Map<String, dynamic> candidate,
  ) async {
    if (AppConfig.useMockData) return;
    try {
      await _sessionChannel?.sendBroadcastMessage(
        event: 'ice_candidate',
        payload: {'call_id': callId, 'side': side, 'candidate': candidate},
      );
    } catch (_) {}

    if (side == 'caller' && !_isCallRecordPersisted) {
      _bufferedOutgoingIce.add(Map<String, dynamic>.from(candidate));
      return;
    }

    await _persistIceCandidateToDb(callId, side, candidate);
  }

  Future<void> _persistIceCandidateToDb(
    String callId,
    String side,
    Map<String, dynamic> candidate,
  ) async {
    if (AppConfig.useMockData) return;
    try {
      await AppConfig.supabaseClient.rpc(
        'append_voice_call_ice_candidate',
        params: {
          'p_call_id': callId,
          'p_side': side,
          'p_candidate': candidate,
        },
      );
    } catch (_) {}
  }

  Future<void> _sendStatusSignal(
    String callId,
    VoiceCallStatus status, {
    String? endReason,
    int durationSeconds = 0,
  }) async {
    if (AppConfig.useMockData || _sessionChannel == null) return;
    final payload = {
      'call_id': callId,
      'status': status.dbValue,
      if (endReason != null) 'end_reason': endReason,
      'duration_seconds': durationSeconds,
    };
    try {
      await _sessionChannel!.httpSend(
        event: 'status_update',
        payload: payload,
      );
    } catch (_) {
      try {
        await _sessionChannel!.sendBroadcastMessage(
          event: 'status_update',
          payload: payload,
        );
      } catch (_) {}
    }
  }

  Future<void> _persistCallRecord(
    VoiceCallSession session, {
    List<Map<String, dynamic>> initialCallerIce = const [],
  }) async {
    if (AppConfig.useMockData) return;
    try {
      await AppConfig.supabaseClient.from('booking_voice_calls').insert({
        'id': session.callId,
        'booking_id': session.bookingId,
        'caller_id': session.callerId,
        'caller_role': session.callerRole.dbValue,
        'caller_name': session.callerName,
        'callee_id': session.calleeId,
        'callee_role': session.calleeRole.dbValue,
        'callee_name': session.calleeName,
        'status': session.status.dbValue,
        'sdp_offer': session.sdpOffer,
        if (initialCallerIce.isNotEmpty) 'caller_ice_candidates': initialCallerIce,
        'started_at': session.startedAt.toUtc().toIso8601String(),
      });
    } catch (e) {
      debugPrint('[InAppVoiceCall] DB persist note: $e');
    }
  }

  Future<Map<String, dynamic>?> _fetchCallRowFromDb(String callId) async {
    if (AppConfig.useMockData) return null;
    try {
      final row = await AppConfig.supabaseClient
          .from('booking_voice_calls')
          .select()
          .eq('id', callId)
          .maybeSingle();
      if (row != null) {
        return Map<String, dynamic>.from(row);
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _fetchOfferFromDb(String callId) async {
    if (AppConfig.useMockData) return null;
    try {
      final row = await AppConfig.supabaseClient
          .from('booking_voice_calls')
          .select('sdp_offer')
          .eq('id', callId)
          .maybeSingle();
      if (row != null && row['sdp_offer'] is Map) {
        return Map<String, dynamic>.from(row['sdp_offer'] as Map);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _updateCallDbStatus(
    String callId, {
    required String status,
    Map<String, dynamic>? extra,
  }) async {
    if (AppConfig.useMockData) return;
    try {
      await AppConfig.supabaseClient
          .from('booking_voice_calls')
          .update({
            'status': status,
            ...?extra,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', callId);
    } catch (e) {
      debugPrint('[InAppVoiceCall] DB update note: $e');
    }
  }

  Future<void> _cleanupTransportAndChannels() async {
    _callSyncTimer?.cancel();
    _callSyncTimer = null;
    _bufferedOutgoingIce.clear();
    _pendingIncomingIceBeforeAccept.clear();
    _addedRemoteIceKeys.clear();
    _isCallRecordPersisted = false;
    unawaited(VoiceCallRingtoneService.instance.stopAll());
    try {
      await _transport?.dispose();
    } catch (_) {}
    _transport = null;
    if (_sessionChannel != null && !AppConfig.useMockData) {
      try {
        await AppConfig.supabaseClient.removeChannel(_sessionChannel!);
      } catch (_) {}
      _sessionChannel = null;
    }
  }
}
