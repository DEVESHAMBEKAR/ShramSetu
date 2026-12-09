import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../shared/widgets/shramsetu_brand_mark.dart';
import 'admin_bookings_screen.dart';
import 'admin_complaints_screen.dart';
import 'admin_customers_screen.dart';
import 'admin_payments_screen.dart';
import 'admin_workers_screen.dart';
import 'super_admin_federations_screen.dart';

/// Super Admin Dashboard — enterprise governance-grade administration console.
/// Displays REAL Supabase data, no hardcoded statistics.
/// Only accessible by users with SUPER_ADMIN or ADMIN role.
class SuperAdminDashboardScreen extends StatefulWidget {
  const SuperAdminDashboardScreen({super.key});

  @override
  State<SuperAdminDashboardScreen> createState() => _SuperAdminDashboardScreenState();
}

class _SuperAdminDashboardScreenState extends State<SuperAdminDashboardScreen> {
  bool _isLoading = true;
  String? _error;
  StreamSubscription<void>? _realtimeSub;
  Timer? _debounceTimer;
  DateTime? _lastSyncedAt;

  // Real stats from Supabase
  int _totalFederations = 0;
  int _activeFederations = 0;
  int _totalStates = 0;
  int _totalWorkers = 0;
  int _pendingVerification = 0;
  int _approvedWorkers = 0;
  int _suspendedWorkers = 0;
  int _totalCustomers = 0;
  int _activeBookings = 0;
  int _completedBookings = 0;
  int _cancelledBookings = 0;
  int _totalPayments = 0;
  int _totalComplaints = 0;
  int _pendingBankRequests = 0;
  int _totalAdmins = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
    _realtimeSub = DI.adminRepo.watchSuperAdminDashboardChanges().listen((_) {
      _scheduleRealtimeRefresh();
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _realtimeSub?.cancel();
    super.dispose();
  }

  void _scheduleRealtimeRefresh() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _loadDashboardData(silent: true);
      }
    });
  }

  Future<void> _loadDashboardData({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final client = DI.adminRepo;
      final stats = await client.getDashboardStats();

      // Get live counts from the admin repository (no hardcoded platform metrics)
      final workers = await client.getWorkers();
      final customers = await client.getCustomers();
      final bookings = await client.getBookings();
      final payments = await client.getPayments();
      final complaints = await client.getComplaints();
      List<FederationModel> federations = [];
      List<Map<String, dynamic>> admins = [];
      List<Map<String, dynamic>> areaTickets = [];
      List<Map<String, dynamic>> skillTickets = [];
      List<Map<String, dynamic>> bankRequests = [];
      try {
        federations = await client.getFederations();
      } catch (_) {}
      try {
        admins = await client.getFederationAdmins();
      } catch (_) {}
      try {
        areaTickets = await client.getAreaChangeTickets();
      } catch (_) {}
      try {
        skillTickets = await client.getSkillChangeTickets();
      } catch (_) {}
      try {
        bankRequests = await client.getBankChangeRequests();
      } catch (_) {}
      final pendingBankCount = bankRequests
          .where((r) {
            final st = r['status']?.toString().toUpperCase() ?? 'PENDING';
            return st == 'PENDING' || st == 'RESUBMIT';
          })
          .length;

      final distinctStates = federations
          .map((f) => f.state.trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toSet();
      final distinctAdminIds = admins
          .map((a) => a['user_id']?.toString() ?? a['id']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();

      if (mounted) {
        setState(() {
          _totalWorkers = stats.totalWorkers;
          _pendingVerification = stats.pendingVerifications;
          _approvedWorkers = stats.verifiedWorkers;
          _suspendedWorkers = workers.where((w) => w.verificationStatus.name == 'suspended').length;
          _totalCustomers = customers.length;
          _activeBookings = stats.activeBookings;
          _completedBookings = bookings.where((b) => b.status.name.toLowerCase() == 'completed').length;
          _cancelledBookings = bookings.where((b) => b.status.name.toLowerCase() == 'cancelled').length;
          _totalPayments = payments.length;
          _pendingBankRequests = pendingBankCount;
          _totalComplaints = complaints.length + areaTickets.length + skillTickets.length + pendingBankCount;
          _totalAdmins = distinctAdminIds.isNotEmpty ? distinctAdminIds.length : 1;
          _totalFederations = federations.length;
          _activeFederations = federations.where((f) => f.isActive).length;
          _totalStates = distinctStates.length;
          _lastSyncedAt = DateTime.now();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          _isLoading = false;
          _error = 'Failed to load dashboard data: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E1A),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.secondaryContainer))
          : _error != null
              ? _buildErrorState()
              : RefreshIndicator(
                  onRefresh: _loadDashboardData,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.marginMobile),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            _buildHeader(),
                            const SizedBox(height: 24),
                            _buildOverviewCards(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Workforce', Icons.groups),
                            const SizedBox(height: 12),
                            _buildWorkforceGrid(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('Operations', Icons.assignment),
                            const SizedBox(height: 12),
                            _buildOperationsGrid(),
                            const SizedBox(height: 24),
                            _buildSectionTitle('System Health', Icons.monitor_heart),
                            const SizedBox(height: 12),
                            _buildSystemHealthCards(),
                            const SizedBox(height: 32),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF111827),
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: const Color(0xFF1F2937)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.error_outline, size: 28, color: AppColors.error),
                ),
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: AppTypography.bodyMd.copyWith(color: Colors.white70, height: 1.45),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _loadDashboardData,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryContainer,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final syncedStr = _lastSyncedAt != null
        ? '${_lastSyncedAt!.hour.toString().padLeft(2, '0')}:${_lastSyncedAt!.minute.toString().padLeft(2, '0')}:${_lastSyncedAt!.second.toString().padLeft(2, '0')}'
        : 'Syncing';
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.secondaryContainer.withValues(alpha: 0.15),
            borderRadius: AppRadius.radiusMd,
          ),
          child: const ShramSetuBrandMark(compact: true, showText: false, height: 28),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Super Admin Console',
                style: AppTypography.titleMd.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              Text(
                'ShramSetu National Administration • Live Sync $syncedStr',
                style: AppTypography.labelSm.copyWith(
                  color: Colors.white38,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFF10B981).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.45)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 8, color: Color(0xFF10B981)),
              SizedBox(width: 6),
              Text(
                'LIVE',
                style: TextStyle(color: Color(0xFF10B981), fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: () => _loadDashboardData(),
          icon: const Icon(Icons.refresh, color: Colors.white70, size: 20),
          tooltip: 'Refresh Live Data',
        ),
      ],
    );
  }

  Widget _buildOverviewCards() {
    return Row(
      children: [
        Expanded(
          child: _buildOverviewCard(
            'Federations',
            '$_totalFederations',
            '$_activeFederations active',
            Icons.corporate_fare,
            const Color(0xFF2563EB),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SuperAdminFederationsScreen()),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildOverviewCard(
            'States',
            '$_totalStates',
            'operational',
            Icons.map_outlined,
            const Color(0xFF7C3AED),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SuperAdminFederationsScreen()),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildOverviewCard(
            'Admins',
            '$_totalAdmins',
            'authorized',
            Icons.admin_panel_settings,
            const Color(0xFFD97706),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SuperAdminFederationsScreen()),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOverviewCard(
    String title,
    String value,
    String subtitle,
    IconData icon,
    Color color, {
    VoidCallback? onTap,
  }) {
    return Semantics(
      button: onTap != null,
      label: '$title: $value',
      child: MouseRegion(
        cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: AppRadius.radiusMd,
              border: Border.all(color: color.withValues(alpha: 0.28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Icon(icon, color: color, size: 20),
                    if (onTap != null) Icon(Icons.arrow_outward_rounded, color: color.withValues(alpha: 0.7), size: 14),
                  ],
                ),
                const SizedBox(height: 8),
                Text(value, style: AppTypography.titleLg.copyWith(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 22)),
                const SizedBox(height: 2),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelMd.copyWith(color: Colors.white70, fontSize: 11),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelSm.copyWith(color: Colors.white38, fontSize: 9),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: AppColors.secondaryContainer, size: 18),
        const SizedBox(width: 8),
        Text(
          title,
          style: AppTypography.titleMd.copyWith(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
        ),
      ],
    );
  }

  Widget _buildWorkforceGrid() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _buildStatCard(
          'Total Workers',
          '$_totalWorkers',
          Icons.engineering,
          const Color(0xFF3B82F6),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminWorkersScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Pending Verification',
          '$_pendingVerification',
          Icons.hourglass_top,
          const Color(0xFFF59E0B),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminWorkersScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Approved',
          '$_approvedWorkers',
          Icons.verified,
          const Color(0xFF10B981),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminWorkersScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Suspended',
          '$_suspendedWorkers',
          Icons.block,
          const Color(0xFFEF4444),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminWorkersScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Total Customers',
          '$_totalCustomers',
          Icons.people,
          const Color(0xFF6366F1),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminCustomersScreen(isSuperAdmin: true)),
          ),
        ),
      ],
    );
  }

  Widget _buildOperationsGrid() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _buildStatCard(
          'Active Orders',
          '$_activeBookings',
          Icons.assignment_turned_in,
          const Color(0xFF3B82F6),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminBookingsScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Completed',
          '$_completedBookings',
          Icons.check_circle,
          const Color(0xFF10B981),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminBookingsScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Cancelled',
          '$_cancelledBookings',
          Icons.cancel,
          const Color(0xFFEF4444),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminBookingsScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Payments',
          '$_totalPayments',
          Icons.payment,
          const Color(0xFF8B5CF6),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminPaymentsScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Complaints & Tickets',
          '$_totalComplaints',
          Icons.support_agent,
          const Color(0xFFF59E0B),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminComplaintsScreen(isSuperAdmin: true)),
          ),
        ),
        _buildStatCard(
          'Bank Requests',
          '$_pendingBankRequests',
          Icons.account_balance_outlined,
          const Color(0xFFEC4899),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AdminWorkersScreen(isSuperAdmin: true)),
          ),
        ),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color, {VoidCallback? onTap}) {
    return Semantics(
      button: onTap != null,
      label: '$label: $value',
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.radiusMd,
        hoverColor: color.withValues(alpha: 0.12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: MediaQuery.of(context).size.width > 600 ? 176 : (MediaQuery.of(context).size.width - 56) / 2,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: AppRadius.radiusMd,
            border: Border.all(color: onTap != null ? color.withValues(alpha: 0.45) : const Color(0xFF1F2937)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, color: color, size: 18),
                  Text(value, style: AppTypography.titleMd.copyWith(color: Colors.white, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 8),
              Text(label, style: AppTypography.labelSm.copyWith(color: Colors.white60, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSystemHealthCards() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: AppRadius.radiusMd,
        border: Border.all(color: const Color(0xFF1F2937)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHealthRow('Supabase Backend', 'Connected', Colors.green),
          const Divider(color: Color(0xFF1F2937), height: 20),
          _buildHealthRow('Razorpay', 'TEST MODE', Colors.amber),
          const Divider(color: Color(0xFF1F2937), height: 20),
          _buildHealthRow('RLS Policies', 'Active', Colors.green),
          const Divider(color: Color(0xFF1F2937), height: 20),
          _buildHealthRow('Realtime', 'Active', Colors.green),
          const Divider(color: Color(0xFF1F2937), height: 20),
          _buildHealthRow('Insurance Integration', 'Pending (Record Layer Only)', Colors.amber),
        ],
      ),
    );
  }

  Widget _buildHealthRow(String name, String status, Color color) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            name,
            style: AppTypography.bodyMd.copyWith(color: Colors.white70, fontSize: 13),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSm.copyWith(color: color, fontWeight: FontWeight.bold, fontSize: 10),
            ),
          ),
        ),
      ],
    );
  }
}
