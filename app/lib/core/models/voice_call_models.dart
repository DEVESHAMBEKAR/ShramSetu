import 'booking_status.dart';
import 'communication_models.dart';
import '../utils/order_id_formatter.dart';

/// Lifecycle states of an in-app WhatsApp-style internet data voice call.
enum VoiceCallStatus {
  ringing,
  connecting,
  connected,
  ended,
  declined,
  missed,
  busy,
  failed;

  bool get isTerminal =>
      this == VoiceCallStatus.ended ||
      this == VoiceCallStatus.declined ||
      this == VoiceCallStatus.missed ||
      this == VoiceCallStatus.busy ||
      this == VoiceCallStatus.failed;

  bool get isActive => !isTerminal;

  String get dbValue => name;

  String get displayLabel {
    switch (this) {
      case VoiceCallStatus.ringing:
        return 'Ringing...';
      case VoiceCallStatus.connecting:
        return 'Connecting audio...';
      case VoiceCallStatus.connected:
        return 'Connected • Data Audio';
      case VoiceCallStatus.ended:
        return 'Call ended';
      case VoiceCallStatus.declined:
        return 'Call declined';
      case VoiceCallStatus.missed:
        return 'No answer';
      case VoiceCallStatus.busy:
        return 'Line busy';
      case VoiceCallStatus.failed:
        return 'Connection failed';
    }
  }

  static VoiceCallStatus fromDb(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'connecting':
        return VoiceCallStatus.connecting;
      case 'connected':
        return VoiceCallStatus.connected;
      case 'ended':
        return VoiceCallStatus.ended;
      case 'declined':
        return VoiceCallStatus.declined;
      case 'missed':
        return VoiceCallStatus.missed;
      case 'busy':
        return VoiceCallStatus.busy;
      case 'failed':
        return VoiceCallStatus.failed;
      case 'ringing':
      default:
        return VoiceCallStatus.ringing;
    }
  }
}

/// Validates whether two users are permitted to connect via ShramSetu in-app data voice call.
/// Calls are STRICTLY restricted to a Customer and their assigned, currently connected Worker.
class BookingCallEligibilityResult {
  final bool allowed;
  final String? denialReason;

  const BookingCallEligibilityResult._({
    required this.allowed,
    this.denialReason,
  });

  const BookingCallEligibilityResult.ok() : this._(allowed: true);

  const BookingCallEligibilityResult.denied(String reason)
      : this._(allowed: false, denialReason: reason);
}

class BookingCallEligibility {
  const BookingCallEligibility._();

  static bool isConnectedBookingStatus(BookingStatus status) {
    return status == BookingStatus.accepted ||
        status == BookingStatus.onTheWay ||
        status == BookingStatus.arrived ||
        status == BookingStatus.inProgress;
  }

  static BookingCallEligibilityResult check({
    required String bookingId,
    required BookingStatus bookingStatus,
    required String? assignedWorkerId,
    required CommunicationRole callerRole,
    required CommunicationRole calleeRole,
    String? callerId,
    String? calleeId,
  }) {
    if (bookingId.trim().isEmpty) {
      return const BookingCallEligibilityResult.denied(
        'In-app voice calls require an active booking with a connected worker.',
      );
    }

    if (callerRole == CommunicationRole.admin || calleeRole == CommunicationRole.admin) {
      return const BookingCallEligibilityResult.denied(
        'In-app data voice calls connect Customers and assigned Workers only.',
      );
    }

    if (callerRole == calleeRole) {
      return const BookingCallEligibilityResult.denied(
        'Calls are only permitted between a Customer and their connected Worker.',
      );
    }

    final cleanWorker = assignedWorkerId?.trim() ?? '';
    if (cleanWorker.isEmpty ||
        cleanWorker.toLowerCase() == 'unassigned' ||
        cleanWorker.toLowerCase() == 'null') {
      return const BookingCallEligibilityResult.denied(
        'No worker is connected to this booking yet.',
      );
    }

    if (callerId != null && calleeId != null && callerId.trim().isNotEmpty && callerId.trim() == calleeId.trim()) {
      return const BookingCallEligibilityResult.denied(
        'Cannot place an in-app call to the same account.',
      );
    }

    if (!isConnectedBookingStatus(bookingStatus)) {
      if (bookingStatus == BookingStatus.pending) {
        return const BookingCallEligibilityResult.denied(
          'In-app voice call unlocks once your connected worker accepts the booking.',
        );
      }
      return const BookingCallEligibilityResult.denied(
        'In-app voice call is only available while the booking is active with your connected worker.',
      );
    }

    return const BookingCallEligibilityResult.ok();
  }
}

/// Active or historical WhatsApp-style data voice call state.
class VoiceCallSession {
  final String callId;
  final String bookingId;
  final String callerId;
  final String callerName;
  final CommunicationRole callerRole;
  final String calleeId;
  final String calleeName;
  final CommunicationRole calleeRole;
  final String serviceName;
  final VoiceCallStatus status;
  final bool isOutgoing;
  final bool isMuted;
  final bool isSpeakerOn;
  final int durationSeconds;
  final Map<String, dynamic>? sdpOffer;
  final Map<String, dynamic>? sdpAnswer;
  final String? endReason;
  final DateTime startedAt;
  final DateTime? connectedAt;
  final DateTime? endedAt;

  const VoiceCallSession({
    required this.callId,
    required this.bookingId,
    required this.callerId,
    required this.callerName,
    required this.callerRole,
    required this.calleeId,
    required this.calleeName,
    required this.calleeRole,
    this.serviceName = 'Cooperative Service',
    this.status = VoiceCallStatus.ringing,
    required this.isOutgoing,
    this.isMuted = false,
    this.isSpeakerOn = false,
    this.durationSeconds = 0,
    this.sdpOffer,
    this.sdpAnswer,
    this.endReason,
    required this.startedAt,
    this.connectedAt,
    this.endedAt,
  });

  String get orderCode => OrderIdFormatter.display(bookingId);
  String get counterpartName => isOutgoing ? calleeName : callerName;
  CommunicationRole get counterpartRole => isOutgoing ? calleeRole : callerRole;

  String get formattedDuration {
    final mins = (durationSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (durationSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  VoiceCallSession copyWith({
    String? callId,
    String? bookingId,
    String? callerId,
    String? callerName,
    CommunicationRole? callerRole,
    String? calleeId,
    String? calleeName,
    CommunicationRole? calleeRole,
    String? serviceName,
    VoiceCallStatus? status,
    bool? isOutgoing,
    bool? isMuted,
    bool? isSpeakerOn,
    int? durationSeconds,
    Map<String, dynamic>? sdpOffer,
    Map<String, dynamic>? sdpAnswer,
    String? endReason,
    DateTime? startedAt,
    DateTime? connectedAt,
    DateTime? endedAt,
  }) {
    return VoiceCallSession(
      callId: callId ?? this.callId,
      bookingId: bookingId ?? this.bookingId,
      callerId: callerId ?? this.callerId,
      callerName: callerName ?? this.callerName,
      callerRole: callerRole ?? this.callerRole,
      calleeId: calleeId ?? this.calleeId,
      calleeName: calleeName ?? this.calleeName,
      calleeRole: calleeRole ?? this.calleeRole,
      serviceName: serviceName ?? this.serviceName,
      status: status ?? this.status,
      isOutgoing: isOutgoing ?? this.isOutgoing,
      isMuted: isMuted ?? this.isMuted,
      isSpeakerOn: isSpeakerOn ?? this.isSpeakerOn,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      sdpOffer: sdpOffer ?? this.sdpOffer,
      sdpAnswer: sdpAnswer ?? this.sdpAnswer,
      endReason: endReason ?? this.endReason,
      startedAt: startedAt ?? this.startedAt,
      connectedAt: connectedAt ?? this.connectedAt,
      endedAt: endedAt ?? this.endedAt,
    );
  }

  factory VoiceCallSession.fromJson(
    Map<String, dynamic> json, {
    required bool isOutgoing,
  }) {
    final rawOffer = json['sdp_offer'];
    final rawAnswer = json['sdp_answer'];
    return VoiceCallSession(
      callId: (json['id'] ?? json['call_id'] ?? '').toString(),
      bookingId: (json['booking_id'] ?? '').toString(),
      callerId: (json['caller_id'] ?? '').toString(),
      callerName: (json['caller_name'] ?? 'ShramSetu Member').toString(),
      callerRole: CommunicationRole.fromDb(json['caller_role']?.toString()),
      calleeId: (json['callee_id'] ?? '').toString(),
      calleeName: (json['callee_name'] ?? 'ShramSetu Member').toString(),
      calleeRole: CommunicationRole.fromDb(json['callee_role']?.toString()),
      serviceName: (json['service_name'] ?? 'Cooperative Service').toString(),
      status: VoiceCallStatus.fromDb(json['status']?.toString()),
      isOutgoing: isOutgoing,
      durationSeconds: (json['duration_seconds'] as num?)?.toInt() ?? 0,
      sdpOffer: rawOffer is Map ? Map<String, dynamic>.from(rawOffer) : null,
      sdpAnswer: rawAnswer is Map ? Map<String, dynamic>.from(rawAnswer) : null,
      endReason: json['end_reason']?.toString(),
      startedAt: DateTime.tryParse(json['started_at']?.toString() ?? '') ?? DateTime.now(),
      connectedAt: DateTime.tryParse(json['connected_at']?.toString() ?? ''),
      endedAt: DateTime.tryParse(json['ended_at']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toSignalPayload() {
    return {
      'id': callId,
      'booking_id': bookingId,
      'caller_id': callerId,
      'caller_name': callerName,
      'caller_role': callerRole.dbValue,
      'callee_id': calleeId,
      'callee_name': calleeName,
      'callee_role': calleeRole.dbValue,
      'service_name': serviceName,
      'status': status.dbValue,
      if (sdpOffer != null) 'sdp_offer': sdpOffer,
      if (sdpAnswer != null) 'sdp_answer': sdpAnswer,
      if (endReason != null) 'end_reason': endReason,
      'duration_seconds': durationSeconds,
      'started_at': startedAt.toIso8601String(),
    };
  }
}
