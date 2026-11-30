/// Role of a participant in an order/booking communication thread.
enum CommunicationRole {
  customer,
  worker,
  admin;

  String get dbValue {
    switch (this) {
      case CommunicationRole.customer:
        return 'CUSTOMER';
      case CommunicationRole.worker:
        return 'WORKER';
      case CommunicationRole.admin:
        return 'ADMIN';
    }
  }

  String get displayLabel {
    switch (this) {
      case CommunicationRole.customer:
        return 'Customer';
      case CommunicationRole.worker:
        return 'Rider / Artisan';
      case CommunicationRole.admin:
        return 'Federation Support';
    }
  }

  static CommunicationRole fromDb(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'WORKER':
      case 'RIDER':
      case 'ARTISAN':
        return CommunicationRole.worker;
      case 'ADMIN':
      case 'SUPER_ADMIN':
      case 'FEDERATION_ADMIN':
      case 'SUPPORT':
        return CommunicationRole.admin;
      case 'CUSTOMER':
      case 'USER':
      default:
        return CommunicationRole.customer;
    }
  }
}

/// Kind of communication event inside a booking thread.
enum CommunicationMessageType {
  text,
  quickPreset,
  callLog;

  String get dbValue {
    switch (this) {
      case CommunicationMessageType.text:
        return 'TEXT';
      case CommunicationMessageType.quickPreset:
        return 'QUICK_PRESET';
      case CommunicationMessageType.callLog:
        return 'CALL_LOG';
    }
  }

  static CommunicationMessageType fromDb(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'QUICK_PRESET':
        return CommunicationMessageType.quickPreset;
      case 'CALL_LOG':
        return CommunicationMessageType.callLog;
      case 'TEXT':
      default:
        return CommunicationMessageType.text;
    }
  }
}

/// Single persisted and real-time synced message or call log item in a booking thread.
class BookingChatMessage {
  final String id;
  final String bookingId;
  final String senderId;
  final String senderName;
  final CommunicationRole senderRole;
  final String? recipientId;
  final CommunicationRole? recipientRole;
  final String message;
  final CommunicationMessageType messageType;
  final bool isRead;
  final DateTime createdAt;

  const BookingChatMessage({
    required this.id,
    required this.bookingId,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    this.recipientId,
    this.recipientRole,
    required this.message,
    this.messageType = CommunicationMessageType.text,
    this.isRead = false,
    required this.createdAt,
  });

  BookingChatMessage copyWith({
    String? id,
    String? bookingId,
    String? senderId,
    String? senderName,
    CommunicationRole? senderRole,
    String? recipientId,
    CommunicationRole? recipientRole,
    String? message,
    CommunicationMessageType? messageType,
    bool? isRead,
    DateTime? createdAt,
  }) {
    return BookingChatMessage(
      id: id ?? this.id,
      bookingId: bookingId ?? this.bookingId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderRole: senderRole ?? this.senderRole,
      recipientId: recipientId ?? this.recipientId,
      recipientRole: recipientRole ?? this.recipientRole,
      message: message ?? this.message,
      messageType: messageType ?? this.messageType,
      isRead: isRead ?? this.isRead,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'booking_id': bookingId,
      'sender_id': senderId,
      'sender_name': senderName,
      'sender_role': senderRole.dbValue,
      if (recipientId != null && recipientId!.isNotEmpty) 'recipient_id': recipientId,
      if (recipientRole != null) 'recipient_role': recipientRole!.dbValue,
      'message': message,
      'message_type': messageType.dbValue,
      'is_read': isRead,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory BookingChatMessage.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created_at']?.toString();
    final parsedDate = (createdRaw != null ? DateTime.tryParse(createdRaw) : null) ??
        DateTime.now().toUtc();

    return BookingChatMessage(
      id: json['id']?.toString() ?? 'msg_${parsedDate.microsecondsSinceEpoch}',
      bookingId: json['booking_id']?.toString() ?? '',
      senderId: json['sender_id']?.toString() ?? '',
      senderName: (json['sender_name']?.toString().trim().isNotEmpty == true)
          ? json['sender_name'].toString().trim()
          : 'ShramSetu Member',
      senderRole: CommunicationRole.fromDb(json['sender_role']?.toString()),
      recipientId: json['recipient_id']?.toString(),
      recipientRole: json['recipient_role'] != null
          ? CommunicationRole.fromDb(json['recipient_role']?.toString())
          : null,
      message: json['message']?.toString() ?? '',
      messageType: CommunicationMessageType.fromDb(json['message_type']?.toString()),
      isRead: json['is_read'] == true,
      createdAt: parsedDate,
    );
  }
}

/// Quick-reply preset prompt tailored by caller role (Customer, Worker/Rider, Admin).
class QuickMessagePreset {
  final String label;
  final String messageText;

  const QuickMessagePreset({
    required this.label,
    required this.messageText,
  });

  static List<QuickMessagePreset> forRole(CommunicationRole role) {
    switch (role) {
      case CommunicationRole.worker:
        return const [
          QuickMessagePreset(
            label: 'On my way',
            messageText: 'I have started my journey and am on the way to your location.',
          ),
          QuickMessagePreset(
            label: 'Reached gate',
            messageText: 'I have arrived near your building gate. Please confirm entry.',
          ),
          QuickMessagePreset(
            label: 'Share landmark',
            messageText: 'Could you please share the nearest landmark or flat number?',
          ),
          QuickMessagePreset(
            label: 'Running 5 min late',
            messageText: 'In mild traffic right now — I will reach within 5-10 minutes.',
          ),
        ];
      case CommunicationRole.admin:
        return const [
          QuickMessagePreset(
            label: 'Checking dispatch',
            messageText: 'Federation Desk is checking your active dispatch status.',
          ),
          QuickMessagePreset(
            label: 'Share OTP safely',
            messageText: 'Reminder: Share your completion OTP only after inspection is done.',
          ),
          QuickMessagePreset(
            label: 'Need assistance?',
            messageText: 'Support officer here — let us know if you need help coordinating.',
          ),
        ];
      case CommunicationRole.customer:
        return const [
          QuickMessagePreset(
            label: 'Share live ETA',
            messageText: 'Hi! Could you share your estimated arrival time?',
          ),
          QuickMessagePreset(
            label: 'Gate is open',
            messageText: 'Main gate is open — please call once you reach the entrance.',
          ),
          QuickMessagePreset(
            label: 'I am at home',
            messageText: 'I am available at the service address right now.',
          ),
          QuickMessagePreset(
            label: 'Call on arrival',
            messageText: 'Please give a ring when you arrive outside the building.',
          ),
        ];
    }
  }
}
