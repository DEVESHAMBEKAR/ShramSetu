import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../config/dependency_injection.dart';
import '../models/notification_preferences.dart';
import 'local_storage_service.dart';

/// Unified multi-channel lifecycle alert orchestrator for ShramSetu:
/// - Transactional Emails (via `send-lifecycle-notification` Edge Function / Brevo)
/// - Phone Message / SMS Alerts + Native Android Device Tray Notifications
/// - Per-user & per-stage notification preference management
class LifecycleNotificationService {
  LifecycleNotificationService._();
  static final LifecycleNotificationService instance = LifecycleNotificationService._();

  static const MethodChannel _deviceNotificationChannel = MethodChannel(
    'com.shramsetu/device_notifications',
  );

  final ValueNotifier<NotificationPreferences> preferencesNotifier =
      ValueNotifier<NotificationPreferences>(NotificationPreferences.defaults());

  final List<NotificationDeliveryRecord> _inMemoryLogs = <NotificationDeliveryRecord>[];
  final Set<String> _deliveredLocalEventIds = <String>{};
  RealtimeChannel? _realtimeNotifChannel;
  String? _listeningUserId;

  List<NotificationDeliveryRecord> get recentLocalLogs =>
      List<NotificationDeliveryRecord>.unmodifiable(_inMemoryLogs);

  void clearForTesting() {
    _inMemoryLogs.clear();
    _deliveredLocalEventIds.clear();
    preferencesNotifier.value = NotificationPreferences.defaults();
  }

  String _prefsCacheKey(String userId) => 'notif_prefs_$userId';
  String _welcomeClaimKey(String userId) => 'welcome_mail_claimed_$userId';

  /// Loads preferences from local cache first, then refreshes from Supabase RPC if online.
  Future<NotificationPreferences> getPreferences(String userId) async {
    NotificationPreferences resolved = NotificationPreferences.defaults();

    final cachedRaw = LocalStorageService.getString(_prefsCacheKey(userId));
    if (cachedRaw != null && cachedRaw.isNotEmpty) {
      try {
        resolved = NotificationPreferences.fromJson(
          jsonDecode(cachedRaw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    if (!AppConfig.useMockData) {
      try {
        final rpcRes = await AppConfig.supabaseClient.rpc(
          'get_notification_preferences',
          params: {'p_user_id': userId},
        );
        if (rpcRes is Map) {
          resolved = NotificationPreferences.fromJson(
            Map<String, dynamic>.from(rpcRes),
          );
          LocalStorageService.setString(
            _prefsCacheKey(userId),
            jsonEncode(resolved.toJson()),
          );
        }
      } catch (e) {
        debugPrint('[LifecycleNotif] getPreferences RPC fallback: $e');
      }
    }

    preferencesNotifier.value = resolved;
    return resolved;
  }

  /// Persists preferences locally AND in Supabase `public.users.notification_preferences`.
  Future<NotificationPreferences> updatePreferences(
    String userId,
    NotificationPreferences nextPrefs,
  ) async {
    preferencesNotifier.value = nextPrefs;
    LocalStorageService.setString(
      _prefsCacheKey(userId),
      jsonEncode(nextPrefs.toJson()),
    );

    if (!AppConfig.useMockData) {
      try {
        await AppConfig.supabaseClient.rpc(
          'update_notification_preferences',
          params: {
            'p_user_id': userId,
            'p_preferences': nextPrefs.toJson(),
          },
        );
      } catch (e) {
        debugPrint('[LifecycleNotif] updatePreferences RPC note: $e');
        try {
          await AppConfig.supabaseClient
              .from('users')
              .update({'notification_preferences': nextPrefs.toJson()})
              .eq('id', userId);
        } catch (_) {}
      }
    }
    return nextPrefs;
  }

  /// Triggers an immediate Android phone system-tray notification via native channel.
  /// Gracefully no-ops in unit tests / Web / Desktop where the Android channel isn't bound.
  Future<void> triggerPhoneSystemNotification({
    required String title,
    required String body,
    String? bookingId,
    String? channelId,
    String? eventId,
  }) async {
    if (kIsWeb) return;
    if (eventId != null && eventId.isNotEmpty && _deliveredLocalEventIds.contains(eventId)) {
      return;
    }
    if (eventId != null && eventId.isNotEmpty) {
      _deliveredLocalEventIds.add(eventId);
    }
    try {
      await _deviceNotificationChannel.invokeMethod<bool>('showPhoneNotification', {
        'title': title,
        'body': body,
        'bookingId': bookingId ?? '',
        'channelId': channelId ?? 'shramsetu_booking_updates',
      });
    } on MissingPluginException {
      // Safe fallback in unit tests or non-Android runtimes
    } catch (e) {
      debugPrint('[LifecycleNotif] Native phone notification note: $e');
    }
  }

  /// Subscribes to Supabase Realtime `public.notifications` INSERTs for [userId]
  /// so incoming lifecycle alerts pop as real Android system-tray notifications immediately.
  Future<void> startRealtimePhoneNotificationListener(String userId) async {
    if (AppConfig.useMockData || userId.trim().isEmpty) return;
    if (_listeningUserId == userId && _realtimeNotifChannel != null) return;

    await stopRealtimePhoneNotificationListener();
    _listeningUserId = userId;
    await getPreferences(userId);

    try {
      final channel = AppConfig.supabaseClient.channel('phone_notifs_$userId');
      channel
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'recipient_user_id',
              value: userId,
            ),
            callback: (payload) async {
              final rec = payload.newRecord;
              if (rec.isEmpty) return;
              final prefs = preferencesNotifier.value;
              final data = rec['data'] is Map
                  ? Map<String, dynamic>.from(rec['data'] as Map)
                  : <String, dynamic>{};
              final stageKey = data['stageKey']?.toString() ?? LifecycleStageKey.bookingStages;
              if (!prefs.isStageEnabled(stageKey) ||
                  (!prefs.phonePushEnabled && !prefs.phoneSmsEnabled)) {
                return;
              }
              final title = rec['title']?.toString() ?? 'ShramSetu Update';
              final body = rec['body']?.toString() ?? '';
              final bookingId = data['bookingId']?.toString() ?? data['booking_id']?.toString();
              final notifId = rec['id']?.toString();
              await triggerPhoneSystemNotification(
                title: title,
                body: body,
                bookingId: bookingId,
                eventId: notifId,
              );
            },
          )
          .subscribe();
      _realtimeNotifChannel = channel;
    } catch (e) {
      debugPrint('[LifecycleNotif] Realtime listener note: $e');
    }
  }

  Future<void> stopRealtimePhoneNotificationListener() async {
    try {
      if (_realtimeNotifChannel != null) {
        await AppConfig.supabaseClient.removeChannel(_realtimeNotifChannel!);
      }
    } catch (_) {}
    _realtimeNotifChannel = null;
    _listeningUserId = null;
  }

  /// Fetches recent Email / SMS / Push delivery audit logs for [userId].
  Future<List<NotificationDeliveryRecord>> getRecentDeliveryLogs(
    String userId, {
    int limit = 25,
  }) async {
    final localMatches = _inMemoryLogs
        .where((r) => r.recipientUserId == null || r.recipientUserId == userId)
        .take(limit)
        .toList();

    if (AppConfig.useMockData) {
      return localMatches;
    }

    try {
      final rows = await AppConfig.supabaseClient
          .from('notification_delivery_logs')
          .select()
          .eq('recipient_user_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);

      final dbList = (rows as List)
          .map((e) => NotificationDeliveryRecord.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (dbList.isNotEmpty) return dbList;
    } catch (e) {
      debugPrint('[LifecycleNotif] fetch delivery logs fallback: $e');
    }
    return localMatches;
  }

  void _recordSyntheticDelivery({
    required String? recipientUserId,
    required String? recipientEmail,
    required String? recipientPhone,
    required String eventType,
    required String stageKey,
    required String title,
    required String body,
    required NotificationPreferences prefs,
    bool force = false,
  }) {
    final now = DateTime.now();
    final stageOn = force || prefs.isStageEnabled(stageKey);
    if (!stageOn) return;

    if ((force || prefs.emailEnabled) &&
        recipientEmail != null &&
        recipientEmail.trim().isNotEmpty &&
        !recipientEmail.trim().endsWith('@shramsetu.local')) {
      _inMemoryLogs.insert(
        0,
        NotificationDeliveryRecord(
          id: 'log-email-${now.microsecondsSinceEpoch}',
          recipientUserId: recipientUserId,
          recipientEmail: recipientEmail.trim(),
          recipientPhone: recipientPhone,
          eventType: eventType,
          stageKey: stageKey,
          channel: 'EMAIL',
          status: 'SENT',
          provider: 'brevo_email',
          subject: 'ShramSetu • $title',
          message: body,
          createdAt: now,
        ),
      );
    }

    if ((force || prefs.phoneSmsEnabled) &&
        recipientPhone != null &&
        recipientPhone.trim().isNotEmpty) {
      _inMemoryLogs.insert(
        0,
        NotificationDeliveryRecord(
          id: 'log-sms-${now.microsecondsSinceEpoch}',
          recipientUserId: recipientUserId,
          recipientEmail: recipientEmail,
          recipientPhone: recipientPhone.trim(),
          eventType: eventType,
          stageKey: stageKey,
          channel: 'SMS',
          status: 'SENT',
          provider: 'shramsetu_phone_sms',
          subject: title,
          message: 'ShramSetu: $title — $body',
          createdAt: now,
        ),
      );
    }

    if ((force || prefs.phonePushEnabled) && recipientUserId != null) {
      _inMemoryLogs.insert(
        0,
        NotificationDeliveryRecord(
          id: 'log-push-${now.microsecondsSinceEpoch}',
          recipientUserId: recipientUserId,
          recipientEmail: recipientEmail,
          recipientPhone: recipientPhone,
          eventType: eventType,
          stageKey: stageKey,
          channel: 'PUSH',
          status: 'SENT',
          provider: 'fcm_and_device_tray',
          subject: title,
          message: body,
          createdAt: now,
        ),
      );
    }
  }

  /// Core dispatcher invoking `send-lifecycle-notification` Edge Function + local fallback.
  Future<void> dispatchLifecycleEvent({
    required String recipientUserId,
    required String eventType,
    required String stageKey,
    required String stageLabel,
    required String title,
    required String body,
    String? smsText,
    String? recipientEmail,
    String? recipientPhone,
    String? recipientName,
    List<Map<String, String>> details = const [],
    String? ctaNote,
    Map<String, dynamic> data = const {},
    bool triggerLocalPhoneTrayIfCurrentUser = false,
    bool force = false,
  }) async {
    NotificationPreferences currentPrefs = preferencesNotifier.value;
    if (recipientUserId.isNotEmpty) {
      final cachedRaw = LocalStorageService.getString(_prefsCacheKey(recipientUserId));
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        try {
          currentPrefs = NotificationPreferences.fromJson(
            jsonDecode(cachedRaw) as Map<String, dynamic>,
          );
        } catch (_) {}
      }
    }

    final isCurrentUser = _listeningUserId == recipientUserId ||
        LocalStorageService.getString('active_user_id') == recipientUserId ||
        LocalStorageService.getString('active_worker_id') == recipientUserId ||
        LocalStorageService.getString('active_customer_id') == recipientUserId;

    // 1. Always record for observability in mock/offline/test mode & send push to DI repo
    _recordSyntheticDelivery(
      recipientUserId: recipientUserId,
      recipientEmail: recipientEmail,
      recipientPhone: recipientPhone,
      eventType: eventType,
      stageKey: stageKey,
      title: title,
      body: body,
      prefs: currentPrefs,
      force: force,
    );

    if (AppConfig.useMockData) {
      if (currentPrefs.isStageEnabled(stageKey) &&
          (force || currentPrefs.phonePushEnabled) &&
          recipientUserId.isNotEmpty) {
        try {
          await DI.notificationRepo.sendPushNotification(
            recipientUserId: recipientUserId,
            type: eventType,
            title: title,
            body: body,
            data: {...data, 'stageKey': stageKey},
          );
        } catch (_) {}
      }
      if (triggerLocalPhoneTrayIfCurrentUser &&
          isCurrentUser &&
          (force || currentPrefs.phonePushEnabled || currentPrefs.phoneSmsEnabled)) {
        await triggerPhoneSystemNotification(
          title: title,
          body: body,
          bookingId: data['bookingId']?.toString(),
          eventId: '$eventType-$recipientUserId-${DateTime.now().millisecondsSinceEpoch ~/ 2000}',
        );
      }
      return;
    }

    // 2. Live Supabase Edge Function call (non-blocking resilient)
    try {
      await AppConfig.supabaseClient.functions.invoke(
        'send-lifecycle-notification',
        body: {
          'recipientUserId': recipientUserId,
          'eventType': eventType,
          'stageKey': stageKey,
          'stageLabel': stageLabel,
          'title': title,
          'body': body,
          if (smsText != null) 'smsText': smsText,
          if (recipientEmail != null && recipientEmail.isNotEmpty) 'recipientEmail': recipientEmail,
          if (recipientPhone != null && recipientPhone.isNotEmpty) 'recipientPhone': recipientPhone,
          if (recipientName != null && recipientName.isNotEmpty) 'recipientName': recipientName,
          'details': details,
          if (ctaNote != null) 'ctaNote': ctaNote,
          'data': data,
          'force': force,
        },
      );
    } catch (e) {
      debugPrint('[LifecycleNotif] Edge Function fallback for $eventType: $e');
      if (recipientUserId.isNotEmpty) {
        try {
          await DI.notificationRepo.sendPushNotification(
            recipientUserId: recipientUserId,
            type: eventType,
            title: title,
            body: body,
            data: {...data, 'stageKey': stageKey},
          );
        } catch (_) {}
      }
    }

    if (triggerLocalPhoneTrayIfCurrentUser &&
        isCurrentUser &&
        (force || currentPrefs.phonePushEnabled || currentPrefs.phoneSmsEnabled)) {
      await triggerPhoneSystemNotification(
        title: title,
        body: body,
        bookingId: data['bookingId']?.toString(),
      );
    }
  }

  /// Stage 1: Welcome email & phone notification upon Customer / Worker account creation.
  /// Idempotent per [userId] via `claim_welcome_email_dispatch` RPC + local claim flag.
  Future<void> notifyAccountCreated({
    required String userId,
    required String fullName,
    required String role,
    String? email,
    String? phone,
    String? federationName,
  }) async {
    if (userId.trim().isEmpty) return;
    if (LocalStorageService.getBool(_welcomeClaimKey(userId)) == true) return;

    if (!AppConfig.useMockData) {
      try {
        final claimed = await AppConfig.supabaseClient.rpc(
          'claim_welcome_email_dispatch',
          params: {'p_user_id': userId},
        );
        if (claimed == false) {
          LocalStorageService.setBool(_welcomeClaimKey(userId), true);
          return;
        }
      } catch (e) {
        debugPrint('[LifecycleNotif] claim_welcome_email_dispatch note: $e');
      }
    }
    LocalStorageService.setBool(_welcomeClaimKey(userId), true);

    final normalizedRole = role.toUpperCase() == 'WORKER' ? 'Worker Partner' : 'Customer';
    final title = 'Welcome to ShramSetu, $fullName!';
    final body = normalizedRole == 'Worker Partner'
        ? 'Your ShramSetu Worker Partner account is created${federationName != null && federationName.isNotEmpty ? ' under $federationName' : ''}. Complete KYC & trade verification to begin accepting jobs.'
        : 'Your ShramSetu Customer account is active. You can now book verified cooperative artisans with fixed tariffs & escrow protection.';

    await dispatchLifecycleEvent(
      recipientUserId: userId,
      eventType: 'account_created',
      stageKey: LifecycleStageKey.accountCreated,
      stageLabel: 'Account Created',
      title: title,
      body: body,
      recipientEmail: email,
      recipientPhone: phone,
      recipientName: fullName,
      details: [
        {'label': 'Account Role', 'value': normalizedRole},
        if (federationName != null && federationName.isNotEmpty)
          {'label': 'Cooperative', 'value': federationName},
        if (phone != null && phone.isNotEmpty) {'label': 'Mobile', 'value': phone},
      ],
      ctaNote: 'Manage your Email & Phone Notification preferences anytime under Profile Settings.',
      data: {'role': normalizedRole},
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }

  /// Stage 1B: Worker registration application submitted for approval.
  Future<void> notifyWorkerRegistrationSubmitted({
    required String workerId,
    required String workerName,
    required String trade,
    required String federationName,
    String? email,
    String? phone,
  }) async {
    await dispatchLifecycleEvent(
      recipientUserId: workerId,
      eventType: 'worker_registration_submitted',
      stageKey: LifecycleStageKey.accountCreated,
      stageLabel: 'Registration Submitted',
      title: 'Worker Application Received',
      body: 'Your ShramSetu artisan registration for $trade has been submitted to $federationName for admin review.',
      recipientEmail: email,
      recipientPhone: phone,
      recipientName: workerName,
      details: [
        {'label': 'Trade Category', 'value': trade},
        {'label': 'Federation', 'value': federationName},
        {'label': 'Current Stage', 'value': 'Pending Admin Approval'},
      ],
      ctaNote: 'We will notify you by Email and Phone at each KYC verification milestone.',
      data: {'workerId': workerId, 'stage': 'PENDING_VERIFICATION'},
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }

  /// Stage 2: Worker KYC / Profile / Bank / Insurance Approval Stage Transitions.
  Future<void> notifyWorkerApprovalStage({
    required String workerId,
    required String workerName,
    required String action,
    String? remarks,
    String? workerCode,
    String? email,
    String? phone,
  }) async {
    final normalized = action.toUpperCase();
    late String title;
    late String body;
    late String stageLabel;

    switch (normalized) {
      case 'START_REVIEW':
      case 'UNDER_REVIEW':
        stageLabel = 'Under Review';
        title = 'Application Under Admin Review';
        body = 'A cooperative administrator has started reviewing your identity, trade skills, and service areas.';
        break;
      case 'APPROVE':
      case 'APPROVED':
      case 'ACTIVE':
        stageLabel = 'Approved';
        title = 'Account Approved! Welcome Aboard';
        body = 'Congratulations $workerName! Your ShramSetu worker account is approved${workerCode != null && workerCode.isNotEmpty ? ' (Worker ID: $workerCode)' : ''}. You can now receive and accept live bookings.';
        break;
      case 'REQUEST_CHANGES':
      case 'CHANGES_REQUIRED':
        stageLabel = 'Changes Required';
        title = 'Action Needed on Verification';
        body = 'Administrator requested updates to your application.${remarks != null && remarks.isNotEmpty ? ' Remarks: $remarks' : ''}';
        break;
      case 'REJECT':
      case 'REJECTED':
        stageLabel = 'Application Rejected';
        title = 'Verification Application Update';
        body = 'Your worker verification could not be approved at this time.${remarks != null && remarks.isNotEmpty ? ' Reason: $remarks' : ''}';
        break;
      case 'SUSPEND':
      case 'SUSPENDED':
        stageLabel = 'Account Suspended';
        title = 'Worker Account Suspended';
        body = 'Your ShramSetu worker account has been suspended by the federation administrator.${remarks != null && remarks.isNotEmpty ? ' Reason: $remarks' : ''}';
        break;
      default:
        stageLabel = 'Verification Update';
        title = 'Verification Status Updated';
        body = 'Your verification status moved to $normalized.${remarks != null && remarks.isNotEmpty ? ' Note: $remarks' : ''}';
    }

    await dispatchLifecycleEvent(
      recipientUserId: workerId,
      eventType: 'worker_approval_stage',
      stageKey: LifecycleStageKey.approvalStages,
      stageLabel: stageLabel,
      title: title,
      body: body,
      recipientEmail: email,
      recipientPhone: phone,
      recipientName: workerName,
      details: [
        {'label': 'Approval Stage', 'value': stageLabel},
        if (workerCode != null && workerCode.isNotEmpty) {'label': 'Worker ID', 'value': workerCode},
        if (remarks != null && remarks.isNotEmpty) {'label': 'Admin Remarks', 'value': remarks},
      ],
      data: {'workerId': workerId, 'action': normalized},
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }

  /// Stage 2B: Generic Approval Alert (Bank Verification, Group Insurance, Identity, Skill/Area Tickets).
  Future<void> notifyApprovalEvent({
    required String recipientUserId,
    required String recipientName,
    required String stageLabel,
    required String title,
    required String body,
    String? email,
    String? phone,
    List<Map<String, String>> details = const [],
    Map<String, dynamic> data = const {},
  }) async {
    await dispatchLifecycleEvent(
      recipientUserId: recipientUserId,
      eventType: 'approval_update',
      stageKey: LifecycleStageKey.approvalStages,
      stageLabel: stageLabel,
      title: title,
      body: body,
      recipientEmail: email,
      recipientPhone: phone,
      recipientName: recipientName,
      details: details,
      data: data,
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }

  /// Stage 3: Order Placed — Notifies BOTH Customer (confirmation + OTP) and Worker (new job request).
  Future<void> notifyOrderPlaced({
    required String bookingId,
    required String customerId,
    required String customerName,
    String? customerEmail,
    String? customerPhone,
    required String workerId,
    required String workerName,
    String? workerEmail,
    String? workerPhone,
    required String serviceName,
    required String scheduledDate,
    required String scheduledTime,
    required double amount,
    String? otp,
    String? customerLocation,
  }) async {
    final shortId = bookingId.length > 8 ? bookingId.substring(0, 8).toUpperCase() : bookingId;

    // 1. Notify Customer (Order Placed Confirmation)
    await dispatchLifecycleEvent(
      recipientUserId: customerId,
      eventType: 'order_placed',
      stageKey: LifecycleStageKey.orderPlaced,
      stageLabel: 'Order Placed',
      title: 'Order Placed #$shortId',
      body: 'Your booking for $serviceName with $workerName on $scheduledDate ($scheduledTime) has been placed. Visit tariff: ₹${amount.toStringAsFixed(0)}.',
      recipientEmail: customerEmail,
      recipientPhone: customerPhone,
      recipientName: customerName,
      details: [
        {'label': 'Order ID', 'value': '#$shortId'},
        {'label': 'Service', 'value': serviceName},
        {'label': 'Assigned Worker', 'value': workerName},
        {'label': 'Schedule', 'value': '$scheduledDate • $scheduledTime'},
        if (otp != null && otp.isNotEmpty) {'label': 'Completion OTP', 'value': otp},
      ],
      ctaNote: 'We will email & ping your phone as soon as $workerName accepts and dispatches.',
      data: {'bookingId': bookingId, 'status': 'pending'},
      triggerLocalPhoneTrayIfCurrentUser: true,
    );

    // 2. Notify Worker (New Service Request / Order)
    await dispatchLifecycleEvent(
      recipientUserId: workerId,
      eventType: 'worker_new_order',
      stageKey: LifecycleStageKey.orderPlaced,
      stageLabel: 'New Job Request',
      title: 'New Booking Request: $serviceName',
      body: '$customerName requested $serviceName on $scheduledDate at $scheduledTime (Est. ₹${amount.toStringAsFixed(0)}). Open ShramSetu to accept.',
      recipientEmail: workerEmail,
      recipientPhone: workerPhone,
      recipientName: workerName,
      details: [
        {'label': 'Order ID', 'value': '#$shortId'},
        {'label': 'Customer', 'value': customerName},
        {'label': 'Service', 'value': serviceName},
        if (customerLocation != null && customerLocation.isNotEmpty)
          {'label': 'Location', 'value': customerLocation},
        {'label': 'Schedule', 'value': '$scheduledDate • $scheduledTime'},
      ],
      data: {'bookingId': bookingId, 'status': 'pending'},
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }

  /// Stage 4: Worker Dispatch & Each Booking Stage (`accepted`, `onTheWay`, `arrived`, `inProgress`, `completed`, `cancelled`, `rejected`, `rescheduled`).
  Future<void> notifyBookingStageChanged({
    required String bookingId,
    required String statusKey,
    required String serviceName,
    required String customerId,
    String? customerName,
    String? customerEmail,
    String? customerPhone,
    required String workerId,
    String? workerName,
    String? workerEmail,
    String? workerPhone,
    double? amount,
    String? note,
  }) async {
    final normalized = statusKey.toLowerCase();
    final shortId = bookingId.length > 8 ? bookingId.substring(0, 8).toUpperCase() : bookingId;
    final artisan = (workerName != null && workerName.isNotEmpty) ? workerName : 'Your ShramSetu Partner';

    String stageKey = LifecycleStageKey.bookingStages;
    String stageLabel = 'Booking Update';
    String custTitle = 'Booking Update #$shortId';
    String custBody = 'Your booking status for $serviceName is now $statusKey.';
    String? workerTitle;
    String? workerBody;

    switch (normalized) {
      case 'accepted':
        stageLabel = 'Order Accepted';
        custTitle = 'Booking Confirmed #$shortId';
        custBody = '$artisan accepted your $serviceName booking. Dispatch notification coming soon.';
        workerTitle = 'Active Order Started #$shortId';
        workerBody = 'You accepted $serviceName. Live delivery-partner overlay & GPS tracking are ready.';
        break;
      case 'on_the_way':
      case 'ontheway':
      case 'dispatched':
        stageKey = LifecycleStageKey.workerDispatch;
        stageLabel = 'Worker Dispatched';
        custTitle = '$artisan is On The Way!';
        custBody = '$artisan has been dispatched for $serviceName and is heading to your location with live tracking active.';
        workerTitle = 'Dispatch Active #$shortId';
        workerBody = 'You are marked On The Way for $serviceName. Tap to view navigation & customer contact.';
        break;
      case 'arrived':
        stageLabel = 'Partner Arrived';
        custTitle = 'Partner Arrived #$shortId';
        custBody = '$artisan has arrived at your service location for $serviceName.';
        workerTitle = 'Arrived at Site #$shortId';
        workerBody = 'Marked arrived for $serviceName. Start work when ready.';
        break;
      case 'in_progress':
      case 'inprogress':
        stageLabel = 'Work In Progress';
        custTitle = 'Work In Progress #$shortId';
        custBody = '$artisan has started work on $serviceName. Share your 4-digit completion OTP only after inspection.';
        workerTitle = 'Work In Progress #$shortId';
        workerBody = 'Active job timer started for $serviceName. Verify completion OTP on finish.';
        break;
      case 'completed':
        stageKey = LifecycleStageKey.bookingStages;
        stageLabel = 'Completed';
        custTitle = 'Service Completed #$shortId';
        custBody = 'Your $serviceName service is complete. Escrow payment is verified and receipt updated.';
        workerTitle = 'Job Completed #$shortId';
        workerBody = 'Great work! $serviceName (#$shortId) is marked completed${amount != null ? ' (₹${amount.toStringAsFixed(0)})' : ''}.';
        break;
      case 'cancelled':
      case 'rejected':
        stageLabel = normalized == 'rejected' ? 'Declined' : 'Cancelled';
        custTitle = 'Booking $stageLabel #$shortId';
        custBody = 'Your $serviceName booking (#$shortId) was $stageLabel.${note != null && note.isNotEmpty ? ' Note: $note' : ''}';
        workerTitle = 'Order $stageLabel #$shortId';
        workerBody = '$serviceName booking (#$shortId) was $stageLabel.${note != null && note.isNotEmpty ? ' $note' : ''}';
        break;
      case 'rescheduled':
        stageLabel = 'Rescheduled';
        custTitle = 'Booking Rescheduled #$shortId';
        custBody = 'Your $serviceName booking schedule was updated.${note != null && note.isNotEmpty ? ' $note' : ''}';
        workerTitle = 'Booking Rescheduled #$shortId';
        workerBody = 'Customer updated schedule for $serviceName.${note != null && note.isNotEmpty ? ' $note' : ''}';
        break;
    }

    final isDispatch = normalized == 'on_the_way' || normalized == 'ontheway' || normalized == 'dispatched';
    final eventSuffix = (normalized == 'inprogress' || normalized == 'in_progress') ? 'in_progress' : normalized;

    if (customerId.isNotEmpty) {
      await dispatchLifecycleEvent(
        recipientUserId: customerId,
        eventType: isDispatch ? 'worker_dispatched' : 'booking_stage_$eventSuffix',
        stageKey: stageKey,
        stageLabel: stageLabel,
        title: custTitle,
        body: custBody,
        recipientEmail: customerEmail,
        recipientPhone: customerPhone,
        recipientName: customerName,
        details: [
          {'label': 'Order ID', 'value': '#$shortId'},
          {'label': 'Service', 'value': serviceName},
          {'label': 'Partner', 'value': artisan},
          {'label': 'Stage', 'value': stageLabel},
        ],
        data: {'bookingId': bookingId, 'status': statusKey},
        triggerLocalPhoneTrayIfCurrentUser: true,
      );
    }

    if (workerId.isNotEmpty && workerTitle != null && workerBody != null) {
      await dispatchLifecycleEvent(
        recipientUserId: workerId,
        eventType: 'worker_booking_stage_$eventSuffix',
        stageKey: stageKey,
        stageLabel: stageLabel,
        title: workerTitle,
        body: workerBody,
        recipientEmail: workerEmail,
        recipientPhone: workerPhone,
        recipientName: workerName,
        details: [
          {'label': 'Order ID', 'value': '#$shortId'},
          {'label': 'Service', 'value': serviceName},
          if (customerName != null && customerName.isNotEmpty)
            {'label': 'Customer', 'value': customerName},
          {'label': 'Stage', 'value': stageLabel},
        ],
        data: {'bookingId': bookingId, 'status': statusKey},
        triggerLocalPhoneTrayIfCurrentUser: true,
      );
    }
  }

  /// Trigger a test Email + Phone notification directly from Settings UI.
  Future<void> sendTestNotification({
    required String userId,
    required String fullName,
    String? email,
    String? phone,
  }) async {
    await dispatchLifecycleEvent(
      recipientUserId: userId,
      eventType: 'test_notification',
      stageKey: LifecycleStageKey.bookingStages,
      stageLabel: 'Test Alert',
      title: 'ShramSetu Test Email & Phone Alert',
      body: 'Your ShramSetu multi-channel Email and Phone Notification alerts are active and working properly.',
      recipientEmail: email,
      recipientPhone: phone,
      recipientName: fullName,
      details: [
        {'label': 'Status', 'value': 'Verified Active'},
        if (email != null && email.isNotEmpty) {'label': 'Email', 'value': email},
        if (phone != null && phone.isNotEmpty) {'label': 'Phone', 'value': phone},
      ],
      force: false,
      triggerLocalPhoneTrayIfCurrentUser: true,
    );
  }
}
