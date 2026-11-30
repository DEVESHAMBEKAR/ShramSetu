import '../models/communication_models.dart';

/// Contract for real-time in-app messaging and call coordination per booking
/// across Customers (users), Workers / Riders, and Cooperative Admins.
abstract class ICommunicationRepository {
  /// Returns persisted message history for [bookingId], sorted chronologically.
  Future<List<BookingChatMessage>> getMessages(String bookingId);

  /// Streams live chronological updates for [bookingId] (history + real-time arrivals).
  Stream<List<BookingChatMessage>> watchMessages(String bookingId);

  /// Sends a message in [bookingId], persists it, broadcasts it in real time,
  /// and notifies the recipient when [recipientId] is supplied.
  Future<BookingChatMessage> sendMessage({
    required String bookingId,
    required String senderId,
    required String senderName,
    required CommunicationRole senderRole,
    String? recipientId,
    CommunicationRole? recipientRole,
    required String message,
    CommunicationMessageType messageType = CommunicationMessageType.text,
  });

  /// Logs a call attempt into the booking communication timeline.
  Future<BookingChatMessage> logCallInitiated({
    required String bookingId,
    required String callerId,
    required String callerName,
    required CommunicationRole callerRole,
    required String calleeName,
    required String phoneNumber,
    String? calleeId,
    CommunicationRole? calleeRole,
  });

  /// Marks incoming messages sent by other roles in [bookingId] as read by [viewerRole].
  Future<void> markThreadAsRead({
    required String bookingId,
    required CommunicationRole viewerRole,
  });
}
