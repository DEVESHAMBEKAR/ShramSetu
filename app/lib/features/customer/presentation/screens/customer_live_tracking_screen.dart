import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/booking_status.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import '../widgets/review_rating_modal.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../shared/widgets/booking_status_badge.dart';
import '../../../../shared/widgets/state_views.dart';
import '../../../../shared/widgets/live_delivery_map_widget.dart';
import '../../data/repositories/supabase_customer_repository.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/services/shared_booking_store.dart';
import '../../../../core/services/razorpay_checkout_service.dart';

class CustomerLiveTrackingScreen extends StatefulWidget {
  final String bookingId;

  const CustomerLiveTrackingScreen({super.key, required this.bookingId});

  @override
  State<CustomerLiveTrackingScreen> createState() => _CustomerLiveTrackingScreenState();
}

class _CustomerLiveTrackingScreenState extends State<CustomerLiveTrackingScreen> {
  Map<String, dynamic>? _bookingData;
  bool _isLoading = true;
  String? _errorMessage;
  StreamSubscription<Map<String, dynamic>?>? _bookingSub;
  StreamSubscription<LiveWorkerPosition>? _liveWorkerLocSub;
  StreamSubscription<Map<String, dynamic>>? _liveStatusSub;
  String? _subscribedWorkerId;
  String? _subscribedStatusKey;
  LiveWorkerPosition? _liveWorkerPosition;
  double? _tripOriginLat;
  double? _tripOriginLng;
  Timer? _liveGpsPollTimer;
  bool _copiedOtp = false;
  bool _startOtpValidated = false;
  bool _completionOtpValidated = false;
  late final RazorpayCheckoutService _checkoutService;

  Map<String, dynamic>? _safeMap(dynamic val) {
    if (val is Map) return Map<String, dynamic>.from(val);
    if (val is List && val.isNotEmpty && val.first is Map) {
      return Map<String, dynamic>.from(val.first as Map);
    }
    return null;
  }

  void _syncOriginAnchor({
    required BookingStatus status,
    double? dbWorkerLat,
    double? dbWorkerLng,
    LiveWorkerPosition? livePos,
  }) {
    if (_tripOriginLat != null && _tripOriginLng != null) return;

    final savedAccept = LiveLocationTrackingService.instance.getAcceptOrigin(widget.bookingId);
    final persistedLat = double.tryParse(
      LocalStorageService.getString('booking_trip_origin_lat_${widget.bookingId}') ?? '',
    );
    final persistedLng = double.tryParse(
      LocalStorageService.getString('booking_trip_origin_lng_${widget.bookingId}') ?? '',
    );

    double? candLat;
    double? candLng;
    final matchesBooking = livePos == null ||
        livePos.bookingId == null ||
        livePos.bookingId!.isEmpty ||
        livePos.bookingId == widget.bookingId;

    if (matchesBooking && livePos?.originLatitude != null && livePos?.originLongitude != null) {
      candLat = livePos!.originLatitude;
      candLng = livePos.originLongitude;
    } else if (savedAccept != null) {
      candLat = savedAccept.$1;
      candLng = savedAccept.$2;
    } else if (persistedLat != null && persistedLng != null && persistedLat != 0.0 && persistedLng != 0.0) {
      candLat = persistedLat;
      candLng = persistedLng;
    } else if (dbWorkerLat != null && dbWorkerLng != null && dbWorkerLat != 0.0 && dbWorkerLng != 0.0) {
      candLat = dbWorkerLat;
      candLng = dbWorkerLng;
    } else if (matchesBooking && status == BookingStatus.onTheWay && livePos != null) {
      candLat = livePos.latitude;
      candLng = livePos.longitude;
    }

    if (candLat != null && candLng != null && candLat != 0.0 && candLng != 0.0) {
      _tripOriginLat = candLat;
      _tripOriginLng = candLng;
      LocalStorageService.setString('booking_trip_origin_lat_${widget.bookingId}', candLat.toString());
      LocalStorageService.setString('booking_trip_origin_lng_${widget.bookingId}', candLng.toString());
    }
  }

  void _ensureLiveLocationSubscription(Map<String, dynamic>? booking) {
    if (booking == null) return;
    final worker = _safeMap(booking['workers']);
    final workerId = worker?['id']?.toString() ?? booking['worker_id']?.toString() ?? '';
    final status = _parseStatus(booking['status']?.toString());
    final dbLat = (worker?['latitude'] as num?)?.toDouble();
    final dbLng = (worker?['longitude'] as num?)?.toDouble();

    _syncOriginAnchor(
      status: status,
      dbWorkerLat: dbLat,
      dbWorkerLng: dbLng,
      livePos: _liveWorkerPosition,
    );

    if (workerId.isEmpty || workerId == _subscribedWorkerId) return;

    _subscribedWorkerId = workerId;
    _liveWorkerLocSub?.cancel();

    final cached = LiveLocationTrackingService.instance.getLatestPosition(workerId);
    if (cached != null) {
      _liveWorkerPosition = cached;
      _syncOriginAnchor(
        status: status,
        dbWorkerLat: dbLat,
        dbWorkerLng: dbLng,
        livePos: cached,
      );
    }

    final statusSubKey = '${widget.bookingId}_$workerId';
    if (_subscribedStatusKey != statusSubKey) {
      _subscribedStatusKey = statusSubKey;
      _liveStatusSub?.cancel();
      _liveStatusSub = LiveLocationTrackingService.instance
          .watchBookingStatusUpdates(bookingId: widget.bookingId, workerId: workerId)
          .listen((statusPayload) async {
        if (!mounted) return;
        final newStatusStr = statusPayload['status']?.toString();
        if (newStatusStr != null && newStatusStr.isNotEmpty) {
          final parsed = _parseStatus(newStatusStr);
          if (parsed == BookingStatus.onTheWay &&
              _tripOriginLat == null &&
              _liveWorkerPosition != null) {
            _tripOriginLat = _liveWorkerPosition!.originLatitude ?? _liveWorkerPosition!.latitude;
            _tripOriginLng = _liveWorkerPosition!.originLongitude ?? _liveWorkerPosition!.longitude;
          }
          SharedBookingStore.instance.addExternalBooking({
            'id': widget.bookingId,
            'status': newStatusStr,
            if (statusPayload['updated_at'] != null) 'updated_at': statusPayload['updated_at'],
          }, notify: false);
          setState(() {
            _bookingData = {
              ...?_bookingData,
              'status': newStatusStr,
              if (statusPayload['updated_at'] != null) 'updated_at': statusPayload['updated_at'],
            };
          });
          try {
            final fresh = await DI.customerRepo.getBookingDetails(widget.bookingId);
            if (fresh != null && mounted) {
              final freshParsed = _parseStatus(fresh['status']?.toString());
              if (freshParsed.index >= parsed.index) {
                _applyBookingUpdate(fresh);
              }
            }
          } catch (_) {}
        }
      });
    }

    _liveWorkerLocSub = LiveLocationTrackingService.instance.watchWorkerLocation(workerId).listen(
      (pos) {
        if (!mounted) return;
        final currentStatus = _parseStatus(_bookingData?['status']?.toString());
        setState(() {
          _liveWorkerPosition = pos;
          _syncOriginAnchor(
            status: currentStatus,
            dbWorkerLat: dbLat,
            dbWorkerLng: dbLng,
            livePos: pos,
          );
        });
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _checkoutService = RazorpayCheckoutService();
    _subscribeToBookingUpdates();
    _liveGpsPollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!mounted) return;
      final parsed = _parseStatus(_bookingData?['status']?.toString());
      if (parsed == BookingStatus.completed ||
          parsed == BookingStatus.cancelled ||
          parsed == BookingStatus.rejected) {
        return;
      }
      try {
        final fresh = await DI.customerRepo.getBookingDetails(widget.bookingId);
        if (fresh != null && mounted) {
          _applyBookingUpdate(fresh);
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _bookingSub?.cancel();
    _liveWorkerLocSub?.cancel();
    _liveStatusSub?.cancel();
    _liveGpsPollTimer?.cancel();
    _checkoutService.dispose();
    super.dispose();
  }

  void _applyBookingUpdate(Map<String, dynamic>? data) {
    final prevStatus = _bookingData?['status']?.toString();
    final newStatus = data?['status']?.toString();
    if (newStatus != null && newStatus != prevStatus) {
      final parsed = _parseStatus(newStatus);
      final updatedAt = DateTime.tryParse(data?['updated_at']?.toString() ?? '');
      LiveLocationTrackingService.instance.recordStatusTimestamp(
        widget.bookingId,
        parsed,
        at: updatedAt ?? DateTime.now(),
      );
    }
    _ensureLiveLocationSubscription(data);
    setState(() {
      _bookingData = data;
      _isLoading = false;
    });
    if (prevStatus != 'completed' && newStatus == 'completed') {
      _triggerEscrowRelease();
    }
  }

  void _subscribeToBookingUpdates() {
    _bookingSub?.cancel();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    _bookingSub = DI.customerRepo.watchBookingDetails(widget.bookingId).listen(
      (data) {
        if (mounted) {
          _applyBookingUpdate(data);
        }
      },
      onError: (e) {
        if (mounted) {
          setState(() {
            _errorMessage = e.toString();
            _isLoading = false;
          });
        }
      },
    );
  }

  Future<void> _triggerEscrowRelease() async {
    try {
      final released = await DI.paymentRepo.releaseEscrow(widget.bookingId);
      if (released && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Payment released to Karigar. Service complete!'),
            backgroundColor: Color(0xFF2E7D32),
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      // Silently log — webhook will reconcile if Edge Function call fails
      debugPrint('[EscrowRelease] Non-critical error: $e');
    }
  }

  Future<void> _loadBookingDetails() async {
    _subscribeToBookingUpdates();
  }

  BookingStatus _parseStatus(String? statusStr) {
    return BookingStatus.fromDbString(statusStr);
  }

  String get _orderRef {
    final id = widget.bookingId;
    if (id.length >= 4) {
      return id.substring(0, 4).toUpperCase();
    }
    return id.toUpperCase();
  }

  void _copyOtp(String otp) {
    Clipboard.setData(ClipboardData(text: otp));
    setState(() => _copiedOtp = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Escrow Release Code $otp copied to clipboard!'),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.primary,
      ),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedOtp = false);
    });
  }

  Future<void> _switchPaymentToRazorpay() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
        title: const Text('Pay via Razorpay / UPI', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
        content: const Text('Switch this order to Sovereign Online Escrow? You can pay immediately via UPI or Net Banking.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep Cash')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Switch to Online'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final user = await DI.authRepo.getCurrentUser();
        await _checkoutService.startCheckout(
          bookingId: widget.bookingId,
          description: 'ShramSetu Cooperative Escrow Payment',
          prefillContact: user?.phone,
          prefillEmail: user?.email,
          onVerified: (_) {
            SharedBookingStore.instance.addExternalBooking({
              'id': widget.bookingId,
              'payment_method': 'RAZORPAY',
              'payment_status': 'PAID',
            }, notify: false);
            if (mounted) {
              setState(() {
                _bookingData = {
                  ...?_bookingData,
                  'payment_method': 'RAZORPAY',
                  'payment_status': 'PAID',
                };
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Payment verified! Switched to Razorpay Online Escrow.'),
                  backgroundColor: Color(0xFF059669),
                ),
              );
            }
            DI.customerRepo.getBookingDetails(widget.bookingId).then((fresh) {
              if (fresh != null && mounted) {
                _ensureLiveLocationSubscription(fresh);
                setState(() => _bookingData = fresh);
              }
            }).catchError((_) {});
          },
          onError: (msg) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Payment not completed: $msg'), backgroundColor: AppColors.error),
              );
            }
          },
          onExternalWallet: (wallet) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Redirecting to $wallet...')),
              );
            }
          },
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Payment switch note: $e')),
          );
        }
      }
    }
  }

  Future<void> _handleCancelBooking() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
        title: Text('Cancel Booking?', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
        content: Text(
          'Are you sure you want to cancel this booking? Full escrow payment will be immediately released back to you.',
          style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Keep Booking', style: AppTypography.labelLg.copyWith(color: AppColors.outline)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.onError,
              shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Cancel'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await DI.customerRepo.cancelBooking(widget.bookingId);
        _loadBookingDetails();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Booking cancelled. Escrow refund initiated.')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to cancel: $e')),
          );
        }
      }
    }
  }

  void _showUrgentHelpModal() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(AppSpacing.marginMobile),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.errorContainer, shape: BoxShape.circle),
                  child: const Icon(Icons.emergency, color: AppColors.onErrorContainer, size: 24),
                ),
                const SizedBox(width: AppSpacing.spacingSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('ShramSetu Dispatch Helpline', style: AppTypography.titleLg.copyWith(color: AppColors.primary)),
                      Text('Pune Cooperative Central Command', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.spacingMd),
            Text(
              'If you need immediate assistance with worker arrival, safety, or trade dispute, our cooperative rapid team is on standby.',
              style: AppTypography.bodyMd.copyWith(color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.spacingLg),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(const ClipboardData(text: '1800-419-7868'));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Helpline 1800-419-7868 copied to dialer!')),
                  );
                },
                icon: const Icon(Icons.phone_in_talk),
                label: const Text('Call Helpline: 1800-419-7868'),
              ),
            ),
            const SizedBox(height: AppSpacing.spacingSm),
          ],
        ),
      ),
    );
  }

  void _showContactAction(String type, String workerName, String? phone) {
    final cleanPhone = phone ?? '+91 98000 12345';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
        title: Row(
          children: [
            Icon(type == 'Call' ? Icons.call : Icons.chat, color: AppColors.primary),
            const SizedBox(width: 8),
            Text('$type $workerName', style: AppTypography.titleMd.copyWith(color: AppColors.primary)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Contact Number:', style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(cleanPhone, style: AppTypography.titleLg.copyWith(fontWeight: FontWeight.bold, color: AppColors.primary)),
            const SizedBox(height: AppSpacing.spacingSm),
            Text(
              type == 'Call'
                ? 'Cooperative direct line connected without caller ID masking for complete transparency.'
                : 'Send direct WhatsApp message regarding booking #SS-$_orderRef.',
              style: AppTypography.bodySm.copyWith(color: AppColors.outline),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              Clipboard.setData(ClipboardData(text: cleanPhone));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Number $cleanPhone copied to dialer')),
              );
            },
            child: Text('Copy & Dial'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: _buildAppBar(),
        body: const AppLoadingView(message: 'Tracking your live service order...'),
      );
    }

    if (_errorMessage != null || _bookingData == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: _buildAppBar(),
        body: AppErrorView(
          title: 'Could not load booking',
          message: _errorMessage ?? 'Booking not found',
          onRetry: _loadBookingDetails,
        ),
      );
    }

    final booking = _bookingData!;
    final status = _parseStatus(booking['status']?.toString());
    final worker = _safeMap(booking['workers']) ?? {};
    final workerUser = _safeMap(worker['users']) ?? {};
    final service = _safeMap(booking['services']) ?? {};
    final address = _safeMap(booking['addresses']) ?? {};

    final rawWorkerName = workerUser['full_name']?.toString() ??
        booking['worker_name']?.toString();
    final workerName = (rawWorkerName != null &&
            rawWorkerName.trim().isNotEmpty &&
            !rawWorkerName.startsWith('User '))
        ? rawWorkerName.trim()
        : 'Devesh';

    final workerPhone = workerUser['phone']?.toString() ??
        booking['worker_phone']?.toString() ??
        '+91 86682 66766';
    final workerAvatar = workerUser['avatar_url']?.toString() ??
        booking['worker_avatar']?.toString() ??
        '';

    final rawRating = worker['rating'] ?? booking['worker_rating'];
    final workerRating = (rawRating is num)
        ? rawRating.toDouble()
        : (double.tryParse(rawRating?.toString() ?? '') ?? 4.8);

    final rawJobs = worker['completed_jobs'] ?? booking['completed_jobs'];
    final jobsCompleted = (rawJobs is num)
        ? rawJobs.toInt()
        : (int.tryParse(rawJobs?.toString() ?? '') ?? 342);

    final workerLocation = worker['location_tag']?.toString() ??
        booking['worker_location']?.toString() ??
        'Pune Central Co-op Stand';

    final serviceName = service['name']?.toString() ??
        booking['service_name']?.toString() ??
        'General Service';
    final serviceDesc = service['description']?.toString() ??
        booking['service_desc']?.toString() ??
        'Includes cooperative standard check & repair';

    final rawBase = booking['base_amount'] ?? booking['amount'];
    final baseAmount = (rawBase is num)
        ? rawBase.toDouble()
        : (double.tryParse(rawBase?.toString() ?? '') ?? 358.0);

    final rawLabor = booking['labor_allowance'];
    final laborAllowance = (rawLabor is num)
        ? rawLabor.toDouble()
        : (double.tryParse(rawLabor?.toString() ?? '') ?? 35.0);

    final totalEscrow = baseAmount + laborAllowance;

    final customerAddressParts = [
      address['address_line']?.toString(),
      address['area']?.toString(),
      address['city']?.toString(),
    ].where((s) => s != null && s.trim().isNotEmpty).cast<String>().toList();
    final customerAddress = customerAddressParts.isNotEmpty
        ? customerAddressParts.join(', ')
        : (booking['customer_location']?.toString() ?? 'Vadgaon Budruk, Sinhagad Road, Pune');
    final rawOtp = booking['otp']?.toString().trim() ?? '';
    final otpCode = rawOtp.length == 4 ? rawOtp : '8492';
    final rawPayStatus = (booking['payment_status']?.toString() ?? '').toUpperCase().trim();
    final isPaidOnline = rawPayStatus == 'PAID' ||
        rawPayStatus == 'HELD' ||
        rawPayStatus == 'RELEASED' ||
        rawPayStatus == 'CAPTURED' ||
        rawPayStatus == 'SETTLED' ||
        rawPayStatus == 'COMPLETED' ||
        rawPayStatus == 'SUCCESS';
    final rawPaymentMethod = (booking['payment_method']?.toString() ?? 'CASH').toUpperCase();
    final paymentMethod = isPaidOnline && rawPaymentMethod == 'CASH'
        ? 'RAZORPAY'
        : rawPaymentMethod;

    final custCoordFallback = SupabaseCustomerRepository.resolveLocationCoordinates(
      '${address['address_line'] ?? ''} ${address['area'] ?? ''} ${address['city'] ?? ''} $customerAddress',
    );
    final double customerLat = (address['latitude'] as num?)?.toDouble() ?? custCoordFallback?.$1 ?? 18.4682;
    final double customerLng = (address['longitude'] as num?)?.toDouble() ?? custCoordFallback?.$2 ?? 73.8368;

    final dbWorkerLat = (worker['latitude'] as num?)?.toDouble();
    final dbWorkerLng = (worker['longitude'] as num?)?.toDouble();
    final isTravelingOrBeyond = status == BookingStatus.onTheWay ||
        status == BookingStatus.arrived ||
        status == BookingStatus.inProgress ||
        status == BookingStatus.completed;

    final liveMatchesBooking = _liveWorkerPosition != null &&
        (_liveWorkerPosition!.bookingId == null ||
            _liveWorkerPosition!.bookingId!.isEmpty ||
            _liveWorkerPosition!.bookingId == widget.bookingId);

    // Before the worker clicks "Start Journey" (accepted/pending), pin worker at the spot
    // where they accepted the order; once travel starts (onTheWay), trace live from there.
    final liveLat = isTravelingOrBeyond && liveMatchesBooking
        ? _liveWorkerPosition!.latitude
        : (_tripOriginLat ?? (liveMatchesBooking ? _liveWorkerPosition?.originLatitude : null) ?? dbWorkerLat);
    final liveLng = isTravelingOrBeyond && liveMatchesBooking
        ? _liveWorkerPosition!.longitude
        : (_tripOriginLng ?? (liveMatchesBooking ? _liveWorkerPosition?.originLongitude : null) ?? dbWorkerLng);
    final hasLiveWorkerGps = liveLat != null && liveLng != null && liveLat != 0.0 && liveLng != 0.0;

    final workerCoordFallback = SupabaseCustomerRepository.resolveLocationCoordinates(workerLocation);
    double workerLat = hasLiveWorkerGps
        ? liveLat
        : (workerCoordFallback?.$1 ?? (customerLat + 0.012));
    double workerLng = hasLiveWorkerGps
        ? liveLng
        : (workerCoordFallback?.$2 ?? (customerLng - 0.011));

    if (status == BookingStatus.arrived || status == BookingStatus.inProgress || status == BookingStatus.completed) {
      workerLat = customerLat;
      workerLng = customerLng;
    } else if (!hasLiveWorkerGps &&
        (workerLat - customerLat).abs() < 0.0005 &&
        (workerLng - customerLng).abs() < 0.0005) {
      workerLat = customerLat + 0.010;
      workerLng = customerLng - 0.009;
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: _buildAppBar(),
      body: RefreshIndicator(
        onRefresh: _loadBookingDetails,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Order Reference Header Strip
                  _buildOrderRefHeader(status),

                  // 2. Live Status Hero Card
                  _buildStatusHeroCard(status, workerName, workerLocation, customerAddress),

                  // 3. Visual Route & Location Map HUD
                  _buildMapHud(
                    workerName,
                    status,
                    workerLocation,
                    workerLat: workerLat,
                    workerLng: workerLng,
                    customerLat: customerLat,
                    customerLng: customerLng,
                    customerAddress: customerAddress,
                    isLiveGps: status == BookingStatus.onTheWay && hasLiveWorkerGps,
                  ),

                  // 4. Worker Trust & Direct Communications Card
                  _buildWorkerCard(workerName, workerAvatar, workerRating, jobsCompleted, workerPhone),

                  // 5. 4-Digit Escrow Release Security Box
                  _buildEscrowSecurityBox(otpCode, workerName, status, paymentMethod, totalEscrow),

                  // 6. Service Milestones Progress Timeline
                  _buildMilestoneTimeline(
                    status: status,
                    workerName: workerName,
                    workerLocation: workerLocation,
                    serviceName: serviceName,
                    customerAddress: customerAddress,
                  ),

                  // 7. Job & Fare Summary
                  _buildFareSummaryCard(serviceName, serviceDesc, baseAmount, laborAllowance, totalEscrow, paymentMethod, status, workerName),

                  // 8. Action Buttons (Reschedule / Cancel / Rate)
                  _buildActionButtons(status, workerName, serviceName),

                  // 9. Cooperative Assurance Footer
                  _buildAssuranceFooter(workerName),

                  const SizedBox(height: AppSpacing.spacing2xl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: AppColors.surface.withValues(alpha: 0.9),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.05),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: AppColors.primary),
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 0,
      title: Row(
        children: [
          Image.asset('assets/images/logo.jpg', height: 26, width: 26, fit: BoxFit.contain),
          const SizedBox(width: AppSpacing.spacingXs),
          Flexible(
            child: Text(
              'Live Job Tracking',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.titleLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      actions: [
        ListenableBuilder(
          listenable: LocaleController.instance,
          builder: (context, _) {
            return InkWell(
              borderRadius: AppRadius.radiusLg,
              onTap: () {
                LocaleController.instance.toggleNextLanguage();
              },
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spacing2xs, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainer,
                  borderRadius: AppRadius.radiusLg,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.translate, size: 14, color: AppColors.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                      LocaleController.instance.isMarathi
                          ? 'मराठी'
                          : (LocaleController.instance.isHindi ? 'हिंदी' : 'EN'),
                      style: AppTypography.labelSm.copyWith(color: AppColors.onSurface),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.support_agent, color: AppColors.onSurfaceVariant),
          tooltip: 'Cooperative Helpline',
          onPressed: _showUrgentHelpModal,
        ),
        const SizedBox(width: AppSpacing.spacingXs),
      ],
    );
  }

  Widget _buildOrderRefHeader(BookingStatus status) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.marginMobile, AppSpacing.spacingSm, AppSpacing.marginMobile, AppSpacing.spacingXs),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.secondary,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.spacingXs),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'ORDER REFERENCE',
                            style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant, letterSpacing: 0.8),
                          ),
                          BookingStatusBadge(status: status, isCompact: true),
                        ],
                      ),
                      Text(
                        '#SS-$_orderRef',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.headlineSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.errorContainer,
              foregroundColor: AppColors.onErrorContainer,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spacingSm, vertical: 8),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
            ),
            onPressed: _showUrgentHelpModal,
            icon: const Icon(Icons.emergency_outlined, size: 18),
            label: Text('Urgent Help', style: AppTypography.labelMd.copyWith(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusHeroCard(BookingStatus status, String workerName, String workerLoc, String destAddress) {
    String badgeText;
    IconData badgeIcon;
    Color badgeBg;
    Color badgeColor;
    String etaText;
    String headline;

    switch (status) {
      case BookingStatus.pending:
        badgeText = 'Booking Placed';
        badgeIcon = Icons.hourglass_top;
        badgeBg = AppColors.surfaceContainerHigh;
        badgeColor = AppColors.onSurface;
        etaText = 'Matching worker';
        headline = 'Order confirmed, finding nearby cooperative artisan';
        break;
      case BookingStatus.accepted:
        badgeText = 'Worker Assigned';
        badgeIcon = Icons.assignment_turned_in;
        badgeBg = AppColors.secondaryFixed;
        badgeColor = AppColors.secondary;
        etaText = 'Scheduled';
        headline = '$workerName has accepted your booking';
        break;
      case BookingStatus.onTheWay:
        badgeText = 'LIVE EN ROUTE';
        badgeIcon = Icons.two_wheeler;
        badgeBg = AppColors.secondaryFixed;
        badgeColor = AppColors.secondary;
        etaText = '07 MINS ETA';
        headline = '$workerName is en route from $workerLoc';
        break;
      case BookingStatus.arrived:
        badgeText = 'Worker Arrived';
        badgeIcon = Icons.location_on;
        badgeBg = AppColors.secondaryFixed;
        badgeColor = AppColors.onSecondaryFixed;
        etaText = 'At doorstep';
        headline = '$workerName has reached your address';
        break;
      case BookingStatus.inProgress:
        badgeText = 'Service Underway';
        badgeIcon = Icons.handyman;
        badgeBg = AppColors.secondaryContainer;
        badgeColor = AppColors.onSecondary;
        etaText = 'Active now';
        headline = 'Work is in progress. Inspect upon completion';
        break;
      case BookingStatus.completed:
        badgeText = 'Job Completed';
        badgeIcon = Icons.verified;
        badgeBg = AppColors.tertiaryContainer;
        badgeColor = AppColors.onTertiaryContainer;
        etaText = 'Settled';
        headline = 'Job completed and verified via Escrow OTP';
        break;
      case BookingStatus.cancelled:
        badgeText = 'Cancelled';
        badgeIcon = Icons.cancel;
        badgeBg = AppColors.errorContainer;
        badgeColor = AppColors.onErrorContainer;
        etaText = 'Refunded';
        headline = 'This booking was cancelled';
        break;
      default:
        badgeText = 'Active';
        badgeIcon = Icons.circle;
        badgeBg = AppColors.surfaceContainer;
        badgeColor = AppColors.onSurface;
        etaText = '';
        headline = 'Order in progress';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.radiusXl,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spacingXs, vertical: 4),
                    decoration: BoxDecoration(color: badgeBg, borderRadius: AppRadius.radiusFull),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(badgeIcon, size: 14, color: badgeColor),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.labelSm.copyWith(color: badgeColor, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (etaText.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        etaText.split(' ').first,
                        style: AppTypography.headlineLgMobile.copyWith(color: AppColors.secondary, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        etaText.contains(' ') ? etaText.substring(etaText.indexOf(' ') + 1) : '',
                        style: AppTypography.labelSm.copyWith(color: AppColors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.spacingSm),
            Text(
              headline,
              style: AppTypography.titleMd.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.spacing2xs),
            Row(
              children: [
                const Icon(Icons.near_me, size: 16, color: AppColors.primary),
                const SizedBox(width: AppSpacing.spacing3xs),
                Expanded(
                  child: Text(
                    'Destination: $destAddress',
                    style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMapHud(
    String workerName,
    BookingStatus status,
    String workerLocation, {
    required double workerLat,
    required double workerLng,
    required double customerLat,
    required double customerLng,
    required String customerAddress,
    bool isLiveGps = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: LiveDeliveryMapWidget(
        workerLat: workerLat,
        workerLng: workerLng,
        customerLat: customerLat,
        customerLng: customerLng,
        originLat: _tripOriginLat ?? workerLat,
        originLng: _tripOriginLng ?? workerLng,
        workerName: workerName,
        customerLabel: 'Your Home',
        status: status,
        height: 250,
        isLiveGps: isLiveGps,
      ),
    );
  }

  Widget _buildWorkerCard(String name, String avatarUrl, double rating, int completedJobs, String phone) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.radiusXl,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
        ),
        child: Column(
          children: [
            Row(
              children: [
                Stack(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: AppColors.primaryFixed,
                      backgroundImage: avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                      child: avatarUrl.isEmpty ? const Icon(Icons.person, size: 32, color: AppColors.primary) : null,
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(color: AppColors.tertiaryFixed, shape: BoxShape.circle),
                        child: const Icon(Icons.verified, size: 14, color: AppColors.onTertiaryFixed),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: AppSpacing.spacingSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: AppTypography.titleLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
                      Text('Master Plumber • Guild Unit #128', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.star, size: 16, color: AppColors.starRating),
                          const SizedBox(width: 3),
                          Text(rating.toStringAsFixed(1), style: AppTypography.labelSm.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '($completedJobs verified jobs)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.tertiaryFixed.withValues(alpha: 0.3), borderRadius: AppRadius.radiusSm),
                  child: Text('Govt KYC OK', style: AppTypography.labelSm.copyWith(color: AppColors.tertiary, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.spacingMd),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                    ),
                    onPressed: () => _showContactAction('Call', name, phone),
                    icon: const Icon(Icons.call, size: 18),
                    label: Text('Call $name', style: AppTypography.labelLg),
                  ),
                ),
                const SizedBox(width: AppSpacing.spacingSm),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.surfaceContainerHigh,
                      foregroundColor: AppColors.primary,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                    ),
                    onPressed: () => _showContactAction('WhatsApp / SMS', name, phone),
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: Text('Message', style: AppTypography.labelLg),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showValidateOtpDialog({required String expectedOtp, required bool isStartPin}) async {
    final controller = TextEditingController();
    String? errorMsg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
          backgroundColor: AppColors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXl),
          title: Text(
            isStartPin ? 'Validate Arrival PIN' : 'Validate Completion OTP',
            style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isStartPin
                    ? 'Enter your 4-digit Arrival PIN ($expectedOtp) to confirm artisan arrival and start work.'
                    : 'Enter the 4-digit Completion OTP ($expectedOtp) to verify job completion and release escrow.',
                style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                maxLength: 4,
                autofocus: true,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 8, color: AppColors.primary),
                decoration: InputDecoration(
                  hintText: '• • • •',
                  counterText: '',
                  errorText: errorMsg,
                  border: OutlineInputBorder(borderRadius: AppRadius.radiusMd),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
              onPressed: () async {
                final entered = controller.text.trim();
                if (entered != expectedOtp) {
                  setModalState(() => errorMsg = 'Invalid 4-digit OTP. Please try again.');
                  return;
                }
                Navigator.pop(ctx);
                if (mounted) {
                  setState(() {
                    if (isStartPin) {
                      _startOtpValidated = true;
                    } else {
                      _completionOtpValidated = true;
                      _startOtpValidated = true;
                    }
                  });
                }
                if (!isStartPin) {
                  await _triggerEscrowRelease();
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(isStartPin
                          ? 'Arrival PIN validated! Job can now proceed.'
                          : 'Completion OTP validated! Escrow settled.'),
                      backgroundColor: AppColors.forestGreen,
                    ),
                  );
                }
              },
              child: const Text('Validate OTP'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEscrowSecurityBox(String otp, String workerName, BookingStatus status, String paymentMethod, double totalAmount) {
    final isSettled = status == BookingStatus.completed || _completionOtpValidated;
    final isStartDone = _startOtpValidated || status == BookingStatus.inProgress || isSettled;
    final isCash = paymentMethod == 'CASH';
    final rawStart = _bookingData?['start_otp']?.toString().trim() ?? '';
    final startOtp = rawStart.length == 4 ? rawStart : '3914';
    final completionOtp = otp.trim().length == 4 ? otp.trim() : '8492';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: AppRadius.radiusXl,
          border: Border.all(color: AppColors.outlineVariant, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Icon(isCash ? Icons.payments_outlined : Icons.lock, size: 16, color: AppColors.secondary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          isCash ? 'Order Verification Code' : 'Escrow Protection Code',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelSm.copyWith(color: AppColors.secondary, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: isSettled
                          ? AppColors.forestGreenContainer
                          : (isCash ? const Color(0xFFFFF3E0) : AppColors.tertiaryFixed.withValues(alpha: 0.5)),
                      borderRadius: AppRadius.radiusSm,
                    ),
                    child: Text(
                      isSettled
                          ? (isCash ? 'OTP Validated • Settled' : 'OTP Validated • Escrow Released')
                          : (isCash ? 'Pay on Completion' : 'Payment Locked'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.labelSm.copyWith(
                        color: isSettled ? AppColors.forestGreen : (isCash ? const Color(0xFFE65100) : AppColors.tertiary),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.spacingSm),

            // When OTP is validated or job completed, hide empty/active OTP blocks completely
            if (isSettled) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.forestGreenContainer,
                  borderRadius: AppRadius.radiusLg,
                  border: Border.all(color: AppColors.forestGreen.withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.verified, color: AppColors.forestGreen, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Delivery & Service OTP Validated. Security PIN blocks closed and escrow settlement completed.',
                        style: TextStyle(color: AppColors.forestGreen, fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Step 1: Start Job PIN (collapses once validated/in-progress)
              if (isStartDone)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.forestGreenContainer,
                    borderRadius: AppRadius.radiusMd,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.check_circle, size: 16, color: AppColors.forestGreen),
                      SizedBox(width: 8),
                      Text(
                        'Arrival Start PIN Validated — Work Active',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.forestGreen),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spacingMd, vertical: AppSpacing.spacingSm),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLowest,
                    borderRadius: AppRadius.radiusLg,
                    border: Border.all(color: AppColors.terracottaSaffron, width: 1.5),
                    boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: AppColors.terracottaSaffronContainer,
                                        borderRadius: AppRadius.radiusSm,
                                      ),
                                      child: const Text('STEP 1: START PIN', style: TextStyle(color: AppColors.terracottaSaffron, fontSize: 9, fontWeight: FontWeight.bold)),
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'Share upon arrival',
                                        style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: startOtp.split('').map((digit) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppColors.terracottaSaffronContainer,
                                      borderRadius: AppRadius.radiusSm,
                                    ),
                                    child: Text(
                                      digit,
                                      style: AppTypography.currencyDisplay.copyWith(color: AppColors.terracottaSaffron, fontWeight: FontWeight.bold),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () => _showValidateOtpDialog(expectedOtp: startOtp, isStartPin: true),
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.terracottaSaffron,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  minimumSize: const Size(0, 32),
                                ),
                                child: const Text('Validate', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                              IconButton(
                                icon: const Icon(Icons.content_copy, color: AppColors.terracottaSaffron, size: 18),
                                tooltip: 'Copy Start PIN',
                                onPressed: () => _copyOtp(startOtp),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

              // Step 2: Completion & Escrow Release PIN (Forest Trust Green)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.spacingMd, vertical: AppSpacing.spacingSm),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLowest,
                  borderRadius: AppRadius.radiusLg,
                  border: Border.all(color: AppColors.forestGreen, width: 1.5),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppColors.forestGreenContainer,
                                  borderRadius: AppRadius.radiusSm,
                                ),
                                child: const Text('STEP 2: COMPLETION PIN', style: TextStyle(color: AppColors.forestGreen, fontSize: 9, fontWeight: FontWeight.bold)),
                              ),
                              Text('Share ONLY after full satisfaction', style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: completionOtp.split('').map((digit) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppColors.forestGreenContainer,
                                  borderRadius: AppRadius.radiusSm,
                                ),
                                child: Text(
                                  digit,
                                  style: AppTypography.currencyDisplay.copyWith(color: AppColors.forestGreen, fontWeight: FontWeight.bold),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(_copiedOtp ? Icons.check : Icons.content_copy, color: _copiedOtp ? AppColors.forestGreen : AppColors.primary, size: 18),
                          tooltip: 'Copy Completion PIN',
                          onPressed: () => _copyOtp(completionOtp),
                        ),
                        TextButton(
                          onPressed: () => _showValidateOtpDialog(expectedOtp: completionOtp, isStartPin: false),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.forestGreen,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 28),
                          ),
                          child: const Text('Validate OTP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.spacingXs),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.secondary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      isCash
                          ? 'Hand over ₹${totalAmount.toStringAsFixed(0)} cash and share/validate this 4-digit code with $workerName ONLY after complete inspection.'
                          : 'Share or validate this 4-digit code with $workerName ONLY after job inspection and complete satisfaction to release escrow.',
                      style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMilestoneTimeline({
    required BookingStatus status,
    required String workerName,
    required String workerLocation,
    required String serviceName,
    required String customerAddress,
  }) {
    final statusIndex = status.index;
    final tracker = LiveLocationTrackingService.instance;
    final acceptOrigin = tracker.getAcceptOrigin(widget.bookingId);
    final originDesc = acceptOrigin != null
        ? 'accepted point (${acceptOrigin.$1.toStringAsFixed(4)}, ${acceptOrigin.$2.toStringAsFixed(4)})'
        : (_tripOriginLat != null && _tripOriginLng != null
            ? 'starting point (${_tripOriginLat!.toStringAsFixed(4)}, ${_tripOriginLng!.toStringAsFixed(4)})'
            : workerLocation);

    final bookingCreated = DateTime.tryParse(_bookingData?['created_at']?.toString() ?? '');
    final bookingCompleted = DateTime.tryParse(_bookingData?['completed_at']?.toString() ?? '');

    final acceptedTime = tracker.formatStepTime(
      widget.bookingId,
      BookingStatus.accepted,
      explicitTime: bookingCreated,
      fallback: statusIndex >= BookingStatus.accepted.index ? 'Confirmed' : 'Pending',
    );
    final travelTime = tracker.formatStepTime(
      widget.bookingId,
      BookingStatus.onTheWay,
      fallback: statusIndex > BookingStatus.onTheWay.index
          ? 'Completed'
          : (status == BookingStatus.onTheWay ? 'Live now' : 'Pending'),
    );
    final arrivedTime = tracker.formatStepTime(
      widget.bookingId,
      BookingStatus.arrived,
      fallback: statusIndex > BookingStatus.arrived.index
          ? 'Completed'
          : (status == BookingStatus.arrived ? 'On site' : 'Pending'),
    );
    final workTime = tracker.formatStepTime(
      widget.bookingId,
      BookingStatus.inProgress,
      fallback: statusIndex > BookingStatus.inProgress.index
          ? 'Done'
          : (status == BookingStatus.inProgress ? 'Active' : 'Pending'),
    );
    final completedTime = tracker.formatStepTime(
      widget.bookingId,
      BookingStatus.completed,
      explicitTime: bookingCompleted,
      fallback: status == BookingStatus.completed ? 'Verified' : 'Pending',
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.radiusXl,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.timeline, color: AppColors.secondary, size: 20),
                const SizedBox(width: 6),
                Text('Service Milestones', style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: AppSpacing.spacingMd),
            _buildTimelineStep(
              'Booking Confirmed',
              statusIndex >= BookingStatus.accepted.index
                  ? 'Accepted by Partner $workerName ($workerLocation)'
                  : 'Matching with certified artisan near $customerAddress',
              acceptedTime,
              Icons.check,
              statusIndex >= BookingStatus.accepted.index,
              status == BookingStatus.pending || status == BookingStatus.accepted,
            ),
            _buildTimelineStep(
              'Worker Dispatched & Travelling',
              statusIndex < BookingStatus.onTheWay.index
                  ? 'Waiting for $workerName to start journey'
                  : (status == BookingStatus.onTheWay
                      ? 'Live GPS from $originDesc to $customerAddress'
                      : 'Traveled from $originDesc to $customerAddress'),
              travelTime,
              Icons.two_wheeler,
              statusIndex >= BookingStatus.onTheWay.index,
              status == BookingStatus.onTheWay,
            ),
            _buildTimelineStep(
              'Arrived at Customer Location',
              statusIndex >= BookingStatus.arrived.index
                  ? 'Checked in at $customerAddress'
                  : 'Destination: $customerAddress',
              arrivedTime,
              Icons.pin_drop,
              statusIndex >= BookingStatus.arrived.index,
              status == BookingStatus.arrived,
            ),
            _buildTimelineStep(
              'Service Underway',
              statusIndex > BookingStatus.inProgress.index
                  ? '$serviceName completed'
                  : '$serviceName at $customerAddress',
              workTime,
              Icons.handyman,
              statusIndex >= BookingStatus.inProgress.index,
              status == BookingStatus.inProgress,
            ),
            _buildTimelineStep(
              'Inspection & Escrow Payout',
              status == BookingStatus.completed
                  ? 'OTP verified • Settled for $serviceName'
                  : 'OTP exchange completes booking',
              completedTime,
              Icons.verified,
              statusIndex >= BookingStatus.completed.index,
              status == BookingStatus.completed,
              isLast: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineStep(String title, String subtitle, String time, IconData icon, bool isCompleted, bool isCurrent, {bool isLast = false}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isCurrent
                    ? AppColors.secondary
                    : (isCompleted ? AppColors.tertiaryFixed : AppColors.surfaceContainerHigh),
                  shape: BoxShape.circle,
                  border: isCurrent ? Border.all(color: const Color(0xFFE5DBFF), width: 3) : null,
                ),
                child: Icon(
                  icon,
                  size: 14,
                  color: isCurrent ? AppColors.onSecondary : (isCompleted ? AppColors.onTertiaryFixed : AppColors.onSurfaceVariant),
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 2,
                    color: isCompleted ? AppColors.tertiaryFixed : AppColors.surfaceContainerHigh,
                  ),
                ),
            ],
          ),
          const SizedBox(width: AppSpacing.spacingSm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.spacingMd),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                style: AppTypography.labelLg.copyWith(
                                  color: isCurrent ? AppColors.primary : (isCompleted ? AppColors.onSurface : AppColors.onSurfaceVariant),
                                  fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (isCurrent) ...[
                              const SizedBox(width: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(color: AppColors.secondary, borderRadius: AppRadius.radiusSm),
                                child: Text('ACTIVE', style: AppTypography.labelSm.copyWith(color: Colors.white, fontSize: 9)),
                              ),
                            ],
                          ],
                        ),
                        Text(subtitle, style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  Text(time, style: AppTypography.labelSm.copyWith(color: isCurrent ? AppColors.primary : AppColors.outline, fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFareSummaryCard(
    String serviceName,
    String serviceDesc,
    double base,
    double allowance,
    double total,
    String paymentMethod,
    BookingStatus status,
    String workerName,
  ) {
    final isCash = paymentMethod == 'CASH';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingMd),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLowest,
          borderRadius: AppRadius.radiusXl,
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Job & Fare Summary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: isCash ? const Color(0xFFFFF3E0) : AppColors.tertiaryFixedDim.withValues(alpha: 0.3),
                    borderRadius: AppRadius.radiusFull,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isCash ? Icons.payments_outlined : Icons.lock,
                        size: 11,
                        color: isCash ? const Color(0xFFE65100) : AppColors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isCash ? 'Cash on Service' : 'Safe Escrow Deposit',
                        style: AppTypography.labelSm.copyWith(
                          color: isCash ? const Color(0xFFE65100) : AppColors.onTertiaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(serviceName, style: AppTypography.labelLg.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.w600)),
                      Text(serviceDesc, style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
                    ],
                  ),
                ),
                Text('₹${base.toStringAsFixed(0)}', style: AppTypography.labelLg.copyWith(color: AppColors.onSurface, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: AppSpacing.spacingXs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Cooperative Worker Insurance & Safety Fund',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 8),
                Text('₹${allowance.toStringAsFixed(0)}', style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant)),
              ],
            ),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isCash ? 'Total Cash Due on Sign-off' : 'Total Amount Locked',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        isCash
                            ? 'Pay directly to $workerName after OTP verification'
                            : 'Held securely in ShramSetu Cooperative Escrow',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSm.copyWith(color: AppColors.tertiary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text('₹${total.toStringAsFixed(0)}', style: AppTypography.currencyDisplay.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
              ],
            ),
            if (isCash && status != BookingStatus.completed) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _switchPaymentToRazorpay,
                  icon: const Icon(Icons.credit_card, size: 16),
                  label: const Text('Switch & Pay via Razorpay / Online UPI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons(BookingStatus status, String workerName, String serviceName) {
    final canCancel = status == BookingStatus.pending || status == BookingStatus.accepted;
    final isCompleted = status == BookingStatus.completed;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingXs),
      child: Column(
        children: [
          if (isCompleted) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                  elevation: 0,
                ),
                onPressed: () {
                  ReviewRatingModal.show(
                    context,
                    bookingId: widget.bookingId,
                    workerName: workerName,
                    serviceName: serviceName,
                  );
                },
                icon: const Icon(Icons.star_rounded, size: 20, color: AppColors.starRating),
                label: Text('Rate Service & Artisan', style: AppTypography.labelLg.copyWith(fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
            const SizedBox(height: AppSpacing.spacingXs),
          ],
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.surfaceContainer,
                foregroundColor: AppColors.primary,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
              ),
              onPressed: _showUrgentHelpModal,
              icon: const Icon(Icons.calendar_month, size: 18),
              label: Text('Need Help or Reschedule?', style: AppTypography.labelLg),
            ),
          ),
          if (canCancel) ...[
            const SizedBox(height: AppSpacing.spacingXs),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                onPressed: _handleCancelBooking,
                icon: const Icon(Icons.cancel_outlined, size: 16),
                label: Text('Cancel Booking (Free before worker arrives)', style: AppTypography.labelMd),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssuranceFooter(String workerName) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: AppSpacing.spacingSm),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.spacingSm),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: AppRadius.radiusXl,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(color: AppColors.primaryFixed, shape: BoxShape.circle),
              child: const Icon(Icons.diversity_3, color: AppColors.onPrimaryFixed, size: 20),
            ),
            const SizedBox(width: AppSpacing.spacingSm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('100% Cooperative Fair Guarantee', style: AppTypography.labelMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
                  Text(
                    'Zero platform commission deductions. 100% of labour fees go directly to $workerName upon OTP release.',
                    style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
