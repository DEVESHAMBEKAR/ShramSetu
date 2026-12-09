import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/models/booking_status.dart';
import '../../core/models/communication_models.dart';
import '../../core/models/voice_call_models.dart';
import '../../core/services/communication_service.dart';
import '../../core/services/in_app_voice_call_service.dart';
import '../../core/utils/order_id_formatter.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_typography.dart';

/// Shared real-time communication sheet & call dialog used consistently by
/// Customers ("users"), Workers / Riders, and Cooperative Admins per booking.
class BookingCommunicationSheet extends StatefulWidget {
  final String bookingId;
  final CommunicationRole currentUserRole;
  final String currentUserName;
  final String? currentUserId;
  final String counterpartName;
  final CommunicationRole counterpartRole;
  final String? counterpartId;
  final String? counterpartPhone;
  final String serviceName;
  final BookingStatus? bookingStatus;

  const BookingCommunicationSheet({
    super.key,
    required this.bookingId,
    required this.currentUserRole,
    required this.currentUserName,
    this.currentUserId,
    required this.counterpartName,
    required this.counterpartRole,
    this.counterpartId,
    this.counterpartPhone,
    this.serviceName = 'Cooperative Service',
    this.bookingStatus,
  });

  /// Opens the real-time in-app messaging sheet for [bookingId].
  static Future<void> show(
    BuildContext context, {
    required String bookingId,
    required CommunicationRole currentUserRole,
    required String currentUserName,
    String? currentUserId,
    required String counterpartName,
    required CommunicationRole counterpartRole,
    String? counterpartId,
    String? counterpartPhone,
    String serviceName = 'Cooperative Service',
    BookingStatus? bookingStatus,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BookingCommunicationSheet(
        bookingId: bookingId,
        currentUserRole: currentUserRole,
        currentUserName: currentUserName,
        currentUserId: currentUserId,
        counterpartName: counterpartName,
        counterpartRole: counterpartRole,
        counterpartId: counterpartId,
        counterpartPhone: counterpartPhone,
        serviceName: serviceName,
        bookingStatus: bookingStatus,
      ),
    );
  }

  /// Directly launches a WhatsApp-style in-app internet voice call for connected bookings.
  static Future<VoiceCallSession?> startInAppDataCall(
    BuildContext context, {
    required String bookingId,
    BookingStatus? bookingStatus,
    required CommunicationRole currentUserRole,
    required String currentUserName,
    String? currentUserId,
    required String counterpartName,
    required CommunicationRole counterpartRole,
    String? counterpartId,
    String serviceName = 'Cooperative Service',
  }) async {
    final resolvedCallerId = await CommunicationService.instance.resolveSenderId(
      explicitSenderId: currentUserId,
      role: currentUserRole,
    );
    if (!context.mounted) return null;
    return InAppVoiceCallService.instance.startConnectedCall(
      context,
      bookingId: bookingId,
      bookingStatus: bookingStatus,
      callerId: resolvedCallerId,
      callerName: currentUserName,
      callerRole: currentUserRole,
      calleeId: counterpartId,
      calleeName: counterpartName,
      calleeRole: counterpartRole,
      assignedWorkerId:
          counterpartRole == CommunicationRole.worker ? counterpartId : resolvedCallerId,
      serviceName: serviceName,
    );
  }

  /// Opens a consistent direct-call modal offering in-app internet voice call (for connected
  /// booking counterparts) plus clipboard phone fallback, and logs call attempts cleanly.
  static Future<void> showCallDialog(
    BuildContext context, {
    required String bookingId,
    required CommunicationRole currentUserRole,
    required String currentUserName,
    String? currentUserId,
    required String counterpartName,
    required CommunicationRole counterpartRole,
    String? counterpartId,
    String? phoneNumber,
    String serviceName = 'Cooperative Service',
    BookingStatus? bookingStatus,
  }) async {
    final cleanPhone = (phoneNumber != null && phoneNumber.trim().isNotEmpty)
        ? phoneNumber.trim()
        : '+91 98000 12345';
    final orderDisplay = OrderIdFormatter.display(bookingId);
    final isCustomerWorkerPair =
        currentUserRole != CommunicationRole.admin &&
        counterpartRole != CommunicationRole.admin &&
        currentUserRole != counterpartRole;
    final canAttemptDataCall = isCustomerWorkerPair &&
        (bookingStatus == null ||
            BookingCallEligibility.isConnectedBookingStatus(bookingStatus));

    return showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
        title: Row(
          children: [
            const Icon(Icons.call, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Call $counterpartName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.titleMd.copyWith(color: AppColors.primary),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: AppRadius.radiusSm,
              ),
              child: Text(
                '${counterpartRole.displayLabel} • $orderDisplay',
                style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant),
              ),
            ),
            if (isCustomerWorkerPair) ...[
              const SizedBox(height: AppSpacing.spacingSm),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canAttemptDataCall
                        ? const Color(0xFF059669)
                        : AppColors.surfaceContainerHigh,
                    foregroundColor: canAttemptDataCall ? Colors.white : AppColors.outline,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                  ),
                  onPressed: canAttemptDataCall
                      ? () {
                          Navigator.pop(dialogCtx);
                          startInAppDataCall(
                            context,
                            bookingId: bookingId,
                            bookingStatus: bookingStatus,
                            currentUserRole: currentUserRole,
                            currentUserName: currentUserName,
                            currentUserId: currentUserId,
                            counterpartName: counterpartName,
                            counterpartRole: counterpartRole,
                            counterpartId: counterpartId,
                            serviceName: serviceName,
                          );
                        }
                      : null,
                  icon: const Icon(Icons.wifi_calling_3, size: 18),
                  label: Text(
                    canAttemptDataCall
                        ? 'Voice Call (Internet Data)'
                        : 'Data Call Only With Connected Worker',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.spacingSm),
            Text(
              'Direct Cooperative Line:',
              style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            SelectableText(
              cleanPhone,
              style: AppTypography.titleLg.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: AppSpacing.spacingSm),
            Text(
              'Number stays transparent across cooperative dispatch with call activity logged in your order thread.',
              style: AppTypography.bodySm.copyWith(color: AppColors.outline),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              show(
                context,
                bookingId: bookingId,
                currentUserRole: currentUserRole,
                currentUserName: currentUserName,
                currentUserId: currentUserId,
                counterpartName: counterpartName,
                counterpartRole: counterpartRole,
                counterpartId: counterpartId,
                counterpartPhone: cleanPhone,
                serviceName: serviceName,
              );
            },
            child: const Text('Message Instead'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
            ),
            onPressed: () async {
              try {
                unawaited(Clipboard.setData(ClipboardData(text: cleanPhone)));
              } catch (_) {}
              try {
                await CommunicationService.instance.recordCallInitiated(
                  bookingId: bookingId,
                  callerId: currentUserId,
                  callerName: currentUserName,
                  callerRole: currentUserRole,
                  calleeName: counterpartName,
                  phoneNumber: cleanPhone,
                  calleeId: counterpartId,
                  calleeRole: counterpartRole,
                );
              } catch (_) {}
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              if (context.mounted) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(
                    content: Text('Copied $cleanPhone & logged call attempt.'),
                    backgroundColor: AppColors.primary,
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy & Dial'),
          ),
        ],
      ),
    );
  }

  @override
  State<BookingCommunicationSheet> createState() =>
      _BookingCommunicationSheetState();
}

class _BookingCommunicationSheetState extends State<BookingCommunicationSheet> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late Stream<List<BookingChatMessage>> _messagesStream;
  bool _isSending = false;
  String? _sendError;
  int _lastRenderedCount = 0;

  @override
  void initState() {
    super.initState();
    _initStream();
  }

  void _initStream() {
    _messagesStream =
        CommunicationService.instance.watchBookingThread(widget.bookingId);
    CommunicationService.instance.markRead(
      bookingId: widget.bookingId,
      viewerRole: widget.currentUserRole,
    );
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _sendMessage(
    String rawText, {
    CommunicationMessageType type = CommunicationMessageType.text,
  }) async {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty || _isSending) return;

    setState(() {
      _isSending = true;
      _sendError = null;
    });

    try {
      await CommunicationService.instance.sendTextMessage(
        bookingId: widget.bookingId,
        senderId: widget.currentUserId,
        senderName: widget.currentUserName,
        senderRole: widget.currentUserRole,
        recipientId: widget.counterpartId,
        recipientRole: widget.counterpartRole,
        message: trimmed,
        messageType: type,
      );
      if (type == CommunicationMessageType.text) {
        _messageController.clear();
      }
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        setState(() {
          _sendError = 'Failed to send message: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  String _formatTime(DateTime utcTime) {
    final local = utcTime.toLocal();
    final hour12 = local.hour == 0
        ? 12
        : (local.hour > 12 ? local.hour - 12 : local.hour);
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  Color _roleBadgeBg(CommunicationRole role) {
    switch (role) {
      case CommunicationRole.worker:
        return AppColors.tertiaryFixed.withValues(alpha: 0.35);
      case CommunicationRole.admin:
        return AppColors.secondaryContainer.withValues(alpha: 0.45);
      case CommunicationRole.customer:
        return AppColors.primaryFixed.withValues(alpha: 0.5);
    }
  }

  Color _roleBadgeFg(CommunicationRole role) {
    switch (role) {
      case CommunicationRole.worker:
        return AppColors.onTertiaryFixed;
      case CommunicationRole.admin:
        return AppColors.secondary;
      case CommunicationRole.customer:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final sheetHeight = MediaQuery.of(context).size.height * 0.78;
    final presets = QuickMessagePreset.forRole(widget.currentUserRole);
    final shortRef = widget.bookingId.length >= 4
        ? widget.bookingId.substring(0, 4).toUpperCase()
        : widget.bookingId.toUpperCase();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        height: sheetHeight,
        decoration: const BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.outlineVariant,
                borderRadius: AppRadius.radiusFull,
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: _roleBadgeBg(widget.counterpartRole),
                    child: Icon(
                      widget.counterpartRole == CommunicationRole.worker
                          ? Icons.engineering
                          : (widget.counterpartRole == CommunicationRole.admin
                              ? Icons.support_agent
                              : Icons.person),
                      color: _roleBadgeFg(widget.counterpartRole),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.counterpartName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.titleMd.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _roleBadgeBg(widget.counterpartRole),
                                borderRadius: AppRadius.radiusSm,
                              ),
                              child: Text(
                                widget.counterpartRole.displayLabel,
                                style: AppTypography.labelSm.copyWith(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: _roleBadgeFg(widget.counterpartRole),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '#SS-$shortRef • ${widget.serviceName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodySm.copyWith(
                            color: AppColors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.counterpartPhone != null &&
                      widget.counterpartPhone!.trim().isNotEmpty)
                    IconButton(
                      tooltip: 'Call ${widget.counterpartName}',
                      icon: const Icon(Icons.call, color: AppColors.primary),
                      onPressed: () {
                        BookingCommunicationSheet.showCallDialog(
                          context,
                          bookingId: widget.bookingId,
                          currentUserRole: widget.currentUserRole,
                          currentUserName: widget.currentUserName,
                          currentUserId: widget.currentUserId,
                          counterpartName: widget.counterpartName,
                          counterpartRole: widget.counterpartRole,
                          counterpartId: widget.counterpartId,
                          phoneNumber: widget.counterpartPhone,
                          serviceName: widget.serviceName,
                          bookingStatus: widget.bookingStatus,
                        );
                      },
                    ),
                  IconButton(
                    tooltip: 'Close messages',
                    icon: const Icon(Icons.close, color: AppColors.onSurfaceVariant),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.outlineVariant),
            // Messages stream (Loading / Error / Empty / Data)
            Expanded(
              child: StreamBuilder<List<BookingChatMessage>>(
                stream: _messagesStream,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Connecting real-time message channel...'),
                        ],
                      ),
                    );
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              color: AppColors.error,
                              size: 36,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Unable to load conversation',
                              style: AppTypography.titleMd.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${snapshot.error}',
                              textAlign: TextAlign.center,
                              style: AppTypography.bodySm.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () => setState(_initStream),
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final messages = snapshot.data ?? const <BookingChatMessage>[];
                  if (messages.length != _lastRenderedCount) {
                    _lastRenderedCount = messages.length;
                    if (messages.isNotEmpty) {
                      _scrollToBottom();
                    }
                  }
                  if (messages.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: const BoxDecoration(
                                color: AppColors.surfaceContainerLow,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.chat_bubble_outline,
                                size: 32,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Direct Cooperative Messaging',
                              style: AppTypography.titleMd.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Send a real-time message or quick update to ${widget.counterpartName} (${widget.counterpartRole.displayLabel}).',
                              textAlign: TextAlign.center,
                              style: AppTypography.bodySm.copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    itemCount: messages.length,
                    itemBuilder: (ctx, index) {
                      final msg = messages[index];
                      if (msg.messageType == CommunicationMessageType.callLog) {
                        return _buildCallLogPill(msg);
                      }
                      final isSelf = msg.senderRole == widget.currentUserRole &&
                          (widget.currentUserId == null ||
                              widget.currentUserId!.isEmpty ||
                              msg.senderId == widget.currentUserId ||
                              msg.senderId.startsWith('local_'));
                      return _buildMessageBubble(msg, isSelf: isSelf);
                    },
                  );
                },
              ),
            ),
            if (_sendError != null)
              Container(
                width: double.infinity,
                color: AppColors.errorContainer,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                  _sendError!,
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.onErrorContainer,
                    fontSize: 12,
                  ),
                ),
              ),
            // Quick-reply presets
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: const BoxDecoration(
                color: AppColors.surfaceContainerLow,
                border: Border(
                  top: BorderSide(color: AppColors.outlineVariant, width: 0.6),
                ),
              ),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: presets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final preset = presets[i];
                  return ActionChip(
                    label: Text(
                      preset.label,
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    backgroundColor: AppColors.surfaceContainerLowest,
                    side: const BorderSide(color: AppColors.outlineVariant),
                    onPressed: _isSending
                        ? null
                        : () => _sendMessage(
                              preset.messageText,
                              type: CommunicationMessageType.quickPreset,
                            ),
                  );
                },
              ),
            ),
            // Input composer
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              color: AppColors.surfaceContainerLowest,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (val) => _sendMessage(val),
                      decoration: InputDecoration(
                        hintText: 'Message ${widget.counterpartName}...',
                        filled: true,
                        fillColor: AppColors.surfaceContainerLow,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: AppRadius.radiusLg,
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 44,
                    width: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadius.radiusLg,
                        ),
                      ),
                      onPressed: _isSending
                          ? null
                          : () => _sendMessage(_messageController.text),
                      child: _isSending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send, size: 19),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCallLogPill(BookingChatMessage msg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surfaceContainerLow,
            borderRadius: AppRadius.radiusFull,
            border: Border.all(color: AppColors.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.call_made, size: 13, color: AppColors.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${msg.message} • ${_formatTime(msg.createdAt)}',
                  style: AppTypography.labelSm.copyWith(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(BookingChatMessage msg, {required bool isSelf}) {
    final bubbleColor =
        isSelf ? AppColors.primary : AppColors.surfaceContainerHigh;
    final textColor = isSelf ? AppColors.onPrimary : AppColors.onSurface;
    final metaColor = isSelf
        ? AppColors.onPrimary.withValues(alpha: 0.78)
        : AppColors.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Align(
        alignment: isSelf ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.74,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: bubbleColor,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isSelf ? 14 : 4),
                bottomRight: Radius.circular(isSelf ? 4 : 14),
              ),
            ),
            child: Column(
              crossAxisAlignment:
                  isSelf ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Text(
                  '${msg.senderName} • ${msg.senderRole.displayLabel}',
                  style: AppTypography.labelSm.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: metaColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  msg.message,
                  style: AppTypography.bodyMd.copyWith(
                    color: textColor,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatTime(msg.createdAt),
                      style: AppTypography.labelSm.copyWith(
                        fontSize: 10,
                        color: metaColor,
                      ),
                    ),
                    if (isSelf) ...[
                      const SizedBox(width: 4),
                      Icon(
                        msg.isRead ? Icons.done_all : Icons.done,
                        size: 13,
                        color: metaColor,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
