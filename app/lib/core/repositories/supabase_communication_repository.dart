import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/dependency_injection.dart';
import '../models/communication_models.dart';
import '../services/local_storage_service.dart';
import 'i_communication_repository.dart';

/// Supabase-backed real-time communication repository supporting Customers (users),
/// Workers / Riders, and Cooperative Admins.
///
/// Combines:
/// 1. Persistent storage in `public.booking_messages` (when migration 035 is applied).
/// 2. Instant cross-device Realtime Broadcast + Postgres Changes on `booking_chat:<bookingId>`.
/// 3. LocalStorage cache so messages stay available across refreshes even offline.
/// 4. Non-blocking push notifications via [DI.notificationRepo].
class SupabaseCommunicationRepository implements ICommunicationRepository {
  final SupabaseClient _client;
  final Map<String, List<BookingChatMessage>> _cache = {};
  final Map<String, StreamController<List<BookingChatMessage>>> _controllers = {};
  final Map<String, RealtimeChannel> _channels = {};
  final Random _rng = Random();

  SupabaseCommunicationRepository(this._client);

  static String _storageKey(String bookingId) => 'booking_chat_history_v1_$bookingId';

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  String _generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  StreamController<List<BookingChatMessage>> _controllerFor(String bookingId) {
    return _controllers.putIfAbsent(
      bookingId,
      () => StreamController<List<BookingChatMessage>>.broadcast(),
    );
  }

  List<BookingChatMessage> _readLocalCache(String bookingId) {
    final inMem = _cache[bookingId];
    if (inMem != null && inMem.isNotEmpty) {
      return List<BookingChatMessage>.from(inMem);
    }
    final raw = LocalStorageService.getString(_storageKey(bookingId));
    if (raw == null || raw.isEmpty) return <BookingChatMessage>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final parsed = decoded
            .whereType<Map>()
            .map((e) => BookingChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .where((m) => m.message.isNotEmpty)
            .toList();
        parsed.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        _cache[bookingId] = parsed;
        return List<BookingChatMessage>.from(parsed);
      }
    } catch (_) {}
    return <BookingChatMessage>[];
  }

  void _saveLocalCache(String bookingId, List<BookingChatMessage> messages) {
    final sorted = List<BookingChatMessage>.from(messages)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    _cache[bookingId] = sorted;
    try {
      LocalStorageService.setString(
        _storageKey(bookingId),
        jsonEncode(sorted.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
    final ctrl = _controllers[bookingId];
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.add(List<BookingChatMessage>.unmodifiable(sorted));
    }
  }

  List<BookingChatMessage> _mergeMessages(
    List<BookingChatMessage> existing,
    List<BookingChatMessage> incoming,
  ) {
    final byId = <String, BookingChatMessage>{};
    for (final m in existing) {
      byId[m.id] = m;
    }
    for (final m in incoming) {
      final prev = byId[m.id];
      if (prev == null) {
        byId[m.id] = m;
      } else {
        byId[m.id] = prev.copyWith(
          isRead: prev.isRead || m.isRead,
          message: m.message.isNotEmpty ? m.message : prev.message,
        );
      }
    }
    final merged = byId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return merged;
  }

  void _upsertSingleMessage(String bookingId, BookingChatMessage msg) {
    final current = _readLocalCache(bookingId);
    final merged = _mergeMessages(current, [msg]);
    _saveLocalCache(bookingId, merged);
  }

  Future<RealtimeChannel> _ensureChannel(String bookingId) async {
    final existing = _channels[bookingId];
    if (existing != null) return existing;

    final channel = _client.channel('booking_chat:$bookingId');
    channel
        .onBroadcast(
          event: 'booking_message',
          callback: (payload) {
            try {
              final data = payload['payload'] is Map
                  ? Map<String, dynamic>.from(payload['payload'] as Map)
                  : Map<String, dynamic>.from(payload);
              final msg = BookingChatMessage.fromJson(data);
              if (msg.bookingId == bookingId && msg.message.isNotEmpty) {
                _upsertSingleMessage(bookingId, msg);
              }
            } catch (e) {
              debugPrint('[CommunicationRepo] Broadcast decode error: $e');
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'booking_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'booking_id',
            value: bookingId,
          ),
          callback: (payload) {
            try {
              final record = Map<String, dynamic>.from(payload.newRecord);
              final msg = BookingChatMessage.fromJson(record);
              if (msg.message.isNotEmpty) {
                _upsertSingleMessage(bookingId, msg);
              }
            } catch (_) {}
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'booking_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'booking_id',
            value: bookingId,
          ),
          callback: (payload) {
            try {
              final record = Map<String, dynamic>.from(payload.newRecord);
              final msg = BookingChatMessage.fromJson(record);
              if (msg.message.isNotEmpty) {
                _upsertSingleMessage(bookingId, msg);
              }
            } catch (_) {}
          },
        );

    try {
      channel.subscribe();
    } catch (e) {
      debugPrint('[CommunicationRepo] Realtime subscribe error: $e');
    }

    _channels[bookingId] = channel;
    return channel;
  }

  @override
  Future<List<BookingChatMessage>> getMessages(String bookingId) async {
    final local = _readLocalCache(bookingId);
    try {
      final rows = await _client
          .from('booking_messages')
          .select()
          .eq('booking_id', bookingId)
          .order('created_at', ascending: true);

      final dbMessages = (rows as List)
          .whereType<Map>()
          .map((e) => BookingChatMessage.fromJson(Map<String, dynamic>.from(e)))
          .where((m) => m.message.isNotEmpty)
          .toList();

      final merged = _mergeMessages(local, dbMessages);
      _saveLocalCache(bookingId, merged);
      return List<BookingChatMessage>.unmodifiable(merged);
    } catch (e) {
      debugPrint('[CommunicationRepo] DB fetch fallback to cache for $bookingId: $e');
      return List<BookingChatMessage>.unmodifiable(local);
    }
  }

  @override
  Stream<List<BookingChatMessage>> watchMessages(String bookingId) async* {
    unawaited(_ensureChannel(bookingId));
    yield _readLocalCache(bookingId);
    final refreshed = await getMessages(bookingId);
    yield refreshed;
    yield* _controllerFor(bookingId).stream;
  }

  @override
  Future<BookingChatMessage> sendMessage({
    required String bookingId,
    required String senderId,
    required String senderName,
    required CommunicationRole senderRole,
    String? recipientId,
    CommunicationRole? recipientRole,
    required String message,
    CommunicationMessageType messageType = CommunicationMessageType.text,
  }) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Message text cannot be empty');
    }

    final cleanSenderId = _uuidRegex.hasMatch(senderId) ? senderId : _generateUuidV4();
    final cleanRecipientId = (recipientId != null && _uuidRegex.hasMatch(recipientId))
        ? recipientId
        : null;
    final resolvedName = senderName.trim().isEmpty
        ? senderRole.displayLabel
        : senderName.trim();

    final chatMessage = BookingChatMessage(
      id: _generateUuidV4(),
      bookingId: bookingId,
      senderId: cleanSenderId,
      senderName: resolvedName,
      senderRole: senderRole,
      recipientId: cleanRecipientId,
      recipientRole: recipientRole,
      message: trimmed,
      messageType: messageType,
      isRead: false,
      createdAt: DateTime.now().toUtc(),
    );

    _upsertSingleMessage(bookingId, chatMessage);

    // 1. Persist to Postgres if table exists
    try {
      await _client.from('booking_messages').insert(chatMessage.toJson());
    } catch (e) {
      debugPrint('[CommunicationRepo] DB insert skipped/queued locally: $e');
    }

    // 2. Broadcast immediately across connected participants (Customer, Rider, Admin)
    try {
      final channel = await _ensureChannel(bookingId);
      await channel.sendBroadcastMessage(
        event: 'booking_message',
        payload: chatMessage.toJson(),
      );
    } catch (e) {
      debugPrint('[CommunicationRepo] Broadcast send failed: $e');
    }

    // 3. Fire push notification for recipient if available and not a call log
    if (cleanRecipientId != null && messageType != CommunicationMessageType.callLog) {
      unawaited(_notifyRecipient(
        recipientUserId: cleanRecipientId,
        bookingId: bookingId,
        senderName: resolvedName,
        senderRole: senderRole,
        message: trimmed,
      ));
    }

    return chatMessage;
  }

  Future<void> _notifyRecipient({
    required String recipientUserId,
    required String bookingId,
    required String senderName,
    required CommunicationRole senderRole,
    required String message,
  }) async {
    try {
      final preview = message.length > 90 ? '${message.substring(0, 87)}...' : message;
      await DI.notificationRepo.sendPushNotification(
        recipientUserId: recipientUserId,
        type: 'BOOKING_MESSAGE',
        title: 'Message from $senderName (${senderRole.displayLabel})',
        body: preview,
        data: {
          'booking_id': bookingId,
          'sender_role': senderRole.dbValue,
        },
      );
    } catch (_) {}
  }

  @override
  Future<BookingChatMessage> logCallInitiated({
    required String bookingId,
    required String callerId,
    required String callerName,
    required CommunicationRole callerRole,
    required String calleeName,
    required String phoneNumber,
    String? calleeId,
    CommunicationRole? calleeRole,
  }) {
    final displayCaller = callerName.trim().isEmpty
        ? callerRole.displayLabel
        : callerName.trim();
    return sendMessage(
      bookingId: bookingId,
      senderId: callerId,
      senderName: displayCaller,
      senderRole: callerRole,
      recipientId: calleeId,
      recipientRole: calleeRole,
      message: '$displayCaller initiated call to $calleeName ($phoneNumber)',
      messageType: CommunicationMessageType.callLog,
    );
  }

  @override
  Future<void> markThreadAsRead({
    required String bookingId,
    required CommunicationRole viewerRole,
  }) async {
    final current = _readLocalCache(bookingId);
    var changed = false;
    final updated = current.map((msg) {
      if (!msg.isRead && msg.senderRole != viewerRole) {
        changed = true;
        return msg.copyWith(isRead: true);
      }
      return msg;
    }).toList();

    if (changed) {
      _saveLocalCache(bookingId, updated);
    }

    try {
      await _client
          .from('booking_messages')
          .update({'is_read': true})
          .eq('booking_id', bookingId)
          .neq('sender_role', viewerRole.dbValue)
          .eq('is_read', false);
    } catch (_) {}
  }
}
