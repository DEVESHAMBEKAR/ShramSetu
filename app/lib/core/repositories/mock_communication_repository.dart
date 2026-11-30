import 'dart:async';
import 'dart:math';
import '../models/communication_models.dart';
import 'i_communication_repository.dart';

/// In-memory mock implementation of [ICommunicationRepository] for local development and tests.
class MockCommunicationRepository implements ICommunicationRepository {
  final Map<String, List<BookingChatMessage>> _threads = {};
  final Map<String, StreamController<List<BookingChatMessage>>> _controllers = {};
  final Random _rng = Random();

  String _nextId() {
    final ts = DateTime.now().microsecondsSinceEpoch;
    final rand = _rng.nextInt(99999);
    return 'mock_msg_${ts}_$rand';
  }

  StreamController<List<BookingChatMessage>> _controllerFor(String bookingId) {
    return _controllers.putIfAbsent(
      bookingId,
      () => StreamController<List<BookingChatMessage>>.broadcast(),
    );
  }

  List<BookingChatMessage> _sortedCopy(String bookingId) {
    final list = List<BookingChatMessage>.from(_threads[bookingId] ?? const []);
    list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return List.unmodifiable(list);
  }

  void _emit(String bookingId) {
    final ctrl = _controllers[bookingId];
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.add(_sortedCopy(bookingId));
    }
  }

  @override
  Future<List<BookingChatMessage>> getMessages(String bookingId) async {
    return _sortedCopy(bookingId);
  }

  @override
  Stream<List<BookingChatMessage>> watchMessages(String bookingId) async* {
    yield _sortedCopy(bookingId);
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

    final item = BookingChatMessage(
      id: _nextId(),
      bookingId: bookingId,
      senderId: senderId,
      senderName: senderName.trim().isEmpty ? senderRole.displayLabel : senderName.trim(),
      senderRole: senderRole,
      recipientId: recipientId,
      recipientRole: recipientRole,
      message: trimmed,
      messageType: messageType,
      isRead: false,
      createdAt: DateTime.now().toUtc(),
    );

    final bucket = _threads.putIfAbsent(bookingId, () => <BookingChatMessage>[]);
    bucket.add(item);
    _emit(bookingId);
    return item;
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
    final displayCaller = callerName.trim().isEmpty ? callerRole.displayLabel : callerName.trim();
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
    final bucket = _threads[bookingId];
    if (bucket == null || bucket.isEmpty) return;

    var changed = false;
    for (var i = 0; i < bucket.length; i++) {
      final msg = bucket[i];
      if (!msg.isRead && msg.senderRole != viewerRole) {
        bucket[i] = msg.copyWith(isRead: true);
        changed = true;
      }
    }
    if (changed) _emit(bookingId);
  }
}
