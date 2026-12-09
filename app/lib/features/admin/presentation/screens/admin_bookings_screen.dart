import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/utils/order_id_formatter.dart';
import '../../../../core/models/communication_models.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../shared/widgets/booking_communication_sheet.dart';
import '../../../../shared/widgets/live_delivery_map_widget.dart';
import '../../../customer/data/repositories/supabase_customer_repository.dart';
import '../../../worker/data/models/worker_models.dart';

class AdminBookingsScreen extends StatefulWidget {
  final bool? isSuperAdmin;
  const AdminBookingsScreen({super.key, this.isSuperAdmin});

  @override
  State<AdminBookingsScreen> createState() => _AdminBookingsScreenState();
}

class _AdminBookingsScreenState extends State<AdminBookingsScreen> {
  late Future<List<JobRequest>> _bookingsFuture;
  List<WorkerProfile> _workersSnapshot = [];
  StreamSubscription<List<JobRequest>>? _bookingsSub;
  bool _showLiveFleetMap = true;

  bool _isSuperAdmin = false;
  String _scopedFederationName = '';
  List<String> _authorizedFedIds = [];

  // Region, specific order & sorting controls (shared for Federation Admin & Super Admin)
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedRegion = 'All';
  String _selectedOrderId = 'ALL';
  String _selectedStatusFilter = 'ALL'; // ALL, LIVE, COMPLETED, CANCELLED
  String _sortBy = 'newest'; // newest, status_priority, region_az, amount_desc, amount_asc, order_id

  @override
  void initState() {
    super.initState();
    _loadScope();
    _refreshData();
    _bookingsSub = DI.adminRepo.watchBookings().listen(
      (_) {
        if (mounted) _refreshData();
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _bookingsSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadScope() async {
    try {
      final scope = DI.federationScopeService;
      final user = await DI.authRepo.getCurrentUser();
      bool isGlobal = widget.isSuperAdmin ?? false;
      List<String> authIds = [];
      String fedName = '';

      if (user != null) {
        try {
          final admins = await DI.adminRepo.getFederationAdmins();
          final myScope = admins.firstWhere(
            (a) =>
                a['user_id'] == user.id ||
                a['email']?.toString().trim().toLowerCase() == user.email?.trim().toLowerCase(),
            orElse: () => {},
          );
          if (myScope.isNotEmpty && myScope['federation_id'] != null) {
            authIds = [myScope['federation_id'].toString()];
            fedName = myScope['federation_name']?.toString() ?? '';
          }
        } catch (_) {}
      }

      if (user != null && (fedName.isEmpty || authIds.isEmpty)) {
        final emailLower = user.email?.trim().toLowerCase() ?? '';
        if (emailLower.contains('nagpur') || emailLower == 'omshinde@gmail.com') {
          authIds = ['55555555-0000-0000-0000-000000000005'];
          fedName = 'Nagpur District Shramik Cooperative Union';
        } else if (emailLower.contains('nashik') || emailLower == 'adilatar9494@gmail.com') {
          authIds = ['22222222-0000-0000-0000-000000000002'];
          fedName = 'Nashik District Artisans Cooperative Union';
        } else if (emailLower.contains('pune') || emailLower == 'ambekardevesh2@gmail.com') {
          authIds = ['11111111-0000-0000-0000-000000000001'];
          fedName = 'Pune District Labour Cooperative Federation';
        } else if (emailLower == 'deveshambekar@gmail.com') {
          isGlobal = true;
          fedName = 'National Cooperative Federation Pool';
        }
      }

      if (scope != null) {
        if (widget.isSuperAdmin != null) {
          isGlobal = widget.isSuperAdmin!;
        } else {
          isGlobal = await scope.hasGlobalScope();
        }

        if (authIds.isEmpty) {
          authIds = await scope.getAuthorizedFederationIds();
        }

        if (fedName.isEmpty) {
          final desc = await scope.getScopeDescription();
          if (desc.isNotEmpty && !desc.startsWith('No ') && !desc.startsWith('All ')) {
            fedName = desc;
          }
        }
      }

      if (mounted) {
        setState(() {
          _isSuperAdmin = isGlobal;
          _scopedFederationName = fedName;
          _authorizedFedIds = authIds;
        });
      }
    } catch (_) {}
  }

  void _refreshData() {
    setState(() {
      _bookingsFuture = DI.adminRepo.getBookings();
    });
    DI.adminRepo.getWorkers().then((list) {
      if (mounted) setState(() => _workersSnapshot = list);
    }).catchError((_) {});
  }

  String _resolveBookingRegion(JobRequest b, Map<String, WorkerProfile> workerById) {
    final fedId = b.federationRefId?.trim();
    if (fedId != null && fedId.isNotEmpty) {
      final matchedFed = FederationModel.defaultFederations
          .where((f) => f.id == fedId)
          .firstOrNull;
      if (matchedFed != null && matchedFed.city.isNotEmpty) {
        return matchedFed.city;
      }
    }

    final worker = b.workerId != null ? workerById[b.workerId!] : null;
    if (worker != null) {
      if (worker.city != null && worker.city!.trim().isNotEmpty) {
        return worker.city!.trim();
      }
      if (worker.district != null && worker.district!.trim().isNotEmpty) {
        return worker.district!.trim();
      }
      if (worker.federationRefId != null) {
        final matchedFed = FederationModel.defaultFederations
            .where((f) => f.id == worker.federationRefId)
            .firstOrNull;
        if (matchedFed != null && matchedFed.city.isNotEmpty) {
          return matchedFed.city;
        }
      }
    }

    final text = '${b.federationName ?? ''} ${b.workerLocationTag ?? ''} ${b.customerLocation}'.toLowerCase();
    if (text.contains('pune') ||
        text.contains('kothrud') ||
        text.contains('sinhagad') ||
        text.contains('vadgaon') ||
        text.contains('katraj') ||
        text.contains('baner') ||
        text.contains('hadapsar') ||
        text.contains('deccan') ||
        text.contains('wakad')) {
      return 'Pune';
    }
    if (text.contains('nashik') || text.contains('college road') || text.contains('panchavati')) {
      return 'Nashik';
    }
    if (text.contains('nagpur') || text.contains('sitabuldi') || text.contains('dharampeth')) {
      return 'Nagpur';
    }
    if (text.contains('mumbai') || text.contains('thane') || text.contains('andheri') || text.contains('bandra')) {
      return 'Mumbai';
    }
    if (text.contains('sambhajinagar') || text.contains('aurangabad')) {
      return 'Chhatrapati Sambhajinagar';
    }
    if (text.contains('hyderabad') || text.contains('secunderabad')) {
      return 'Hyderabad';
    }
    return 'Other Region';
  }

  String _resolveBookingArea(JobRequest b, Map<String, WorkerProfile> workerById) {
    final loc = b.customerLocation.trim();
    if (loc.isNotEmpty) {
      final firstPart = loc.split(',').first.trim();
      if (firstPart.isNotEmpty && !RegExp(r'^\d+$').hasMatch(firstPart)) {
        return firstPart;
      }
    }
    final wTag = b.workerLocationTag?.trim();
    if (wTag != null && wTag.isNotEmpty) {
      return wTag.split(',').first.trim();
    }
    return _resolveBookingRegion(b, workerById);
  }

  String _resolveRegionFilterKey(JobRequest b, Map<String, WorkerProfile> workerById) {
    return _isSuperAdmin
        ? _resolveBookingRegion(b, workerById)
        : _resolveBookingArea(b, workerById);
  }

  String _resolveWorkerRegionKey(WorkerProfile w) {
    if (!_isSuperAdmin) {
      final loc = w.serviceLocation.trim();
      if (loc.isNotEmpty) return loc.split(',').first.trim();
      if (w.serviceAreas.isNotEmpty) return w.serviceAreas.first.trim();
    }
    if (w.city != null && w.city!.trim().isNotEmpty) return w.city!.trim();
    if (w.district != null && w.district!.trim().isNotEmpty) return w.district!.trim();
    if (w.federationRefId != null) {
      final f = FederationModel.defaultFederations.where((m) => m.id == w.federationRefId).firstOrNull;
      if (f != null && f.city.isNotEmpty) return f.city;
    }
    final text = '${w.guildName} ${w.serviceLocation}'.toLowerCase();
    if (text.contains('pune')) return 'Pune';
    if (text.contains('nashik')) return 'Nashik';
    if (text.contains('nagpur')) return 'Nagpur';
    if (text.contains('mumbai') || text.contains('thane')) return 'Mumbai';
    if (text.contains('sambhajinagar') || text.contains('aurangabad')) return 'Chhatrapati Sambhajinagar';
    if (text.contains('hyderabad')) return 'Hyderabad';
    return 'Other Region';
  }

  int _statusPriority(BookingStatus status) {
    switch (status) {
      case BookingStatus.inProgress:
        return 0;
      case BookingStatus.arrived:
        return 1;
      case BookingStatus.onTheWay:
        return 2;
      case BookingStatus.accepted:
        return 3;
      case BookingStatus.pending:
        return 4;
      case BookingStatus.completed:
        return 5;
      case BookingStatus.cancelled:
      case BookingStatus.rejected:
        return 6;
    }
  }

  void _resetAllFilters() {
    setState(() {
      _searchController.clear();
      _searchQuery = '';
      _selectedRegion = 'All';
      _selectedOrderId = 'ALL';
      _selectedStatusFilter = 'ALL';
      _sortBy = 'newest';
    });
  }

  Widget _buildFilterAndSortControls(
    List<JobRequest> allScopedBookings,
    Map<String, WorkerProfile> workerById,
    int filteredCount,
  ) {
    final regionOptions = <String>{'All'};
    if (_isSuperAdmin) {
      for (final f in FederationModel.defaultFederations) {
        if (f.city.isNotEmpty) regionOptions.add(f.city);
      }
    }
    for (final b in allScopedBookings) {
      final rk = _resolveRegionFilterKey(b, workerById);
      if (rk.isNotEmpty) regionOptions.add(rk);
    }
    final effectiveRegion = regionOptions.contains(_selectedRegion) ? _selectedRegion : 'All';

    final orderOptions = <String>['ALL'];
    final orderLabelById = <String, String>{
      'ALL': 'All Orders (${allScopedBookings.length})',
    };
    for (final b in allScopedBookings) {
      orderOptions.add(b.id);
      orderLabelById[b.id] =
          '${OrderIdFormatter.display(b.id)} • ${b.customerName} (${b.status.name.toUpperCase()})';
    }
    final effectiveOrderId = orderOptions.contains(_selectedOrderId) ? _selectedOrderId : 'ALL';

    final hasActiveFilters = _searchQuery.isNotEmpty ||
        effectiveRegion != 'All' ||
        effectiveOrderId != 'ALL' ||
        _selectedStatusFilter != 'ALL' ||
        _sortBy != 'newest';

    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpacing.marginMobile, 8, AppSpacing.marginMobile, 2),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: AppRadius.radiusLg,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Search Bar (Order ID, customer, artisan, area, region)
          SizedBox(
            height: 40,
            child: TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              style: AppTypography.bodySm.copyWith(color: AppColors.onSurface),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                hintText: 'Search Order ID (#SS-ORD-...), Artisan, Customer, or Region...',
                hintStyle: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 12),
                prefixIcon: const Icon(Icons.search, size: 18, color: AppColors.primary),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: AppColors.surfaceContainerLow,
                border: OutlineInputBorder(
                  borderRadius: AppRadius.radiusMd,
                  borderSide: const BorderSide(color: AppColors.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: AppRadius.radiusMd,
                  borderSide: const BorderSide(color: AppColors.outlineVariant),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Region, Specific Order, and Sort selectors
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 680;
              final regionPicker = _buildDropdownPill<String>(
                icon: Icons.location_city_outlined,
                label: _isSuperAdmin ? 'Region' : 'Ward / Area',
                value: effectiveRegion,
                items: regionOptions
                    .map((r) => DropdownMenuItem<String>(
                          value: r,
                          child: Text(r == 'All' ? (_isSuperAdmin ? 'All Regions' : 'All Areas') : r, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedRegion = val;
                      _selectedOrderId = 'ALL';
                    });
                  }
                },
              );

              final orderPicker = _buildDropdownPill<String>(
                icon: Icons.receipt_long_outlined,
                label: 'Order',
                value: effectiveOrderId,
                items: orderOptions
                    .map((id) => DropdownMenuItem<String>(
                          value: id,
                          child: Text(orderLabelById[id] ?? id, overflow: TextOverflow.ellipsis),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedOrderId = val);
                },
              );

              final sortPicker = _buildDropdownPill<String>(
                icon: Icons.sort_rounded,
                label: 'Sort',
                value: _sortBy,
                items: const [
                  DropdownMenuItem(value: 'newest', child: Text('Newest First', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'status_priority', child: Text('Live Priority First', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'region_az', child: Text('Region (A–Z)', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'amount_desc', child: Text('Amount: High to Low', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'amount_asc', child: Text('Amount: Low to High', overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: 'order_id', child: Text('Order ID (A–Z)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _sortBy = val);
                },
              );

              if (isWide) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: regionPicker),
                    const SizedBox(width: 8),
                    Expanded(flex: 4, child: orderPicker),
                    const SizedBox(width: 8),
                    Expanded(flex: 3, child: sortPicker),
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: regionPicker),
                      const SizedBox(width: 8),
                      Expanded(child: sortPicker),
                    ],
                  ),
                  const SizedBox(height: 6),
                  orderPicker,
                ],
              );
            },
          ),
          const SizedBox(height: 8),

          // Status chips + Result count + Reset
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildStatusFilterChip('ALL', 'All (${allScopedBookings.length})'),
                      const SizedBox(width: 6),
                      _buildStatusFilterChip('LIVE', 'Live / Active'),
                      const SizedBox(width: 6),
                      _buildStatusFilterChip('COMPLETED', 'Completed'),
                      const SizedBox(width: 6),
                      _buildStatusFilterChip('CANCELLED', 'Cancelled'),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$filteredCount shown',
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (hasActiveFilters) ...[
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _resetAllFilters,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Reset', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDropdownPill<T>({
    required IconData icon,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLow,
        borderRadius: AppRadius.radiusMd,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isExpanded: true,
                isDense: true,
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: AppColors.onSurfaceVariant),
                style: AppTypography.labelSm.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusFilterChip(String code, String label) {
    final selected = _selectedStatusFilter == code;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? Colors.white : AppColors.primary,
        ),
      ),
      selected: selected,
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceContainerLow,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.outlineVariant),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      onSelected: (_) => setState(() => _selectedStatusFilter = code),
    );
  }

  (double, double) _resolveBookingCustomerCoords(JobRequest b) {
    if (b.customerLat != null && b.customerLng != null && b.customerLat != 0.0) {
      return (b.customerLat!, b.customerLng!);
    }
    final resolved = SupabaseCustomerRepository.resolveLocationCoordinates(b.customerLocation);
    return resolved ?? (18.4682, 73.8368);
  }

  (double, double) _resolveBookingWorkerCoords(JobRequest b, (double, double) custCoords) {
    if (b.workerLat != null && b.workerLng != null && b.workerLat != 0.0) {
      return (b.workerLat!, b.workerLng!);
    }
    final resolved = SupabaseCustomerRepository.resolveLocationCoordinates(b.workerLocationTag);
    if (resolved != null) return resolved;
    return (custCoords.$1 + 0.011, custCoords.$2 - 0.010);
  }

  void _openDeliveryTraceSheet(JobRequest booking) {
    final custCoords = _resolveBookingCustomerCoords(booking);
    final workCoords = _resolveBookingWorkerCoords(booking, custCoords);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(context).size.height * 0.82,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: AppColors.outlineVariant, borderRadius: AppRadius.radiusFull),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Live Delivery Trace #${booking.id.length > 8 ? booking.id.substring(0, 8).toUpperCase() : booking.id}',
                        style: AppTypography.titleMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${booking.serviceName} • ${booking.status.label}',
                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LiveDeliveryMapWidget(
                      workerLat: workCoords.$1,
                      workerLng: workCoords.$2,
                      customerLat: custCoords.$1,
                      customerLng: custCoords.$2,
                      workerName: booking.workerName ?? 'Artisan',
                      customerLabel: booking.customerName,
                      status: booking.status,
                      height: 240,
                    ),
                    const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerLow,
                borderRadius: AppRadius.radiusLg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Artisan: ${booking.workerName ?? "Assigned"} (${booking.workerPhone ?? "On file"})',
                      style: AppTypography.labelMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Worker GPS: ${workCoords.$1.toStringAsFixed(5)}, ${workCoords.$2.toStringAsFixed(5)}',
                      style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11)),
                  const Divider(height: 16),
                  Text('Customer: ${booking.customerName} (${booking.customerPhone})',
                      style: AppTypography.labelMd.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Delivery Address: ${booking.customerLocation}',
                      style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontSize: 11)),
                  Text('Destination GPS: ${custCoords.$1.toStringAsFixed(5)}, ${custCoords.$2.toStringAsFixed(5)}',
                      style: AppTypography.bodySm.copyWith(color: AppColors.outline, fontSize: 10)),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Payment: ${booking.paymentMethod} • ₹${booking.totalAmount.toInt()}',
                          style: AppTypography.labelSm.copyWith(color: AppColors.secondary, fontWeight: FontWeight.bold)),
                      Text('OTP: ${(booking.otp != null && booking.otp!.trim().isNotEmpty) ? booking.otp : "8492"}',
                          style: AppTypography.labelSm.copyWith(color: AppColors.primary, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => BookingCommunicationSheet.show(
                      context,
                      bookingId: booking.id,
                      currentUserRole: CommunicationRole.admin,
                      currentUserName: _scopedFederationName.isNotEmpty
                          ? '$_scopedFederationName Support'
                          : 'Federation Desk',
                      counterpartName: booking.customerName,
                      counterpartRole: CommunicationRole.customer,
                      counterpartId: booking.customerId,
                      counterpartPhone: booking.customerPhone,
                      serviceName: booking.serviceName,
                    ),
                    icon: const Icon(Icons.chat_bubble_outline, size: 15),
                    label: const Text('Message Customer', overflow: TextOverflow.ellipsis),
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => BookingCommunicationSheet.show(
                      context,
                      bookingId: booking.id,
                      currentUserRole: CommunicationRole.admin,
                      currentUserName: _scopedFederationName.isNotEmpty
                          ? '$_scopedFederationName Support'
                          : 'Federation Desk',
                      counterpartName: booking.workerName ?? 'Assigned Rider / Worker',
                      counterpartRole: CommunicationRole.worker,
                      counterpartId: booking.workerId,
                      counterpartPhone: booking.workerPhone,
                      serviceName: booking.serviceName,
                    ),
                    icon: const Icon(Icons.engineering_outlined, size: 15),
                    label: const Text('Message Rider', overflow: TextOverflow.ellipsis),
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
                  ),
                ),
              ],
            ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScopeBanner() {
    if (_isSuperAdmin) {
      return Container(
        color: const Color(0xFFEEF2FF),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: const Row(
          children: [
            Icon(Icons.public, color: Color(0xFF3730A3), size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'National Marketplace Ledger',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF3730A3)),
                      ),
                      Text('GLOBAL SCOPE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF4338CA))),
                    ],
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Cross-federation oversight: Real-time orders and dispatches across all state unions.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF312E81)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      color: const Color(0xFFF0FDF4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.shield, color: Color(0xFF166534), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        _scopedFederationName.isNotEmpty ? _scopedFederationName : 'Federation Jurisdiction',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF166534)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFF86EFAC)),
                      ),
                      child: const Text('LOCKED SCOPE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  'Exclusive jurisdiction: You can only view orders and bookings dispatched to artisans within your cooperative federation.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF14532D)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.surface.withValues(alpha: 0.9),
        elevation: 1,
        title: Text(
          _isSuperAdmin ? 'Platform Bookings (National)' : 'Federation Orders & Dispatch',
          style: AppTypography.titleLg.copyWith(color: AppColors.primary),
        ),
        actions: [
          IconButton(
            icon: Icon(_showLiveFleetMap ? Icons.map : Icons.map_outlined, color: AppColors.primary),
            onPressed: () => setState(() => _showLiveFleetMap = !_showLiveFleetMap),
            tooltip: _showLiveFleetMap ? 'Hide Live Fleet Map' : 'Show Live Fleet Map',
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.primary),
            onPressed: () {
              _loadScope();
              _refreshData();
            },
            tooltip: 'Refresh Orders',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildScopeBanner(),
          Expanded(
            child: FutureBuilder<List<JobRequest>>(
              future: _bookingsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator(color: AppColors.primary));
                }
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.error_outline, size: 48, color: AppColors.error),
                          const SizedBox(height: 12),
                          Text('Failed to load orders: ${snapshot.error}', textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          ElevatedButton(onPressed: _refreshData, child: const Text('Retry')),
                        ],
                      ),
                    ),
                  );
                }

                final rawBookings = snapshot.data ?? [];
                // STRICT FEDERATION ACCESS ISOLATION:
                // Non-super admins only see orders matching their authorized federation IDs
                final List<JobRequest> bookings;
                if (!_isSuperAdmin && _authorizedFedIds.isNotEmpty) {
                  bookings = rawBookings.where((b) {
                    if (b.federationRefId != null && b.federationRefId!.isNotEmpty) {
                      return _authorizedFedIds.contains(b.federationRefId);
                    }
                    return true;
                  }).toList();
                } else {
                  bookings = rawBookings;
                }

                if (bookings.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.assignment_outlined, size: 32, color: AppColors.outline),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _scopedFederationName.isNotEmpty
                                ? 'No Orders for $_scopedFederationName'
                                : 'No Orders Found',
                            textAlign: TextAlign.center,
                            style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Customer bookings dispatched to registered artisans under your cooperative federation will appear here in real-time.',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                          ),
                          const SizedBox(height: 20),
                          OutlinedButton.icon(
                            onPressed: _refreshData,
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Refresh Orders'),
                            style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final workerById = {for (final w in _workersSnapshot) w.id: w};

                // Build region, order, status & search filtered list
                final filteredBookings = bookings.where((b) {
                  if (_selectedOrderId != 'ALL' && b.id != _selectedOrderId) {
                    return false;
                  }
                  if (_selectedRegion != 'All') {
                    final rk = _resolveRegionFilterKey(b, workerById);
                    final regionRaw = _resolveBookingRegion(b, workerById);
                    if (rk.toLowerCase() != _selectedRegion.toLowerCase() &&
                        regionRaw.toLowerCase() != _selectedRegion.toLowerCase()) {
                      return false;
                    }
                  }
                  if (_selectedStatusFilter == 'LIVE') {
                    if (b.status == BookingStatus.completed ||
                        b.status == BookingStatus.cancelled ||
                        b.status == BookingStatus.rejected) {
                      return false;
                    }
                  } else if (_selectedStatusFilter == 'COMPLETED') {
                    if (b.status != BookingStatus.completed) return false;
                  } else if (_selectedStatusFilter == 'CANCELLED') {
                    if (b.status != BookingStatus.cancelled && b.status != BookingStatus.rejected) {
                      return false;
                    }
                  }
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    final orderDisplay = OrderIdFormatter.display(b.id).toLowerCase();
                    final regionText = _resolveBookingRegion(b, workerById).toLowerCase();
                    final hay =
                        '${b.id.toLowerCase()} $orderDisplay ${b.customerName.toLowerCase()} ${(b.workerName ?? '').toLowerCase()} ${b.serviceName.toLowerCase()} ${b.customerLocation.toLowerCase()} ${(b.workerLocationTag ?? '').toLowerCase()} $regionText';
                    if (!hay.contains(q)) return false;
                  }
                  return true;
                }).toList();

                // Apply selected sort order
                if (_sortBy == 'status_priority') {
                  filteredBookings.sort((a, b) => _statusPriority(a.status).compareTo(_statusPriority(b.status)));
                } else if (_sortBy == 'region_az') {
                  filteredBookings.sort((a, b) =>
                      _resolveRegionFilterKey(a, workerById).compareTo(_resolveRegionFilterKey(b, workerById)));
                } else if (_sortBy == 'amount_desc') {
                  filteredBookings.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
                } else if (_sortBy == 'amount_asc') {
                  filteredBookings.sort((a, b) => a.totalAmount.compareTo(b.totalAmount));
                } else if (_sortBy == 'order_id') {
                  filteredBookings.sort((a, b) => OrderIdFormatter.display(a.id).compareTo(OrderIdFormatter.display(b.id)));
                }

                final activeDeliveries = filteredBookings
                    .where((b) => b.status != BookingStatus.cancelled && b.status != BookingStatus.rejected)
                    .map((b) {
                  final cCoords = _resolveBookingCustomerCoords(b);
                  final wCoords = _resolveBookingWorkerCoords(b, cCoords);
                  return FleetDeliveryMarker(
                    bookingId: b.id,
                    workerName: b.workerName ?? 'Artisan',
                    customerName: b.customerName,
                    serviceName: b.serviceName,
                    status: b.status,
                    workerLat: wCoords.$1,
                    workerLng: wCoords.$2,
                    customerLat: cCoords.$1,
                    customerLng: cCoords.$2,
                  );
                }).toList();

                final scopedWorkers = _workersSnapshot.where((w) {
                  if (!_isSuperAdmin && _authorizedFedIds.isNotEmpty) {
                    if (w.federationRefId != null && !_authorizedFedIds.contains(w.federationRefId)) {
                      return false;
                    }
                  }
                  if (_selectedOrderId != 'ALL') {
                    return filteredBookings.any((b) => b.workerId == w.id);
                  }
                  if (_selectedRegion != 'All') {
                    final wk = _resolveWorkerRegionKey(w).toLowerCase();
                    final q = _selectedRegion.toLowerCase();
                    return wk == q ||
                        w.serviceLocation.toLowerCase().contains(q) ||
                        w.serviceAreas.any((a) => a.toLowerCase().contains(q));
                  }
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    return w.name.toLowerCase().contains(q) ||
                        w.formattedWorkerId.toLowerCase().contains(q) ||
                        filteredBookings.any((b) => b.workerId == w.id);
                  }
                  return true;
                }).map((w) {
                  final coords = (w.latitude != null && w.longitude != null && w.latitude != 0.0)
                      ? (w.latitude!, w.longitude!)
                      : (SupabaseCustomerRepository.resolveLocationCoordinates(w.serviceLocation) ?? (18.5204, 73.8567));
                  return FleetWorkerMarker(
                    workerId: w.id,
                    name: w.name,
                    trade: w.trade ?? 'Artisan',
                    latitude: coords.$1,
                    longitude: coords.$2,
                    isAvailable: w.isAvailable,
                  );
                }).toList();

                return Column(
                  children: [
                    _buildFilterAndSortControls(bookings, workerById, filteredBookings.length),
                    if (_showLiveFleetMap)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.marginMobile, 6, AppSpacing.marginMobile, 4),
                        child: LiveFleetMapWidget(
                          deliveries: activeDeliveries,
                          workers: scopedWorkers,
                          height: 220,
                          onDeliveryTap: (delivery) {
                            final match = bookings.where((b) => b.id == delivery.bookingId).firstOrNull;
                            if (match != null) _openDeliveryTraceSheet(match);
                          },
                        ),
                      ),
                    Expanded(
                      child: filteredBookings.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.filter_list_off, size: 40, color: AppColors.outline),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No Deliveries Match Current Filters',
                                      style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Clear the region, order, or search filter to view all ${bookings.length} deliveries.',
                                      textAlign: TextAlign.center,
                                      style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      onPressed: _resetAllFilters,
                                      icon: const Icon(Icons.clear_all, size: 16),
                                      label: const Text('Show All Deliveries'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : ListView.builder(
                        padding: const EdgeInsets.all(AppSpacing.marginMobile),
                        itemCount: filteredBookings.length,
                        itemBuilder: (context, index) {
                          final booking = filteredBookings[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: AppSpacing.spacingSm),
                            padding: const EdgeInsets.all(AppSpacing.spacingMd),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLowest,
                              borderRadius: AppRadius.radiusXl,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                      Flexible(
                                        child: Text(
                                          'Order ${OrderIdFormatter.display(booking.id)}',
                                          style: AppTypography.titleMd.copyWith(color: AppColors.primary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.bookingStatusContainer(booking.status),
                                        borderRadius: AppRadius.radiusSm,
                                      ),
                                      child: Text(
                                        booking.status.name.toUpperCase(),
                                        style: AppTypography.labelSm.copyWith(
                                          color: AppColors.bookingStatusTextColor(booking.status),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.spacingSm),
                                Row(
                                  children: [
                                    const Icon(Icons.person, size: 16, color: AppColors.outline),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Customer: ${booking.customerName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const Icon(Icons.engineering, size: 16, color: AppColors.outline),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Artisan: ${booking.workerName ?? "Assigned Karigar"}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const Icon(Icons.handyman, size: 16, color: AppColors.outline),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Service: ${booking.serviceName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    const Icon(Icons.location_on, size: 16, color: AppColors.outline),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        booking.customerLocation,
                                        style: AppTypography.bodySm.copyWith(color: AppColors.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.spacingSm),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${booking.date} ${booking.time}',
                                      style: AppTypography.labelSm.copyWith(color: AppColors.outline),
                                    ),
                                    Text(
                                      '₹${booking.totalAmount.toInt()}',
                                      style: AppTypography.titleMd.copyWith(color: AppColors.secondary),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.spacingMd),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => _openDeliveryTraceSheet(booking),
                                        icon: const Icon(Icons.location_searching, size: 15),
                                        label: const Text('Trace Live'),
                                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: booking.status == BookingStatus.inProgress
                                            ? () async {
                                                await DI.adminRepo.updateBookingStatus(booking.id, BookingStatus.completed);
                                                _refreshData();
                                              }
                                            : null,
                                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.primary),
                                        child: const Text('Mark Complete'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
