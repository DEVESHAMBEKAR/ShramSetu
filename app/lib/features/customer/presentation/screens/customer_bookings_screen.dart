import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/utils/order_id_formatter.dart';
import '../../../../core/models/booking_status.dart';
import '../../../../core/models/communication_models.dart';
import '../../../../core/models/voice_call_models.dart';
import '../../../../core/services/in_app_voice_call_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import 'customer_live_tracking_screen.dart';
import 'customer_booking_detail_screen.dart';
import '../widgets/review_rating_modal.dart';
import '../../../../core/localization/locale_controller.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../shared/widgets/app_card.dart';
import '../../../../shared/widgets/booking_status_badge.dart';
import '../../../../shared/widgets/state_views.dart';

class CustomerBookingsScreen extends StatefulWidget {
  final VoidCallback? onExploreServices;
  const CustomerBookingsScreen({super.key, this.onExploreServices});

  @override
  State<CustomerBookingsScreen> createState() => _CustomerBookingsScreenState();
}

class _CustomerBookingsScreenState extends State<CustomerBookingsScreen> {
  int _selectedTab = 0; // 0: Active, 1: Past
  List<Map<String, dynamic>>? _bookings;
  bool _isLoading = true;
  String? _errorMessage;
  StreamSubscription<List<Map<String, dynamic>>>? _bookingsSub;

  @override
  void initState() {
    super.initState();
    _subscribeBookings();
  }

  @override
  void dispose() {
    _bookingsSub?.cancel();
    super.dispose();
  }

  void _subscribeBookings() {
    _bookingsSub?.cancel();
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    _bookingsSub = DI.customerRepo.watchCustomerBookings().listen(
      (data) {
        if (mounted) {
          setState(() {
            _bookings = data;
            _isLoading = false;
          });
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

  Future<void> _refreshBookings() async {
    try {
      final data = await DI.customerRepo.getCustomerBookings();
      if (mounted) {
        setState(() {
          _bookings = data;
          _isLoading = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = e.toString());
      }
    }
  }

  Future<void> _openBookingDetail(Map<String, dynamic> booking) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CustomerBookingDetailScreen(booking: booking),
      ),
    );
    _refreshBookings();
  }

  void _openLiveTracking(String bookingId) {
    if (bookingId.trim().isNotEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CustomerLiveTrackingScreen(bookingId: bookingId),
        ),
      );
    }
  }

  Map<String, dynamic>? _safeMap(dynamic val) {
    if (val is Map) return Map<String, dynamic>.from(val);
    if (val is List && val.isNotEmpty && val.first is Map) {
      return Map<String, dynamic>.from(val.first as Map);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final allBookings = _bookings ?? [];
    final activeBookings = allBookings.where((b) {
      final s = (b['status']?.toString() ?? '').toLowerCase();
      return s != 'completed' && s != 'cancelled' && s != 'rejected';
    }).toList();

    final pastBookings = allBookings.where((b) {
      final s = (b['status']?.toString() ?? '').toLowerCase();
      return s == 'completed' || s == 'cancelled' || s == 'rejected';
    }).toList();

    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        final currentList = _selectedTab == 0 ? activeBookings : pastBookings;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            automaticallyImplyLeading: false,
            titleSpacing: AppSpacing.marginMobile,
            title: Text(
              'My Bookings & Orders'.tr(),
              style: AppTypography.titleLg.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh, color: AppColors.primary),
                onPressed: _refreshBookings,
              ),
            ],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Segmented Tabs: Active Bookings vs Past Orders
                  Container(
                    width: double.infinity,
                    color: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: 8),
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLow,
                        borderRadius: AppRadius.radiusLg,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selectedTab = 0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _selectedTab == 0 ? Colors.white : Colors.transparent,
                                  borderRadius: AppRadius.radiusMd,
                                  boxShadow: _selectedTab == 0 ? [const BoxShadow(color: Colors.black12, blurRadius: 3)] : null,
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Active Orders'.tr(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.labelSm.copyWith(
                                          color: _selectedTab == 0 ? AppColors.primary : AppColors.outline,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: _selectedTab == 0 ? AppColors.primary : AppColors.surfaceContainerHigh,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${activeBookings.length}',
                                        style: TextStyle(
                                          color: _selectedTab == 0 ? Colors.white : AppColors.onSurfaceVariant,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selectedTab = 1),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _selectedTab == 1 ? Colors.white : Colors.transparent,
                                  borderRadius: AppRadius.radiusMd,
                                  boxShadow: _selectedTab == 1 ? [const BoxShadow(color: Colors.black12, blurRadius: 3)] : null,
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Past Orders'.tr(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.labelSm.copyWith(
                                          color: _selectedTab == 1 ? AppColors.primary : AppColors.outline,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: _selectedTab == 1 ? AppColors.primary : AppColors.surfaceContainerHigh,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${pastBookings.length}',
                                        style: TextStyle(
                                          color: _selectedTab == 1 ? Colors.white : AppColors.onSurfaceVariant,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.outlineVariant),

                  // Bookings Content
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _refreshBookings,
                      color: AppColors.secondary,
                      child: _buildBookingsBody(currentList),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBookingsBody(List<Map<String, dynamic>> currentList) {
    if (_isLoading && (_bookings == null || _bookings!.isEmpty)) {
      return const AppLoadingView(message: 'Loading your bookings...');
    }
    if (_errorMessage != null && (_bookings == null || _bookings!.isEmpty)) {
      return AppErrorView(
        title: 'Unable to Load Bookings',
        message: _errorMessage,
        onRetry: _refreshBookings,
      );
    }

    if (currentList.isEmpty) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 20),
          alignment: Alignment.center,
          child: AppEmptyView(
            icon: _selectedTab == 0 ? Icons.inventory_2_outlined : Icons.history_rounded,
            title: _selectedTab == 0 ? 'No active orders in progress' : 'No past orders yet',
            subtitle: _selectedTab == 0
                ? 'Book verified union artisans with zero commission and upfront pricing.'
                : 'Completed bookings and ratings history will be displayed here.',
            actionLabel: (_selectedTab == 0 && widget.onExploreServices != null)
                ? 'Explore Available Services'
                : null,
            onActionPressed: widget.onExploreServices,
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.marginMobile, vertical: 14),
      itemCount: currentList.length,
      separatorBuilder: (context, index) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        try {
          return _buildOrderCard(currentList[index], isPast: _selectedTab == 1);
        } catch (e) {
          final item = currentList[index];
          final bId = item['id']?.toString() ?? 'ID';
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadius.radiusXl,
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Order ${OrderIdFormatter.display(bId)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.labelMd.copyWith(fontWeight: FontWeight.bold)),
                      Text(item['service_name']?.toString() ?? 'Service Request', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTypography.bodySm),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.civicNavy,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(60, 36),
                  ),
                  onPressed: () => _openBookingDetail(item),
                  child: const Text('View'),
                ),
              ],
            ),
          );
        }
      },
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> booking, {required bool isPast}) {
    final bookingId = booking['id']?.toString() ?? '';
    final status = (booking['status']?.toString() ?? 'pending');
    final serviceData = _safeMap(booking['services']);
    final workerData = _safeMap(booking['workers']);
    final workerUserData = _safeMap(workerData?['users']);

    final serviceName = serviceData?['name']?.toString() ??
        booking['service_name']?.toString() ??
        'Service Request';
    final rawWorkerName = workerUserData?['full_name']?.toString() ??
        booking['worker_name']?.toString();
    final workerName = (rawWorkerName != null &&
            rawWorkerName.trim().isNotEmpty &&
            !rawWorkerName.startsWith('User '))
        ? rawWorkerName.trim()
        : 'Devesh';

    final rawRating = workerData?['rating'] ?? booking['worker_rating'];
    final workerRating = (rawRating is num)
        ? rawRating.toDouble()
        : (double.tryParse(rawRating?.toString() ?? '') ?? 0.0);
    final ratingDisplay = workerRating > 0 ? '${workerRating.toStringAsFixed(1)} ★' : 'New';

    final rawAmount = booking['base_amount'] ?? booking['amount'];
    final amount = (rawAmount is num)
        ? rawAmount.toDouble()
        : (double.tryParse(rawAmount?.toString() ?? '') ?? 358.0);

    final otp = booking['otp']?.toString() ?? '8492';
    final orderRef = OrderIdFormatter.format(bookingId);

    final bookingStatus = BookingStatus.fromDbString(status);
    final isLive = !isPast && status != 'completed' && status != 'cancelled' && status != 'rejected';
    final scheduledDate = booking['scheduled_date']?.toString() ?? 'Today';
    final scheduledTime = booking['scheduled_time']?.toString() ?? 'Standard Slot';

    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _openBookingDetail(booking),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
            // Top Row: Status Badge + Order Reference (wraps cleanly on narrow viewports)
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      BookingStatusBadge(status: bookingStatus, isCompact: true),
                      Text(
                        isLive ? 'Active Live Order'.tr() : 'Order History'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSm.copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceContainerLow,
                      borderRadius: AppRadius.radiusSm,
                    ),
                    child: Text(
                      '#$orderRef',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.outline,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 18),

            // Middle Row: Guild Avatar + Service & Artisan Info + Call Icon
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Stack(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLow,
                        borderRadius: AppRadius.radiusLg,
                        border: Border.all(color: AppColors.outlineVariant),
                      ),
                      child: const Icon(Icons.person, size: 24, color: AppColors.civicNavy),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        decoration: const BoxDecoration(
                          color: AppColors.civicNavy,
                          borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
                        ),
                        child: Text(
                          'GUILD',
                          textAlign: TextAlign.center,
                          style: AppTypography.labelSm.copyWith(color: Colors.white, fontSize: 7, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        serviceName,
                        style: AppTypography.labelLg.copyWith(color: AppColors.civicNavy, fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '$workerName • $ratingDisplay • Pune Central Co-op',
                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Slot: $scheduledDate ($scheduledTime)',
                        style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Builder(
                  builder: (context) {
                    final assignedWorkerId = workerData?['id']?.toString() ??
                        booking['worker_id']?.toString() ??
                        '';
                    final isConnectedCallReady = isLive &&
                        BookingCallEligibility.isConnectedBookingStatus(bookingStatus) &&
                        assignedWorkerId.trim().isNotEmpty;
                    if (!isConnectedCallReady) {
                      return IconButton(
                        icon: const Icon(Icons.call_outlined, color: AppColors.civicNavy),
                        tooltip: 'Helpline: 1800-266-9090',
                        onPressed: () {
                          Clipboard.setData(const ClipboardData(text: '1800-266-9090'));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Union Helpline: 1800-266-9090 copied to clipboard!'),
                              backgroundColor: AppColors.primary,
                            ),
                          );
                        },
                      );
                    }
                    return IconButton(
                      icon: const Icon(Icons.wifi_calling_3, color: Color(0xFF059669)),
                      tooltip: 'Call $workerName (Internet Data)',
                      onPressed: () {
                        final customerId = booking['customer_id']?.toString() ??
                            LocalStorageService.getString('active_customer_id') ??
                            LocalStorageService.getString('active_user_id') ??
                            'customer_caller';
                        final customerName = booking['customer_name']?.toString().trim().isNotEmpty == true
                            ? booking['customer_name'].toString().trim()
                            : 'Customer';
                        InAppVoiceCallService.instance.startConnectedCall(
                          context,
                          bookingId: bookingId,
                          bookingStatus: bookingStatus,
                          callerId: customerId,
                          callerName: customerName,
                          callerRole: CommunicationRole.customer,
                          calleeId: assignedWorkerId,
                          calleeName: workerName,
                          calleeRole: CommunicationRole.worker,
                          assignedWorkerId: assignedWorkerId,
                          serviceName: serviceName,
                        );
                      },
                    );
                  },
                ),
              ],
            ),

            if (isLive) ...[
              const SizedBox(height: 10),
              // Doorstep Escrow Release OTP Box
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.tertiaryContainer,
                  borderRadius: AppRadius.radiusLg,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock, size: 16, color: AppColors.onTertiaryContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Doorstep Release OTP'.tr(),
                            style: AppTypography.labelSm.copyWith(color: AppColors.onTertiaryContainer, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Share after service completion'.tr(),
                            style: AppTypography.bodySm.copyWith(color: AppColors.onTertiaryContainer, fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: AppRadius.radiusSm,
                      ),
                      child: Text(
                        otp,
                        style: AppTypography.titleMd.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),

            // Bottom Info & Action Row: Total Price + Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Total Amount'.tr(), style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10)),
                    Text(
                      '₹${amount.toStringAsFixed(0)}',
                      style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.outlineVariant),
                            shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            minimumSize: const Size(0, 36),
                          ),
                          onPressed: () => _openBookingDetail(booking),
                          icon: const Icon(Icons.receipt_long, size: 15, color: AppColors.civicNavy),
                          label: Text(
                            'Details'.tr(),
                            style: AppTypography.labelSm.copyWith(color: AppColors.civicNavy, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isLive)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.civicNavy,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              minimumSize: const Size(0, 36),
                              elevation: 0,
                            ),
                            onPressed: () => _openLiveTracking(bookingId),
                            icon: const Icon(Icons.navigation, size: 15, color: AppColors.terracottaSaffron),
                            label: Text('Track Partner'.tr(), style: AppTypography.labelSm.copyWith(fontWeight: FontWeight.bold)),
                          )
                        else if (status.toLowerCase() == 'completed')
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.surfaceContainerHigh,
                              foregroundColor: AppColors.primary,
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              minimumSize: const Size(0, 36),
                            ),
                            onPressed: () {
                              ReviewRatingModal.show(
                                context,
                                bookingId: bookingId,
                                workerName: workerName,
                                serviceName: serviceName,
                              );
                            },
                            icon: const Icon(Icons.star_rounded, size: 16, color: AppColors.starRating),
                            label: Text('Rate'.tr(), style: AppTypography.labelSm.copyWith(fontWeight: FontWeight.bold)),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
      ),
    );
  }
}
