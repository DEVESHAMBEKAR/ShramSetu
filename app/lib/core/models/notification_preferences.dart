import 'package:flutter/foundation.dart';

/// Canonical lifecycle stage keys synced with Supabase `notification_preferences.stages`
/// and the `send-lifecycle-notification` Edge Function.
class LifecycleStageKey {
  LifecycleStageKey._();

  static const String accountCreated = 'account_created';
  static const String approvalStages = 'approval_stages';
  static const String orderPlaced = 'order_placed';
  static const String workerDispatch = 'worker_dispatch';
  static const String bookingStages = 'booking_stages';
  static const String paymentUpdates = 'payment_updates';

  static const List<String> all = [
    accountCreated,
    approvalStages,
    orderPlaced,
    workerDispatch,
    bookingStages,
    paymentUpdates,
  ];
}

@immutable
class NotificationPreferences {
  final bool emailEnabled;
  final bool phoneSmsEnabled;
  final bool phonePushEnabled;
  final bool workerOverlayEnabled;
  final Map<String, bool> stages;

  const NotificationPreferences({
    this.emailEnabled = true,
    this.phoneSmsEnabled = true,
    this.phonePushEnabled = true,
    this.workerOverlayEnabled = true,
    Map<String, bool>? stages,
  }) : stages = stages ?? const {
          LifecycleStageKey.accountCreated: true,
          LifecycleStageKey.approvalStages: true,
          LifecycleStageKey.orderPlaced: true,
          LifecycleStageKey.workerDispatch: true,
          LifecycleStageKey.bookingStages: true,
          LifecycleStageKey.paymentUpdates: true,
        };

  factory NotificationPreferences.defaults() => const NotificationPreferences();

  bool isStageEnabled(String stageKey) => stages[stageKey] ?? true;

  factory NotificationPreferences.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return NotificationPreferences.defaults();
    final rawStages = json['stages'] is Map
        ? Map<String, dynamic>.from(json['stages'] as Map)
        : <String, dynamic>{};

    final mergedStages = <String, bool>{};
    for (final key in LifecycleStageKey.all) {
      mergedStages[key] = rawStages[key] != false;
    }

    return NotificationPreferences(
      emailEnabled: json['email_enabled'] != false,
      phoneSmsEnabled: json['phone_sms_enabled'] != false,
      phonePushEnabled: json['phone_push_enabled'] != false,
      workerOverlayEnabled: json['worker_overlay_enabled'] != false,
      stages: mergedStages,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'email_enabled': emailEnabled,
      'phone_sms_enabled': phoneSmsEnabled,
      'phone_push_enabled': phonePushEnabled,
      'worker_overlay_enabled': workerOverlayEnabled,
      'stages': {
        for (final key in LifecycleStageKey.all) key: stages[key] ?? true,
      },
    };
  }

  NotificationPreferences copyWith({
    bool? emailEnabled,
    bool? phoneSmsEnabled,
    bool? phonePushEnabled,
    bool? workerOverlayEnabled,
    Map<String, bool>? stages,
  }) {
    return NotificationPreferences(
      emailEnabled: emailEnabled ?? this.emailEnabled,
      phoneSmsEnabled: phoneSmsEnabled ?? this.phoneSmsEnabled,
      phonePushEnabled: phonePushEnabled ?? this.phonePushEnabled,
      workerOverlayEnabled: workerOverlayEnabled ?? this.workerOverlayEnabled,
      stages: stages ?? Map<String, bool>.from(this.stages),
    );
  }

  NotificationPreferences withStageToggle(String stageKey, bool enabled) {
    final nextStages = Map<String, bool>.from(stages);
    nextStages[stageKey] = enabled;
    return copyWith(stages: nextStages);
  }
}

@immutable
class NotificationDeliveryRecord {
  final String id;
  final String? recipientUserId;
  final String? recipientEmail;
  final String? recipientPhone;
  final String eventType;
  final String stageKey;
  final String channel; // EMAIL | SMS | PUSH | IN_APP
  final String status;
  final String provider;
  final String subject;
  final String message;
  final DateTime createdAt;

  const NotificationDeliveryRecord({
    required this.id,
    this.recipientUserId,
    this.recipientEmail,
    this.recipientPhone,
    required this.eventType,
    required this.stageKey,
    required this.channel,
    required this.status,
    required this.provider,
    required this.subject,
    required this.message,
    required this.createdAt,
  });

  factory NotificationDeliveryRecord.fromJson(Map<String, dynamic> json) {
    return NotificationDeliveryRecord(
      id: (json['id'] ?? '').toString(),
      recipientUserId: json['recipient_user_id']?.toString(),
      recipientEmail: json['recipient_email']?.toString(),
      recipientPhone: json['recipient_phone']?.toString(),
      eventType: (json['event_type'] ?? '').toString(),
      stageKey: (json['stage_key'] ?? '').toString(),
      channel: (json['channel'] ?? 'PUSH').toString(),
      status: (json['status'] ?? 'SENT').toString(),
      provider: (json['provider'] ?? 'shramsetu').toString(),
      subject: (json['subject'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}
