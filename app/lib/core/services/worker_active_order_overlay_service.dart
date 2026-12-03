import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../features/worker/data/models/worker_models.dart';
import '../config/dependency_injection.dart';
import 'lifecycle_notification_service.dart';
import 'notification_service.dart';
import '../../features/worker/presentation/screens/worker_job_detail_screen.dart';

/// Coordinates active-order tracking for Workers across both:
/// 1) In-app delivery-partner style floating bar across Worker tabs
/// 2) Native Android `SYSTEM_ALERT_WINDOW` floating overlay + foreground notification
///    when the app is backgrounded while an order is active.
class WorkerActiveOrderOverlayService with WidgetsBindingObserver {
  WorkerActiveOrderOverlayService._();
  static final WorkerActiveOrderOverlayService instance = WorkerActiveOrderOverlayService._();

  static const MethodChannel _overlayChannel = MethodChannel('com.shramsetu/worker_overlay');

  final ValueNotifier<JobRequest?> activeJobNotifier = ValueNotifier<JobRequest?>(null);
  final ValueNotifier<bool> canDrawOverlaysNotifier = ValueNotifier<bool>(false);

  StreamSubscription<List<JobRequest>>? _jobsSub;
  bool _isObserverAttached = false;
  bool _isMethodHandlerBound = false;
  bool _isAppInBackground = false;
  String? _monitoredWorkerId;

  static bool isOrderActiveStatus(BookingStatus status) {
    return status == BookingStatus.accepted ||
        status == BookingStatus.onTheWay ||
        status == BookingStatus.arrived ||
        status == BookingStatus.inProgress;
  }

  Future<void> startMonitoring(String workerId) async {
    if (workerId.trim().isEmpty) return;

    if (!_isObserverAttached) {
      WidgetsBinding.instance.addObserver(this);
      _isObserverAttached = true;
    }

    if (!_isMethodHandlerBound && !kIsWeb) {
      _isMethodHandlerBound = true;
      _overlayChannel.setMethodCallHandler((call) async {
        if (call.method == 'onOverlayBookingTapped') {
          final args = call.arguments is Map ? Map<String, dynamic>.from(call.arguments as Map) : const {};
          final bookingId = args['bookingId']?.toString() ?? '';
          _openJobScreen(bookingId);
        }
      });
    }

    await refreshOverlayPermission();
    await _checkPendingLaunchBooking();

    if (_monitoredWorkerId == workerId && _jobsSub != null) {
      return;
    }

    await _jobsSub?.cancel();
    _monitoredWorkerId = workerId;

    // Initial load immediately, followed by realtime stream updates
    try {
      final initialJobs = await DI.workerRepo.getWorkerBookings();
      _applyJobsList(initialJobs);
    } catch (_) {}

    _jobsSub = DI.workerRepo.watchWorkerBookings().listen(
      _applyJobsList,
      onError: (_) {},
    );
  }

  Future<void> stopMonitoring() async {
    await _jobsSub?.cancel();
    _jobsSub = null;
    _monitoredWorkerId = null;
    activeJobNotifier.value = null;
    if (_isObserverAttached) {
      WidgetsBinding.instance.removeObserver(this);
      _isObserverAttached = false;
    }
    await _stopNativeOverlay();
  }

  void setActiveJobForTesting(JobRequest? job) {
    activeJobNotifier.value = job;
  }

  Future<bool> refreshOverlayPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      canDrawOverlaysNotifier.value = false;
      return false;
    }
    try {
      final granted = await _overlayChannel.invokeMethod<bool>('canDrawOverlays') ?? false;
      canDrawOverlaysNotifier.value = granted;
      return granted;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestOverlayPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod<bool>('requestOverlayPermission');
    } on MissingPluginException {
      // Safe no-op in tests
    } catch (e) {
      debugPrint('[WorkerOverlay] requestOverlayPermission note: $e');
    }
  }

  Future<void> triggerBackgroundPreviewOverlay() async {
    final job = activeJobNotifier.value;
    if (job == null) return;
    await _showOrUpdateNativeOverlay(job, showFloating: true);
  }

  void _applyJobsList(List<JobRequest> jobs) {
    final active = jobs.where((j) => isOrderActiveStatus(j.status)).toList();
    if (active.isEmpty) {
      activeJobNotifier.value = null;
      _stopNativeOverlay();
      return;
    }

    // Prioritize most progressed live stage: inProgress -> arrived -> onTheWay -> accepted
    int weight(BookingStatus s) {
      switch (s) {
        case BookingStatus.inProgress:
          return 4;
        case BookingStatus.arrived:
          return 3;
        case BookingStatus.onTheWay:
          return 2;
        case BookingStatus.accepted:
          return 1;
        default:
          return 0;
      }
    }

    active.sort((a, b) => weight(b.status).compareTo(weight(a.status)));
    final primary = active.first;
    activeJobNotifier.value = primary;

    if (LifecycleNotificationService.instance.preferencesNotifier.value.workerOverlayEnabled) {
      _showOrUpdateNativeOverlay(primary, showFloating: _isAppInBackground);
    } else {
      _stopNativeOverlay();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final job = activeJobNotifier.value;
    final overlayEnabled =
        LifecycleNotificationService.instance.preferencesNotifier.value.workerOverlayEnabled;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _isAppInBackground = true;
      if (job != null && overlayEnabled) {
        _showOrUpdateNativeOverlay(job, showFloating: true);
      }
    } else if (state == AppLifecycleState.resumed) {
      _isAppInBackground = false;
      refreshOverlayPermission();
      _hideNativeFloatingWindow();
      _checkPendingLaunchBooking();
    }
  }

  Future<void> _showOrUpdateNativeOverlay(JobRequest job, {required bool showFloating}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod<bool>('showOverlay', {
        'bookingId': job.id,
        'serviceName': job.serviceName,
        'customerName': job.customerName,
        'location': job.customerLocation,
        'statusLabel': _statusLabel(job.status),
        'amountText': '₹${job.totalAmount.toStringAsFixed(0)}',
        'showFloating': showFloating,
      });
    } on MissingPluginException {
      // Safe no-op in unit/widget tests
    } catch (e) {
      debugPrint('[WorkerOverlay] showOverlay note: $e');
    }
  }

  Future<void> _hideNativeFloatingWindow() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod<bool>('hideFloatingWindow');
    } catch (_) {}
  }

  Future<void> _stopNativeOverlay() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod<bool>('stopOverlay');
    } catch (_) {}
  }

  Future<void> _checkPendingLaunchBooking() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final bookingId = await _overlayChannel.invokeMethod<String>('getLaunchBookingId');
      if (bookingId != null && bookingId.trim().isNotEmpty) {
        _openJobScreen(bookingId.trim());
      }
    } catch (_) {}
  }

  void _openJobScreen(String bookingId) {
    if (bookingId.trim().isEmpty) return;
    final nav = NotificationService.navigatorKey.currentState;
    if (nav == null) return;
    nav.push(MaterialPageRoute(builder: (_) => WorkerJobDetailScreen(jobId: bookingId)));
  }

  static String _statusLabel(BookingStatus status) {
    switch (status) {
      case BookingStatus.accepted:
        return 'ACCEPTED • READY';
      case BookingStatus.onTheWay:
        return 'DISPATCHED • EN ROUTE';
      case BookingStatus.arrived:
        return 'ARRIVED AT SITE';
      case BookingStatus.inProgress:
        return 'WORK IN PROGRESS';
      default:
        return status.label.toUpperCase();
    }
  }
}
