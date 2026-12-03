import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/models/notification_preferences.dart';
import '../../core/services/lifecycle_notification_service.dart';
import '../../core/services/worker_active_order_overlay_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Opens the Email, Phone Message/SMS, Per-Stage Alert & Worker Background Overlay sheet.
Future<void> showNotificationPreferencesSheet(
  BuildContext context, {
  required String userId,
  required String fullName,
  String? email,
  String? phone,
  bool isWorker = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _NotificationPreferencesSheetBody(
      userId: userId,
      fullName: fullName,
      email: email,
      phone: phone,
      isWorker: isWorker,
    ),
  );
}

class _NotificationPreferencesSheetBody extends StatefulWidget {
  final String userId;
  final String fullName;
  final String? email;
  final String? phone;
  final bool isWorker;

  const _NotificationPreferencesSheetBody({
    required this.userId,
    required this.fullName,
    this.email,
    this.phone,
    required this.isWorker,
  });

  @override
  State<_NotificationPreferencesSheetBody> createState() =>
      _NotificationPreferencesSheetBodyState();
}

class _NotificationPreferencesSheetBodyState
    extends State<_NotificationPreferencesSheetBody> {
  late NotificationPreferences _prefs;
  late List<NotificationDeliveryRecord> _logs;
  bool _isSendingTest = false;
  bool _canDrawOverlays = false;

  @override
  void initState() {
    super.initState();
    _prefs = LifecycleNotificationService.instance.preferencesNotifier.value;
    _logs = LifecycleNotificationService.instance.recentLocalLogs
        .where((r) => r.recipientUserId == null || r.recipientUserId == widget.userId)
        .take(12)
        .toList();
    _canDrawOverlays = WorkerActiveOrderOverlayService.instance.canDrawOverlaysNotifier.value;
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final loaded = await LifecycleNotificationService.instance.getPreferences(
        widget.userId,
      );
      final logs = await LifecycleNotificationService.instance
          .getRecentDeliveryLogs(widget.userId, limit: 12);
      bool overlayPerm = _canDrawOverlays;
      if (widget.isWorker) {
        overlayPerm = await WorkerActiveOrderOverlayService.instance
            .refreshOverlayPermission()
            .timeout(const Duration(milliseconds: 300), onTimeout: () => overlayPerm);
      }
      if (!mounted) return;
      setState(() {
        _prefs = loaded;
        _logs = logs;
        _canDrawOverlays = overlayPerm;
      });
    } catch (_) {}
  }

  Future<void> _savePrefs(NotificationPreferences next) async {
    setState(() => _prefs = next);
    await LifecycleNotificationService.instance.updatePreferences(
      widget.userId,
      next,
    );
  }

  Future<void> _handleSendTest() async {
    setState(() => _isSendingTest = true);
    await LifecycleNotificationService.instance.sendTestNotification(
      userId: widget.userId,
      fullName: widget.fullName,
      email: widget.email,
      phone: widget.phone,
    );
    final updatedLogs = await LifecycleNotificationService.instance
        .getRecentDeliveryLogs(widget.userId, limit: 12);
    if (!mounted) return;
    setState(() {
      _logs = updatedLogs;
      _isSendingTest = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF0D3557),
        content: Text('Triggered Email & Phone Notification check.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.88;
    final isAndroid = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 14,
          bottom: MediaQuery.of(context).viewInsets.bottom + 18,
        ),
        child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.notifications_active_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Email, Phone SMS & Alert Controls',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.titleMd.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                              Text(
                                'Trigger Email & Phone alerts across account, approval & order stages',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodySm.copyWith(
                                  color: AppColors.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    _sectionHeader('Delivery Channels'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      secondary: const Icon(Icons.mark_email_read_outlined, color: Color(0xFF0D3557)),
                      title: const Text('Email Trigger Notifications', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text(
                        (widget.email?.isNotEmpty == true)
                            ? 'Deliver stage emails to ${widget.email}'
                            : 'Add verified email in Profile to receive stage emails',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      value: _prefs.emailEnabled,
                      onChanged: (v) => _savePrefs(_prefs.copyWith(emailEnabled: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      secondary: const Icon(Icons.sms_outlined, color: Color(0xFFF58220)),
                      title: const Text('Enable Message to Phone (SMS Alerts)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: Text(
                        (widget.phone?.isNotEmpty == true)
                            ? 'Send phone alert messages for ${widget.phone}'
                            : 'Trigger mobile alerts on account & order events',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      value: _prefs.phoneSmsEnabled,
                      onChanged: (v) => _savePrefs(_prefs.copyWith(phoneSmsEnabled: v)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      secondary: const Icon(Icons.notifications_outlined, color: Color(0xFF16803B)),
                      title: const Text('Phone Push & Tray Notifications', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      subtitle: const Text(
                        'Show instant heads-up notifications on your phone',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: _prefs.phonePushEnabled,
                      onChanged: (v) => _savePrefs(_prefs.copyWith(phonePushEnabled: v)),
                    ),

                    if (widget.isWorker) ...[
                      const Divider(height: 18),
                      _sectionHeader('Delivery-Partner Background Overlay'),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        secondary: const Icon(Icons.picture_in_picture_alt_outlined, color: Color(0xFF0D3557)),
                        title: const Text('Active Order Floating Overlay Popup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: const Text(
                          'Float live active-job bubble in background over Maps & other apps',
                          style: TextStyle(fontSize: 11),
                        ),
                        value: _prefs.workerOverlayEnabled,
                        onChanged: (v) => _savePrefs(_prefs.copyWith(workerOverlayEnabled: v)),
                      ),
                      if (isAndroid)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _canDrawOverlays ? const Color(0xFFF0FDF4) : const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _canDrawOverlays ? const Color(0xFF81C784) : const Color(0xFFFFB74D),
                            ),
                          ),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                _canDrawOverlays
                                    ? '✓ Display-Over-Other-Apps Permission Granted'
                                    : 'Overlay permission needed for background floating popup',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: _canDrawOverlays ? const Color(0xFF166534) : const Color(0xFFE65100),
                                ),
                              ),
                              if (!_canDrawOverlays)
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFE65100),
                                    side: const BorderSide(color: Color(0xFFE65100)),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () async {
                                    await WorkerActiveOrderOverlayService.instance
                                        .requestOverlayPermission();
                                    await Future.delayed(const Duration(milliseconds: 500));
                                    final granted = await WorkerActiveOrderOverlayService
                                        .instance
                                        .refreshOverlayPermission();
                                    if (mounted) setState(() => _canDrawOverlays = granted);
                                  },
                                  child: const Text('Grant Permission', style: TextStyle(fontSize: 11)),
                                ),
                            ],
                          ),
                        ),
                    ],

                    const Divider(height: 18),
                    _sectionHeader('Enable Alerts For Each Stage'),
                    _stageSwitch(
                      LifecycleStageKey.accountCreated,
                      'Account Creation & Onboarding',
                      'Welcome email & SMS when user/worker account is created',
                    ),
                    _stageSwitch(
                      LifecycleStageKey.approvalStages,
                      'Approval Stages (KYC, Bank & Insurance)',
                      'Alerts on Under Review, Changes Required, Approved & Rejected',
                    ),
                    _stageSwitch(
                      LifecycleStageKey.orderPlaced,
                      'Order Placed Confirmation',
                      'Instant confirmation + OTP alert when a job is booked',
                    ),
                    _stageSwitch(
                      LifecycleStageKey.workerDispatch,
                      'Worker Dispatch (On The Way)',
                      'Live alert when artisan dispatches to service address',
                    ),
                    _stageSwitch(
                      LifecycleStageKey.bookingStages,
                      'Each Job Stage (Arrived, Work, Completion)',
                      'Alerts at arrival, work start, completion & cancellations',
                    ),
                    _stageSwitch(
                      LifecycleStageKey.paymentUpdates,
                      'Escrow & Payout Releases',
                      'Payment receipts & direct bank UTR payout confirmations',
                    ),

                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D3557),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: _isSendingTest ? null : _handleSendTest,
                        icon: _isSendingTest
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.send_outlined, size: 16),
                        label: Text(
                          _isSendingTest ? 'Sending Test Alert...' : 'Send Test Email & Phone Alert',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                    ),

                    if (_logs.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _sectionHeader('Recent Email / Phone Delivery Activity'),
                      const SizedBox(height: 6),
                      ..._logs.take(5).map((log) {
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.outlineVariant),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: log.channel == 'EMAIL'
                                      ? const Color(0xFFE0F2FE)
                                      : log.channel == 'SMS'
                                          ? const Color(0xFFFFF3E0)
                                          : const Color(0xFFE8F5E9),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  log.channel,
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: log.channel == 'EMAIL'
                                        ? const Color(0xFF0369A1)
                                        : log.channel == 'SMS'
                                            ? const Color(0xFFE65100)
                                            : const Color(0xFF2E7D32),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${log.subject} (${log.status})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, color: AppColors.primary),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _sectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: AppColors.outline,
          letterSpacing: 0.7,
        ),
      ),
    );
  }

  Widget _stageSwitch(String stageKey, String title, String subtitle) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
      value: _prefs.isStageEnabled(stageKey),
      onChanged: (v) => _savePrefs(_prefs.withStageToggle(stageKey, v)),
    );
  }
}
