import '../config/dependency_injection.dart';
import '../models/communication_models.dart';
import '../repositories/i_communication_repository.dart';
import 'local_storage_service.dart';

/// Application service orchestrating per-booking communication across
/// Customers (users), Workers / Riders, and Cooperative Admins.
class CommunicationService {
  CommunicationService._();
  static final CommunicationService instance = CommunicationService._();

  ICommunicationRepository get _repo => DI.communicationRepo;

  /// Resolves the best active sender ID for [role] without forcing UI widgets
  /// to inspect auth/storage directly.
  Future<String> resolveSenderId({
    String? explicitSenderId,
    required CommunicationRole role,
  }) async {
    if (explicitSenderId != null && explicitSenderId.trim().isNotEmpty) {
      return explicitSenderId.trim();
    }
    try {
      final user = await DI.authRepo.getCurrentUser();
      if (user != null && user.id.trim().isNotEmpty) {
        return user.id.trim();
      }
    } catch (_) {}

    final storedKey = switch (role) {
      CommunicationRole.worker => LocalStorageService.getString('active_worker_id') ??
          LocalStorageService.getString('worker_user_id'),
      CommunicationRole.admin => LocalStorageService.getString('active_admin_id'),
      CommunicationRole.customer => LocalStorageService.getString('active_customer_id') ??
          LocalStorageService.getString('active_user_id'),
    };
    if (storedKey != null && storedKey.trim().isNotEmpty) {
      return storedKey.trim();
    }
    return 'local_${role.dbValue.toLowerCase()}';
  }

  Stream<List<BookingChatMessage>> watchBookingThread(String bookingId) {
    return _repo.watchMessages(bookingId);
  }

  Future<List<BookingChatMessage>> loadBookingThread(String bookingId) {
    return _repo.getMessages(bookingId);
  }

  Future<BookingChatMessage> sendTextMessage({
    required String bookingId,
    String? senderId,
    required String senderName,
    required CommunicationRole senderRole,
    String? recipientId,
    CommunicationRole? recipientRole,
    required String message,
    CommunicationMessageType messageType = CommunicationMessageType.text,
  }) async {
    final resolvedSenderId = await resolveSenderId(
      explicitSenderId: senderId,
      role: senderRole,
    );
    return _repo.sendMessage(
      bookingId: bookingId,
      senderId: resolvedSenderId,
      senderName: senderName,
      senderRole: senderRole,
      recipientId: recipientId,
      recipientRole: recipientRole,
      message: message,
      messageType: messageType,
    );
  }

  Future<BookingChatMessage> recordCallInitiated({
    required String bookingId,
    String? callerId,
    required String callerName,
    required CommunicationRole callerRole,
    required String calleeName,
    required String phoneNumber,
    String? calleeId,
    CommunicationRole? calleeRole,
  }) async {
    final resolvedCallerId = await resolveSenderId(
      explicitSenderId: callerId,
      role: callerRole,
    );
    return _repo.logCallInitiated(
      bookingId: bookingId,
      callerId: resolvedCallerId,
      callerName: callerName,
      callerRole: callerRole,
      calleeName: calleeName,
      phoneNumber: phoneNumber,
      calleeId: calleeId,
      calleeRole: calleeRole,
    );
  }

  Future<void> markRead({
    required String bookingId,
    required CommunicationRole viewerRole,
  }) {
    return _repo.markThreadAsRead(
      bookingId: bookingId,
      viewerRole: viewerRole,
    );
  }
}
