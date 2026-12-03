import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/worker_active_order_overlay_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/worker_models.dart';
import '../screens/worker_job_detail_screen.dart';

/// Delivery-partner style persistent floating overlay bar rendered inside the Worker shell
/// whenever the worker has an active order (`accepted`, `onTheWay`, `arrived`, `inProgress`),
/// plus quick permission activation for Android background system overlay.
class WorkerActiveOrderOverlayWidget extends StatefulWidget {
  const WorkerActiveOrderOverlayWidget({super.key});

  @override
  State<WorkerActiveOrderOverlayWidget> createState() =>
      _WorkerActiveOrderOverlayWidgetState();
}

class _WorkerActiveOrderOverlayWidgetState
    extends State<WorkerActiveOrderOverlayWidget> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<JobRequest?>(
      valueListenable: WorkerActiveOrderOverlayService.instance.activeJobNotifier,
      builder: (context, activeJob, _) {
        return ValueListenableBuilder(
          valueListenable:
              LifecycleNotificationService.instance.preferencesNotifier,
          builder: (context, prefs, _) {
            if (activeJob == null || !prefs.workerOverlayEnabled) {
              return const SizedBox.shrink();
            }

            return ValueListenableBuilder<bool>(
              valueListenable:
                  WorkerActiveOrderOverlayService.instance.canDrawOverlaysNotifier,
              builder: (context, canDrawOverlays, _) {
                final isAndroid =
                    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: Material(
                    elevation: 6,
                    borderRadius: BorderRadius.circular(14),
                    color: const Color(0xFF0D3557),
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFF58220),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => setState(() => _isExpanded = !_isExpanded),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF22C55E),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _stageBadgeText(activeJob.status),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFFDBA74),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.5,
                                          ),
                                        ),
                                        Text(
                                          '${activeJob.serviceName} • ${activeJob.customerName}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFF58220),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              WorkerJobDetailScreen(jobId: activeJob.id),
                                        ),
                                      );
                                    },
                                    child: const Text(
                                      'Open',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    _isExpanded
                                        ? Icons.keyboard_arrow_down
                                        : Icons.keyboard_arrow_up,
                                    color: Colors.white70,
                                    size: 18,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_isExpanded)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Divider(color: Colors.white24, height: 12),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.location_on_outlined,
                                        color: Color(0xFFFDBA74),
                                        size: 14,
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          activeJob.customerLocation,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '₹${activeJob.totalAmount.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          color: Color(0xFF4ADE80),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.09),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          isAndroid && !canDrawOverlays
                                              ? 'Allow background floating overlay over other apps'
                                              : 'Background floating overlay active over other apps',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                          ),
                                        ),
                                        if (isAndroid && !canDrawOverlays)
                                          OutlinedButton(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: const Color(0xFFFDBA74),
                                              side: const BorderSide(
                                                color: AppColors.secondary,
                                              ),
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            onPressed: () =>
                                                WorkerActiveOrderOverlayService
                                                    .instance
                                                    .requestOverlayPermission(),
                                            child: const Text(
                                              'Enable Overlay',
                                              style: TextStyle(fontSize: 11),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  String _stageBadgeText(BookingStatus status) {
    switch (status) {
      case BookingStatus.accepted:
        return 'ACTIVE ORDER • READY TO DISPATCH';
      case BookingStatus.onTheWay:
        return 'DISPATCHED • ON THE WAY';
      case BookingStatus.arrived:
        return 'PARTNER ARRIVED AT LOCATION';
      case BookingStatus.inProgress:
        return 'JOB IN PROGRESS • LIVE';
      default:
        return status.label.toUpperCase();
    }
  }
}
