import 'dart:async';
import '../../../../core/repositories/i_admin_repository.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/shared_booking_store.dart';
import '../../../../core/models/insurance_models.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/config/dependency_injection.dart';
import '../models/admin_models.dart';
import '../../../worker/data/models/worker_models.dart';
import '../../../worker/data/repositories/mock_worker_repository.dart';
import '../../../../core/services/persistent_ticket_store.dart';
import '../../../customer/data/models/customer_models.dart';
import '../../../customer/data/repositories/mock_customer_repository.dart';

class MockAdminRepository implements IAdminRepository {
  static final MockAdminRepository _instance = MockAdminRepository._internal();
  factory MockAdminRepository() => _instance;
  MockAdminRepository._internal() {
    _initializeMockData();
  }

  /// Resets in-memory mock data back to defaults for deterministic testing.
  void resetForTesting() {
    _history.clear();
    _mockDocsMap.clear();
    MockWorkerRepository.resetInsuranceStoreForTesting();
    _initializeMockData();
  }

  late AdminDashboardStats _dashboardStats;
  List<WorkerProfile> _workers = [];
  final StreamController<void> _dashboardChangesController = StreamController<void>.broadcast();

  void notifyDashboardChange() {
    if (!_dashboardChangesController.isClosed) {
      _dashboardChangesController.add(null);
    }
  }
  List<PaymentRecord> _payments = [];
  List<Complaint> _complaints = [];
  List<WelfareRecord> _welfareRecords = [];
  List<AdminCustomerProfile> _customers = [];
  List<AdminService> _services = [];

  Future<List<String>> _getFederationFilter() async {
    try {
      final scope = DI.federationScopeService;
      if (scope == null) return [];
      return await scope.getAuthorizedFederationIds();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<AdminDashboardStats> getDashboardStats() async {
    final scopedWorkers = await getWorkers();
    final bookings = SharedBookingStore.instance.getAllBookings();
    _dashboardStats = AdminDashboardStats(
      totalWorkers: scopedWorkers.length,
      verifiedWorkers: scopedWorkers.where((w) => w.verificationStatus == VerificationStatus.approved).length,
      pendingVerifications: scopedWorkers.where((w) => w.verificationStatus == VerificationStatus.pending).length,
      activeBookings: bookings.where((b) => b.status != BookingStatus.completed && b.status != BookingStatus.rejected && b.status != BookingStatus.cancelled).length,
      escrowLocked: 148200.0,
      welfarePool: 482000.0,
      fairWorkIndex: 88.0,
    );
    return _dashboardStats;
  }

  @override
  Future<List<WorkerProfile>> getWorkers() async {
    final federationFilter = await _getFederationFilter();
    final filtered = federationFilter.isEmpty
        ? _workers
        : _workers.where((w) {
            return w.federationRefId != null && federationFilter.contains(w.federationRefId);
          }).toList();
    return filtered
        .map(
          (w) => WorkerProfile(
            id: w.id,
            name: w.name,
            profileImage: w.profileImage,
            phone: w.phone,
            email: w.email,
            skills: w.skills,
            experience: w.experience,
            serviceLocation: w.serviceLocation,
            serviceAreas: w.serviceAreas,
            district: w.district,
            city: w.city,
            state: w.state,
            pinCode: w.pinCode,
            guildId: w.guildId,
            guildName: w.guildName,
            federationRefId: w.federationRefId,
            rating: w.rating,
            reviewCount: w.reviewCount,
            completedJobs: w.completedJobs,
            bio: w.bio,
            earnings: w.earnings,
            isAvailable: w.isAvailable,
            isVerified: w.isVerified,
            verificationStatus: w.verificationStatus,
            verificationRemarks: w.verificationRemarks,
            trade: w.trade,
            primarySkill: w.primarySkill,
            skillLevel: w.skillLevel,
            membershipId: w.membershipId,
            address: w.address,
            latitude: w.latitude,
            longitude: w.longitude,
            locationUpdatedAt: w.locationUpdatedAt,
            registeredAt: w.registeredAt,
            bankAccountHolder: w.bankAccountHolder,
            bankAccountNumber: w.bankAccountNumber,
            ifscCode: w.ifscCode,
            bankName: w.bankName,
            branchName: w.branchName,
            upiId: w.upiId,
            bankVerified: w.bankVerified,
            bankVerificationStatus: w.bankVerificationStatus,
            bankVerificationRemarks: w.bankVerificationRemarks,
            workerSerial: w.workerSerial,
            workerCode: w.workerCode,
            countryCode: w.countryCode,
            verificationToken: w.verificationToken,
          ),
        )
        .toList();
  }

  @override
  Future<List<JobRequest>> getBookings() async => SharedBookingStore.instance.getAllBookings();

  @override
  Stream<List<JobRequest>> watchBookings() => SharedBookingStore.instance.watchAllBookings();

  @override
  Future<List<PaymentRecord>> getPayments() async {
    final federationFilter = await _getFederationFilter();
    final workerById = {for (final w in _workers) w.id: w};
    return _payments
        .where((p) {
          if (federationFilter.isEmpty) return true;
          final fed = p.federationId ?? workerById[p.workerId]?.federationRefId;
          return fed == null || federationFilter.contains(fed);
        })
        .map((p) {
          final w = p.workerId != null ? workerById[p.workerId] : null;
          if (w == null) return p;
          return PaymentRecord(
            id: p.id,
            bookingId: p.bookingId,
            customerName: p.customerName,
            workerName: p.workerName,
            workerId: p.workerId,
            amount: p.amount,
            status: p.status,
            escrowStatus: p.escrowStatus,
            date: p.date,
            method: p.method,
            razorpayOrderId: p.razorpayOrderId,
            razorpayPaymentId: p.razorpayPaymentId,
            transferId: p.transferId,
            utrNumber: p.utrNumber,
            payoutStatus: p.payoutStatus,
            payoutReleasedAt: p.payoutReleasedAt,
            federationId: p.federationId ?? w.federationRefId,
            federationName: p.federationName ?? w.guildName,
            workerBankVerified: w.bankVerified,
            workerBankAccountHolder: w.bankAccountHolder,
            workerBankName: w.bankName,
            workerMaskedAccount: w.hasBankDetails ? w.maskedAccountNumber : null,
            workerIfscCode: w.ifscCode,
            workerUpiId: w.upiId,
          );
        })
        .toList();
  }
  @override
  Future<List<Complaint>> getComplaints() async => _complaints;
  @override
  Future<List<WelfareRecord>> getWelfareRecords() async {
    final federationFilter = await _getFederationFilter();
    final combined = List<WelfareRecord>.from(_welfareRecords);

    for (final ins in MockWorkerRepository.sharedInsuranceStore.values) {
      if (ins.workerId == 'test-worker-01') continue;
      final workerMatch = _workers.where((w) => w.id == ins.workerId).toList();
      final worker = workerMatch.isNotEmpty ? workerMatch.first : null;
      final fedId = worker?.federationRefId ?? '11111111-0000-0000-0000-000000000001';
      final fedName = worker?.guildName ?? 'Pune District Labour Cooperative Federation';
      combined.insert(
        0,
        WelfareRecord(
          id: ins.id,
          title: '${ins.formattedSerial} • ${ins.coverageType} (${ins.policyNumber})',
          details: 'Provider: ${ins.providerName} • Cover: ₹${ins.coverageAmount.toStringAsFixed(0)}',
          type: 'Insurance',
          status: ins.status.toDbString(),
          workerId: ins.workerId,
          workerName: worker?.name ?? 'Registered Worker',
          amount: ins.coverageAmount,
          federationId: fedId,
          federationName: fedName,
          sourceTable: 'insurance',
          createdAt: ins.startDate,
          adminRemarks: ins.adminRemarks,
        ),
      );
    }

    for (final item in MockWorkerRepository.sharedWelfareStore) {
      final wid = item['worker_id']?.toString() ?? '';
      final worker = _workers.where((w) => w.id == wid).firstOrNull;
      combined.insert(
        0,
        WelfareRecord(
          id: item['id']?.toString() ?? 'WLF-${wid.hashCode}',
          title: '${item['type'] ?? 'Welfare Benefit'} Request',
          details: item['description']?.toString() ?? '',
          type: item['type']?.toString() ?? 'Tool Upgrade Loan',
          status: item['status']?.toString() ?? 'PENDING',
          workerId: wid,
          workerName: item['worker_name']?.toString() ?? worker?.name ?? 'Registered Worker',
          amount: double.tryParse(item['amount']?.toString() ?? '0') ?? 0.0,
          federationId: item['federation_id']?.toString() ?? worker?.federationRefId,
          federationName: item['federation_name']?.toString() ?? worker?.guildName,
          sourceTable: 'welfare',
          createdAt: DateTime.tryParse(item['created_at']?.toString() ?? ''),
          adminRemarks: item['admin_remarks']?.toString(),
        ),
      );
    }

    if (federationFilter.isEmpty) {
      return combined;
    }
    return combined
        .where((r) => r.federationId == null || r.federationId!.isEmpty || federationFilter.contains(r.federationId))
        .toList();
  }

  @override
  Future<WelfareRecord> createWelfareRecord({
    required String workerId,
    required String type,
    required double amount,
    required String description,
    String status = 'APPROVED',
  }) async {
    final workerMatch = _workers.where((w) => w.id == workerId).toList();
    final worker = workerMatch.isNotEmpty ? workerMatch.first : null;
    final record = WelfareRecord(
      id: 'WLF-${DateTime.now().millisecondsSinceEpoch}',
      title: '$type Benefit',
      details: description.trim().isNotEmpty ? description.trim() : '$type welfare benefit issued',
      type: type,
      status: status,
      workerId: workerId,
      workerName: worker?.name ?? 'Registered Worker',
      amount: amount,
      federationId: worker?.federationRefId,
      federationName: worker?.guildName,
      sourceTable: 'welfare',
      createdAt: DateTime.now(),
    );
    _welfareRecords.insert(0, record);
    return record;
  }

  @override
  Future<void> updateWelfareRecordStatus(
    String recordId, {
    required String status,
    String sourceTable = 'welfare',
    String? workerId,
    String? remarks,
  }) async {
    final upper = status.trim().toUpperCase();
    if (sourceTable == 'insurance' && workerId != null) {
      if (upper == 'APPROVED' || upper == 'ACTIVE') {
        final existing = MockWorkerRepository.sharedInsuranceStore[workerId];
        if (existing != null && existing.isCancelled) {
          await restartWorkerInsurance(workerId, remarks: remarks);
        } else {
          await approveWorkerInsurance(workerId, remarks: remarks);
        }
      } else if (upper == 'CANCELLED' || upper == 'SUSPENDED') {
        await cancelWorkerInsurance(workerId, remarks: remarks);
      } else if (upper == 'REJECTED') {
        await rejectWorkerInsurance(workerId, remarks: remarks);
      }
    }
    final idx = _welfareRecords.indexWhere((r) => r.id == recordId);
    if (idx != -1) {
      _welfareRecords[idx] = _welfareRecords[idx].copyWith(
        status: upper,
        adminRemarks: remarks,
      );
    }
    for (final item in MockWorkerRepository.sharedWelfareStore) {
      if (item['id'] == recordId || (workerId != null && item['worker_id'] == workerId && sourceTable == 'welfare')) {
        item['status'] = upper;
        if (remarks != null && remarks.trim().isNotEmpty) {
          item['admin_remarks'] = remarks.trim();
        }
        item['updated_at'] = DateTime.now().toIso8601String();
      }
    }
  }

  @override
  Future<List<AdminCustomerProfile>> getCustomers() async {
    final federationFilter = await _getFederationFilter();
    if (federationFilter.isEmpty) {
      return _customers;
    }
    return _customers.where((c) {
      if (c.federationId != null && federationFilter.contains(c.federationId)) {
        return true;
      }
      for (final fedId in federationFilter) {
        final pool = FederationModel.activePool;
        final fed = pool.firstWhere(
          (f) => f.id == fedId,
          orElse: () => FederationModel.resolveFederation(federationId: fedId),
        );
        if ((c.district != null && c.district!.toLowerCase() == fed.district.toLowerCase()) ||
            (c.city != null && c.city!.toLowerCase() == fed.city.toLowerCase()) ||
            (c.federationName != null && c.federationName!.toLowerCase().contains(fed.name.toLowerCase()))) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  @override
  Future<void> updateCustomerDetails({
    required String customerId,
    required String fullName,
    required String phone,
    String? email,
    String? state,
    String? district,
    String? city,
    String? area,
    String? address,
    String? federationId,
  }) async {
    final targetFedId = federationId ??
        FederationModel.resolveFederation(
          district: district,
          city: city,
          state: state,
          location: area,
          address: address,
        ).id;
    final fedName = FederationModel.resolveFederation(federationId: targetFedId).name;

    final index = _customers.indexWhere((c) => c.id == customerId);
    if (index != -1) {
      final old = _customers[index];
      _customers[index] = AdminCustomerProfile(
        id: old.id,
        name: fullName.trim(),
        phone: phone.trim(),
        email: email?.trim() ?? old.email,
        totalBookings: old.totalBookings,
        lastBooking: old.lastBooking,
        status: old.status,
        state: state ?? old.state,
        district: district ?? old.district,
        city: city ?? old.city,
        area: area ?? address ?? old.area,
        federationId: targetFedId,
        federationName: fedName,
        createdAt: old.createdAt,
      );
    } else {
      _customers.insert(
        0,
        AdminCustomerProfile(
          id: customerId,
          name: fullName.trim(),
          phone: phone.trim(),
          email: email?.trim(),
          totalBookings: 0,
          lastBooking: DateTime.now(),
          status: 'Active',
          state: state ?? 'Maharashtra',
          district: district ?? 'Pune',
          city: city ?? 'Pune',
          area: area ?? address ?? '',
          federationId: targetFedId,
          federationName: fedName,
          createdAt: DateTime.now(),
        ),
      );
    }
  }

  @override
  Future<void> modifyBooking({
    required String bookingId,
    BookingStatus? status,
    String? scheduledDate,
    String? scheduledTime,
    String? notes,
  }) async {
    await SharedBookingStore.instance.updateBookingDetails(
      bookingId,
      status: status,
      scheduledDate: scheduledDate,
      scheduledTime: scheduledTime,
      notes: notes,
    );
    _recalculateStats();
  }

  @override
  Future<List<AdminService>> getServices() async {
    final federationFilter = await _getFederationFilter();
    if (federationFilter.isEmpty) {
      return List<AdminService>.from(_services);
    }
    return _services
        .where((s) => s.federationId == null || s.federationId!.isEmpty || federationFilter.contains(s.federationId))
        .toList();
  }

  List<WorkerProfile> get pendingVerifications => _workers.where((w) => w.verificationStatus == VerificationStatus.pending).toList();



  final List<WorkerVerificationHistoryItem> _history = [];

  @override
  Future<List<WorkerVerificationHistoryItem>> getVerificationHistory(String workerId) async {
    return _history.where((h) => h.workerId == workerId).toList();
  }

  void _recordHistory(String workerId, String prevStatus, String newStatus, String action, String? remarks) {
    _history.insert(0, WorkerVerificationHistoryItem(
      id: 'vh_${DateTime.now().millisecondsSinceEpoch}',
      workerId: workerId,
      adminId: 'admin_officer_01',
      adminName: 'Federation Officer Desk',
      previousStatus: prevStatus,
      newStatus: newStatus,
      action: action,
      remarks: remarks,
      createdAt: DateTime.now(),
    ));
  }

  @override
  Future<void> startReview(String workerId, {String? remarks}) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      final prev = _workers[index].verificationStatus.name.toUpperCase();
      _workers[index] = _workers[index].copyWith(
        verificationStatus: VerificationStatus.underReview,
        verificationRemarks: remarks ?? 'Federation Officer has initiated document review',
      );
      _recordHistory(workerId, prev, 'UNDER_REVIEW', 'START_REVIEW', remarks);
      _recalculateStats();
      await LifecycleNotificationService.instance.notifyWorkerApprovalStage(
        workerId: workerId,
        workerName: _workers[index].name,
        action: 'START_REVIEW',
        remarks: remarks,
        email: _workers[index].email,
        phone: _workers[index].phone,
      );
    }
  }

  @override
  Future<void> approveWorker(String workerId, {String? remarks}) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      final prev = _workers[index].verificationStatus.name.toUpperCase();
      final updatedProfile = _workers[index].copyWith(
        verificationStatus: VerificationStatus.approved,
        isVerified: true,
        isAvailable: true,
        verificationRemarks: remarks ?? 'Verified by Federation Officer',
      );
      _workers[index] = updatedProfile;
      _recordHistory(workerId, prev, 'APPROVED', 'APPROVE', remarks);
      _recalculateStats();

      // Ensure approved worker is immediately accessible in Customer console
      final catId = updatedProfile.skills.any((s) => s.toLowerCase().contains('elect'))
          ? 'c1'
          : updatedProfile.skills.any((s) => s.toLowerCase().contains('clean'))
              ? 'c4'
              : 'c2';

      MockCustomerRepository.registerOrUpdateWorker(Worker(
        id: updatedProfile.id,
        name: updatedProfile.name,
        categoryId: catId,
        rate: 349,
        rating: updatedProfile.rating,
        reviewCount: updatedProfile.reviewCount,
        jobsCompleted: updatedProfile.completedJobs,
        distanceKm: 1.8,
        experience: updatedProfile.experience,
        availability: 'Available Today',
        specializations: updatedProfile.skills,
        locationTag: updatedProfile.serviceLocation.contains('Pune')
            ? updatedProfile.serviceLocation
            : '${updatedProfile.serviceLocation}, Pune',
        imageUrl: updatedProfile.profileImage,
        customTag: 'Union Approved Artisan',
        bio: 'Certified union artisan registered with Pune Cooperative Federation.',
        federationId: updatedProfile.guildId,
        insuranceAmount: 'Up to ₹1,50,000',
        languages: const ['मराठी', 'हिंदी'],
        serviceAreas: [
          updatedProfile.serviceLocation.replaceAll(', Pune', '').trim(),
          'Pune',
          'All Areas'
        ],
        isUnionGold: true,
        isCoopMaster: true,
        workerCode: updatedProfile.formattedWorkerId.startsWith('SS-') ? updatedProfile.formattedWorkerId : updatedProfile.workerCode,
        workerSerial: updatedProfile.workerSerial,
        countryCode: updatedProfile.countryCode,
        guildId: updatedProfile.guildId,
        federationRefId: updatedProfile.federationRefId,
        federationName: updatedProfile.guildName,
        district: updatedProfile.district,
        city: updatedProfile.city,
      ));

      await LifecycleNotificationService.instance.notifyWorkerApprovalStage(
        workerId: workerId,
        workerName: updatedProfile.name,
        action: 'APPROVE',
        remarks: remarks,
        workerCode: updatedProfile.formattedWorkerId,
        email: updatedProfile.email,
        phone: updatedProfile.phone,
      );
    }
  }

  @override
  Future<void> requestChanges(String workerId, {required String remarks}) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      final prev = _workers[index].verificationStatus.name.toUpperCase();
      _workers[index] = _workers[index].copyWith(
        verificationStatus: VerificationStatus.changesRequired,
        isVerified: false,
        verificationRemarks: remarks,
      );
      _recordHistory(workerId, prev, 'CHANGES_REQUIRED', 'REQUEST_CHANGES', remarks);
      _recalculateStats();
      await LifecycleNotificationService.instance.notifyWorkerApprovalStage(
        workerId: workerId,
        workerName: _workers[index].name,
        action: 'REQUEST_CHANGES',
        remarks: remarks,
        email: _workers[index].email,
        phone: _workers[index].phone,
      );
    }
  }

  @override
  Future<void> rejectWorker(String workerId, {String? remarks}) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      final prev = _workers[index].verificationStatus.name.toUpperCase();
      _workers[index] = _workers[index].copyWith(
        verificationStatus: VerificationStatus.rejected,
        isVerified: false,
        isAvailable: false,
        verificationRemarks: remarks ?? 'Application rejected',
      );
      _recordHistory(workerId, prev, 'REJECTED', 'REJECT', remarks);
      _recalculateStats();
      await LifecycleNotificationService.instance.notifyWorkerApprovalStage(
        workerId: workerId,
        workerName: _workers[index].name,
        action: 'REJECT',
        remarks: remarks,
        email: _workers[index].email,
        phone: _workers[index].phone,
      );
    }
  }

  @override
  Future<void> updateComplaintStatus(String complaintId, ComplaintStatus newStatus) async {
    final index = _complaints.indexWhere((c) => c.id == complaintId);
    if (index != -1) {
      final old = _complaints[index];
      _complaints[index] = Complaint(
        id: old.id,
        customerName: old.customerName,
        workerName: old.workerName,
        bookingId: old.bookingId,
        subject: old.subject,
        description: old.description,
        date: old.date,
        priority: old.priority,
        status: newStatus,
      );
      
    }
  }

  @override
  Future<void> toggleServiceStatus(String serviceId) async {
    final index = _services.indexWhere((s) => s.id == serviceId);
    if (index != -1) {
      final old = _services[index];
      _services[index] = old.copyWith(
        status: old.status == ServiceStatus.active ? ServiceStatus.inactive : ServiceStatus.active,
      );
    }
  }

  @override
  Future<AdminService> addService({
    required String name,
    required String icon,
    String? description,
    String? category,
    String? federationId,
    String? federationName,
    bool isActive = true,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw Exception('Service name is required.');
    }
    String? effectiveFedId = federationId?.trim().isNotEmpty == true ? federationId!.trim() : null;
    String? effectiveFedName = federationName?.trim().isNotEmpty == true ? federationName!.trim() : null;

    if (effectiveFedId == null) {
      final filter = await _getFederationFilter();
      if (filter.isNotEmpty) {
        effectiveFedId = filter.first;
      }
    }
    if (effectiveFedId != null && effectiveFedName == null) {
      final match = FederationModel.defaultFederations.where((f) => f.id == effectiveFedId).toList();
      if (match.isNotEmpty) {
        effectiveFedName = match.first.name;
      }
    }

    final created = AdminService(
      id: 'S_${DateTime.now().microsecondsSinceEpoch}',
      name: cleanName,
      icon: icon.trim().isNotEmpty ? icon.trim() : 'build',
      status: isActive ? ServiceStatus.active : ServiceStatus.inactive,
      description: description?.trim().isNotEmpty == true ? description!.trim() : null,
      category: category?.trim().isNotEmpty == true ? category!.trim() : 'General',
      federationId: effectiveFedId,
      federationName: effectiveFedName,
    );
    _services.add(created);
    return created;
  }

  @override
  Future<AdminService> updateService(
    String serviceId, {
    required String name,
    required String icon,
    String? description,
    String? category,
    String? federationId,
    String? federationName,
    required bool isActive,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw Exception('Service name is required.');
    }
    final index = _services.indexWhere((s) => s.id == serviceId);
    if (index == -1) {
      throw Exception('Service not found.');
    }
    final cleanFedId = federationId?.trim().isNotEmpty == true ? federationId!.trim() : null;
    String? cleanFedName = federationName?.trim().isNotEmpty == true ? federationName!.trim() : null;
    if (cleanFedId != null && cleanFedName == null) {
      final match = FederationModel.defaultFederations.where((f) => f.id == cleanFedId).toList();
      if (match.isNotEmpty) {
        cleanFedName = match.first.name;
      }
    }
    final updated = _services[index].copyWith(
      name: cleanName,
      icon: icon.trim().isNotEmpty ? icon.trim() : _services[index].icon,
      status: isActive ? ServiceStatus.active : ServiceStatus.inactive,
      description: description?.trim().isNotEmpty == true ? description!.trim() : null,
      category: category?.trim().isNotEmpty == true ? category!.trim() : 'General',
      federationId: cleanFedId,
      federationName: cleanFedName,
      clearFederation: cleanFedId == null,
    );
    _services[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteService(String serviceId) async {
    _services.removeWhere((s) => s.id == serviceId);
  }

  @override
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus) async {
    await SharedBookingStore.instance.updateBookingStatus(bookingId, newStatus);
    _recalculateStats();
  }

  void _recalculateStats() {
    final bookings = SharedBookingStore.instance.getAllBookings();
    _dashboardStats = AdminDashboardStats(
      totalWorkers: _workers.length,
      verifiedWorkers: _workers.where((w) => w.verificationStatus == VerificationStatus.approved).length,
      pendingVerifications: _workers.where((w) => w.verificationStatus == VerificationStatus.pending).length,
      activeBookings: bookings.where((b) => b.status != BookingStatus.completed && b.status != BookingStatus.rejected && b.status != BookingStatus.cancelled).length,
      escrowLocked: 148200.0,
      welfarePool: 482000.0,
      fairWorkIndex: 88.0,
    );
    notifyDashboardChange();
  }

  void _initializeMockData() {
    _workers = [
      WorkerProfile(
        id: 'W1',
        name: 'Ganesh Shinde',
        profileImage: '',
        phone: '+91 98765 43210',
        skills: ['Electrician'],
        experience: '5+ years',
        serviceLocation: 'Pune West',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-01',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.8,
        completedJobs: 18,
        earnings: 14280,
        isAvailable: true,
        isVerified: false,
        verificationStatus: VerificationStatus.pending,
        trade: 'Electrician',
        primarySkill: 'Wiring & Panels',
        registeredAt: DateTime.now().subtract(const Duration(days: 3)),
      ),
      WorkerProfile(
        id: 'W2',
        name: 'Sunita Kamble',
        profileImage: '',
        phone: '+91 98765 43211',
        skills: ['Deep Cleaning'],
        experience: '3+ years',
        serviceLocation: 'Shivaji Nagar',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-02',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.9,
        completedJobs: 45,
        earnings: 28000,
        isAvailable: true,
        isVerified: false,
        verificationStatus: VerificationStatus.pending,
        trade: 'Housekeeping',
        primarySkill: 'Deep Sanitization',
        registeredAt: DateTime.now().subtract(const Duration(days: 5)),
      ),
      WorkerProfile(
        id: 'W3',
        name: 'Ramesh Deshpande',
        profileImage: '',
        phone: '+91 98765 43212',
        skills: ['Plumber'],
        experience: '10+ years',
        serviceLocation: 'Kothrud',
        district: 'Pune',
        state: 'Maharashtra',
        guildId: 'MH-PUN-03',
        guildName: 'Pune District Labour Cooperative Federation',
        federationRefId: '11111111-0000-0000-0000-000000000001',
        rating: 4.7,
        completedJobs: 120,
        earnings: 85000,
        isAvailable: true,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        trade: 'Plumber',
        primarySkill: 'Pipe Fitting & Leakage',
        registeredAt: DateTime.now().subtract(const Duration(days: 20)),
      ),
      WorkerProfile(
        id: 'W4',
        name: 'Kavita More',
        profileImage: '',
        phone: '+91 98765 43213',
        skills: ['Carpenter'],
        experience: '7+ years',
        serviceLocation: 'Panchavati',
        district: 'Nashik',
        state: 'Maharashtra',
        guildId: 'MH-NSK-01',
        guildName: 'Nashik District Artisans Cooperative Union',
        federationRefId: '22222222-0000-0000-0000-000000000002',
        rating: 4.8,
        completedJobs: 62,
        earnings: 52000,
        isAvailable: true,
        isVerified: false,
        verificationStatus: VerificationStatus.pending,
        trade: 'Carpenter',
        primarySkill: 'Furniture & Woodwork',
        registeredAt: DateTime.now().subtract(const Duration(days: 2)),
      ),
      WorkerProfile(
        id: 'W5',
        name: 'Mohd Rafiq',
        profileImage: '',
        phone: '+91 98765 43214',
        skills: ['Painter'],
        experience: '8+ years',
        serviceLocation: 'Andheri West',
        district: 'Mumbai City',
        state: 'Maharashtra',
        guildId: 'MH-MUM-01',
        guildName: 'Mumbai Metropolitan Labour Federation',
        federationRefId: '33333333-0000-0000-0000-000000000003',
        rating: 4.6,
        completedJobs: 88,
        earnings: 67000,
        isAvailable: true,
        isVerified: false,
        verificationStatus: VerificationStatus.pending,
        trade: 'Painter',
        primarySkill: 'Interior Texture Painting',
        registeredAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
      WorkerProfile(
        id: 'W6',
        name: 'Santosh Bisen',
        profileImage: '',
        phone: '+91 98765 43215',
        skills: ['Mason'],
        experience: '12+ years',
        serviceLocation: 'Sitabuldi',
        district: 'Nagpur',
        state: 'Maharashtra',
        guildId: 'MH-NGP-01',
        guildName: 'Nagpur District Shramik Cooperative Union',
        federationRefId: '55555555-0000-0000-0000-000000000005',
        rating: 4.9,
        completedJobs: 140,
        earnings: 94000,
        isAvailable: true,
        isVerified: true,
        verificationStatus: VerificationStatus.approved,
        trade: 'Mason',
        primarySkill: 'Tiling & Structural Masonry',
        registeredAt: DateTime.now().subtract(const Duration(days: 45)),
      ),
    ];

    _customers = [
      AdminCustomerProfile(
        id: 'C1',
        name: 'Amit Patil',
        phone: '+91 9988776655',
        email: 'amit.patil@gmail.com',
        totalBookings: 5,
        lastBooking: DateTime.now().subtract(const Duration(days: 2)),
        status: 'Active',
        city: 'Pune',
        district: 'Pune',
        state: 'Maharashtra',
        area: 'Kothrud',
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
        createdAt: DateTime.now().subtract(const Duration(days: 60)),
      ),
      AdminCustomerProfile(
        id: 'C2',
        name: 'Neha Sharma',
        phone: '+91 9988776656',
        email: 'neha.sharma@gmail.com',
        totalBookings: 12,
        lastBooking: DateTime.now().subtract(const Duration(days: 10)),
        status: 'Active',
        city: 'Pune',
        district: 'Pune',
        state: 'Maharashtra',
        area: 'Baner',
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
        createdAt: DateTime.now().subtract(const Duration(days: 120)),
      ),
      AdminCustomerProfile(
        id: 'C3',
        name: 'Rajesh Jadhav',
        phone: '+91 9988776657',
        email: 'rajesh.jadhav@gmail.com',
        totalBookings: 3,
        lastBooking: DateTime.now().subtract(const Duration(days: 4)),
        status: 'Active',
        city: 'Nashik',
        district: 'Nashik',
        state: 'Maharashtra',
        area: 'College Road',
        federationId: '22222222-0000-0000-0000-000000000002',
        federationName: 'Nashik District Artisans Cooperative Union',
        createdAt: DateTime.now().subtract(const Duration(days: 30)),
      ),
      AdminCustomerProfile(
        id: 'C4',
        name: 'Priya Merchant',
        phone: '+91 9988776658',
        email: 'priya.merchant@gmail.com',
        totalBookings: 9,
        lastBooking: DateTime.now().subtract(const Duration(days: 1)),
        status: 'Active',
        city: 'Mumbai',
        district: 'Mumbai City',
        state: 'Maharashtra',
        area: 'Bandra West',
        federationId: '33333333-0000-0000-0000-000000000003',
        federationName: 'Mumbai Metropolitan Labour Federation',
        createdAt: DateTime.now().subtract(const Duration(days: 90)),
      ),
      AdminCustomerProfile(
        id: 'C5',
        name: 'Manoj Verma',
        phone: '+91 9988776659',
        email: 'manoj.verma@gmail.com',
        totalBookings: 2,
        lastBooking: DateTime.now().subtract(const Duration(days: 15)),
        status: 'Active',
        city: 'Nagpur',
        district: 'Nagpur',
        state: 'Maharashtra',
        area: 'Dharampeth',
        federationId: '55555555-0000-0000-0000-000000000005',
        federationName: 'Nagpur District Shramik Cooperative Union',
        createdAt: DateTime.now().subtract(const Duration(days: 15)),
      ),
    ];



    _payments = [
      PaymentRecord(
        id: 'P1',
        bookingId: 'SS-8942',
        customerName: 'Neha Sharma',
        workerName: 'Ganesh Shinde',
        workerId: 'W1',
        amount: 800,
        status: PaymentStatus.paid,
        escrowStatus: EscrowStatus.held,
        date: DateTime.now().subtract(const Duration(days: 1)),
        method: 'UPI',
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
      ),
      PaymentRecord(
        id: 'P2',
        bookingId: 'SS-8941',
        customerName: 'Amit Patil',
        workerName: 'Ramesh Deshpande',
        workerId: 'W2',
        amount: 120,
        status: PaymentStatus.pending,
        escrowStatus: EscrowStatus.notFunded,
        date: DateTime.now(),
        method: 'Escrow',
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
      ),
    ];

    _complaints = [
      Complaint(
        id: 'CMP-01',
        customerName: 'Amit Patil',
        workerName: 'Ramesh Deshpande',
        bookingId: 'SS-8941',
        subject: 'Extra Pipe Fitting Charge',
        description: 'Plumber replaced an unlisted brass elbow fitting due to leakage risk. Customer requested guild tariff verification.',
        date: DateTime.now().subtract(const Duration(hours: 5)),
        priority: 'High',
        status: ComplaintStatus.open,
      ),
      Complaint(
        id: 'CMP-02',
        customerName: 'Pooja Kulkarni',
        workerName: 'Sunil Jadhav',
        bookingId: 'SS-7712',
        subject: 'Delayed Arrival by 35 Minutes',
        description: 'Electrician delayed due to heavy traffic on Shivaji Nagar road. Dispute mediated and resolved.',
        date: DateTime.now().subtract(const Duration(days: 1)),
        priority: 'Normal',
        status: ComplaintStatus.resolved,
      ),
    ];

    _welfareRecords = [
      WelfareRecord(
        id: 'WLF-01',
        title: 'Tool Loan Applications',
        details: '2 requests • Subsidized 4% APR tool kit grant',
        type: 'Loan',
        status: 'Pending Review',
        workerId: 'W1',
        workerName: 'Ramesh Kulkarni',
        amount: 15000,
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
        sourceTable: 'welfare',
        createdAt: DateTime.now().subtract(const Duration(hours: 6)),
      ),
      WelfareRecord(
        id: 'WLF-02',
        title: 'Hospitalization Cover Claim',
        details: '1 claim • Ward #12 Cashless Pool • ₹5,00,000 Group Cover',
        type: 'Insurance',
        status: 'Pending Review',
        workerId: 'W2',
        workerName: 'Suresh Pawar',
        amount: 500000,
        federationId: '11111111-0000-0000-0000-000000000001',
        federationName: 'Pune District Labour Cooperative Federation',
        sourceTable: 'insurance',
        createdAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ];

    _services = [
      AdminService(id: 'S1', name: 'Electrician', icon: 'electric_bolt', status: ServiceStatus.active),
      AdminService(id: 'S2', name: 'Plumber', icon: 'plumbing', status: ServiceStatus.active),
      AdminService(id: 'S3', name: 'Cleaner', icon: 'cleaning_services', status: ServiceStatus.active),
      AdminService(id: 'S4', name: 'Carpenter', icon: 'carpenter', status: ServiceStatus.active),
    ];

    _recalculateStats();
  }

  @override
  Future<void> suspendWorker(String workerId, {String? remarks}) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      final prev = _workers[index].verificationStatus.name.toUpperCase();
      _workers[index] = _workers[index].copyWith(
        verificationStatus: VerificationStatus.suspended,
        isVerified: false,
        isAvailable: false,
        verificationRemarks: remarks ?? 'Account suspended by administrator',
      );
      _recordHistory(workerId, prev, 'SUSPENDED', 'SUSPEND', remarks);
      _recalculateStats();
    }
  }

  final Map<String, List<Map<String, dynamic>>> _mockDocsMap = {};

  @override
  Future<List<Map<String, dynamic>>> getWorkerDocuments(String workerId) async {
    final baseDocs = _mockDocsMap.putIfAbsent(workerId, () => [
      {
        'id': 'doc_${workerId}_01',
        'worker_id': workerId,
        'document_type': 'IDENTITY',
        'file_name': 'aadhaar_card_${workerId.toLowerCase()}.pdf',
        'mime_type': 'application/pdf',
        'file_size': 1024 * 450,
        'storage_path': '$workerId/IDENTITY-sample.pdf',
        'status': 'PENDING',
        'created_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
      },
      {
        'id': 'doc_${workerId}_02',
        'worker_id': workerId,
        'document_type': 'ADDRESS',
        'file_name': 'electricity_bill_pune.jpg',
        'mime_type': 'image/jpeg',
        'file_size': 1024 * 780,
        'storage_path': '$workerId/ADDRESS-sample.jpg',
        'status': 'PENDING',
        'created_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
      },
      {
        'id': 'doc_${workerId}_03',
        'worker_id': workerId,
        'document_type': 'SKILL_CERTIFICATE',
        'file_name': 'iti_trade_certificate.pdf',
        'mime_type': 'application/pdf',
        'file_size': 1024 * 920,
        'storage_path': '$workerId/SKILL_CERTIFICATE-sample.pdf',
        'status': 'PENDING',
        'created_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
      },
    ]);

    final uploaded = await MockWorkerRepository().getVerificationDocuments(workerId);
    for (final up in uploaded) {
      final type = up['document_type']?.toString();
      final idx = baseDocs.indexWhere((d) => d['document_type'] == type);
      if (idx == -1) {
        baseDocs.add(Map<String, dynamic>.from(up));
      } else if (baseDocs[idx]['id'] != up['id']) {
        baseDocs[idx] = Map<String, dynamic>.from(up);
      }
    }
    return baseDocs;
  }

  @override
  Future<void> updateDocumentStatus(String documentId, String status, {String? remarks}) async {
    String? matchedWorkerId;
    String? docType;
    for (final entry in _mockDocsMap.entries) {
      final docList = entry.value;
      final idx = docList.indexWhere((d) => d['id'] == documentId);
      if (idx != -1) {
        matchedWorkerId = entry.key;
        docType = docList[idx]['document_type']?.toString();
        docList[idx]['status'] = status;
        if (remarks != null) {
          docList[idx]['admin_remarks'] = remarks;
          docList[idx]['rejection_reason'] = remarks;
        }
        break;
      }
    }
    if (matchedWorkerId != null) {
      final action = status == 'APPROVED'
          ? 'DOCUMENT_APPROVED'
          : status == 'RESUBMIT'
              ? 'DOCUMENT_RESUBMISSION_REQUESTED'
              : 'DOCUMENT_FLAGGED';
      _recordHistory(matchedWorkerId, 'PENDING', status, action, remarks ?? 'Document ${docType ?? ''} status changed to $status');
      if (docType?.toUpperCase() == 'BANK_PASSBOOK') {
        final norm = status.trim().toUpperCase();
        final isApp = norm == 'APPROVED';
        final wIdx = _workers.indexWhere((w) => w.id == matchedWorkerId);
        if (wIdx != -1) {
          _workers[wIdx] = _workers[wIdx].copyWith(
            bankVerified: isApp,
            bankVerificationStatus: norm,
            bankVerificationRemarks: remarks ?? _workers[wIdx].bankVerificationRemarks,
          );
        }
        final mockWorkerRepo = MockWorkerRepository();
        if (mockWorkerRepo.currentWorker.id == matchedWorkerId) {
          mockWorkerRepo.currentWorker = mockWorkerRepo.currentWorker.copyWith(
            bankVerified: isApp,
            bankVerificationStatus: norm,
            bankVerificationRemarks: remarks ?? mockWorkerRepo.currentWorker.bankVerificationRemarks,
          );
        }
        await PersistentTicketStore.resolveBankRequest(
          requestId: 'BANK-$matchedWorkerId',
          workerId: matchedWorkerId,
          status: norm,
          remarks: remarks,
        );
      }
    }
    await Future.delayed(const Duration(milliseconds: 100));
  }

  @override
  Future<void> updateWorkerBankVerificationStatus(
    String workerId, {
    required String status,
    String? remarks,
  }) async {
    final normalized = status.trim().toUpperCase();
    final isApproved = normalized == 'APPROVED';
    final idx = _workers.indexWhere((w) => w.id == workerId);
    if (idx != -1) {
      _workers[idx] = _workers[idx].copyWith(
        bankVerified: isApproved,
        bankVerificationStatus: normalized,
        bankVerificationRemarks: remarks?.trim(),
      );
    }
    final mockWorkerRepo = MockWorkerRepository();
    if (mockWorkerRepo.currentWorker.id == workerId) {
      mockWorkerRepo.currentWorker = mockWorkerRepo.currentWorker.copyWith(
        bankVerified: isApproved,
        bankVerificationStatus: normalized,
        bankVerificationRemarks: remarks?.trim(),
      );
    }
    final docs = await getWorkerDocuments(workerId);
    for (final d in docs) {
      if (d['document_type']?.toString().toUpperCase() == 'BANK_PASSBOOK') {
        d['status'] = normalized;
        if (remarks != null && remarks.trim().isNotEmpty) {
          d['rejection_reason'] = remarks.trim();
          d['admin_remarks'] = remarks.trim();
        }
      }
    }
    await PersistentTicketStore.resolveBankRequest(
      requestId: 'BANK-$workerId',
      workerId: workerId,
      status: normalized,
      remarks: remarks?.trim(),
    );
    _recordHistory(
      workerId,
      'PENDING',
      normalized,
      isApproved ? 'BANK_VERIFIED' : 'BANK_$normalized',
      remarks ?? 'Bank details marked $normalized',
    );
    if (AppConfig.useMockData) {
      final w = _workers.where((e) => e.id == workerId).firstOrNull;
      await LifecycleNotificationService.instance.notifyApprovalEvent(
        recipientUserId: workerId,
        recipientName: w?.name ?? 'ShramSetu Partner',
        stageLabel: isApproved ? 'Bank Approved' : 'Bank $normalized',
        title: isApproved
            ? 'Bank Account & Passbook Verified'
            : 'Bank Verification Update ($normalized)',
        body: isApproved
            ? 'Your bank account and passbook are approved for direct payouts.'
            : 'Bank verification status updated to $normalized.',
        email: w?.email,
        phone: w?.phone,
      );
    }
  }

  @override
  Future<WorkerInsuranceModel?> getWorkerInsurance(String workerId) async {
    return MockWorkerRepository.sharedInsuranceStore[workerId];
  }

  @override
  Future<void> updateWorkerInsurance(WorkerInsuranceModel insurance) async {
    MockWorkerRepository.sharedInsuranceStore[insurance.workerId] = insurance;
  }

  @override
  Future<WorkerInsuranceModel> approveWorkerInsurance(String workerId, {String? remarks}) async {
    final existing = MockWorkerRepository.sharedInsuranceStore[workerId];
    if (existing != null && existing.isApproved && existing.policyNumber.startsWith('POL-')) {
      return existing;
    }
    final serial = existing?.requestSerial ?? MockWorkerRepository.allocateNextInsuranceSerial();
    final series = existing?.policySeries ?? WorkerInsuranceModel.currentSeriesPrefix();
    final policyNumber = (existing != null && existing.policyNumber.startsWith('POL-'))
        ? existing.policyNumber
        : WorkerInsuranceModel.generateSeriesPolicyNumber(serialNumber: serial);

    final approved = WorkerInsuranceModel(
      workerId: workerId,
      policyNumber: policyNumber,
      coverageAmount: existing?.coverageAmount ?? 500000.0,
      coverageType: existing?.coverageType ?? 'Accidental & Medical Health Cover',
      status: InsuranceStatus.active,
      verificationStatus: InsuranceVerificationStatus.verified,
      providerName: existing?.providerName ?? 'Maharashtra State Cooperative Labour Federation Welfare Pool',
      claimSupportPhone: '1800-266-9090',
      claimInstructions: 'In case of workplace injury or hospitalization, notify your local federation secretary within 48 hours with hospital discharge summary.',
      startDate: DateTime.now(),
      expiryDate: DateTime.now().add(const Duration(days: 365)),
      adminRemarks: remarks ?? 'Approved and policy issued by Federation Admin',
      isExternalIntegrationPending: true,
      requestSerial: serial,
      policySeries: series,
    );
    MockWorkerRepository.sharedInsuranceStore[workerId] = approved;
    return approved;
  }

  @override
  Future<WorkerInsuranceModel> cancelWorkerInsurance(String workerId, {String? remarks}) async {
    final existing = MockWorkerRepository.sharedInsuranceStore[workerId];
    if (existing == null) {
      throw Exception('No insurance policy found for this worker.');
    }
    final cancelled = existing.copyWith(
      status: InsuranceStatus.cancelled,
      adminRemarks: (remarks != null && remarks.trim().isNotEmpty)
          ? remarks.trim()
          : 'Policy cancelled by Federation Admin',
    );
    MockWorkerRepository.sharedInsuranceStore[workerId] = cancelled;
    return cancelled;
  }

  @override
  Future<WorkerInsuranceModel> restartWorkerInsurance(String workerId, {String? remarks}) async {
    final existing = MockWorkerRepository.sharedInsuranceStore[workerId];
    if (existing == null) {
      return approveWorkerInsurance(workerId, remarks: remarks ?? 'Policy restarted and issued by Federation Admin');
    }
    final serial = existing.requestSerial ?? MockWorkerRepository.allocateNextInsuranceSerial();
    final series = existing.policySeries ?? WorkerInsuranceModel.currentSeriesPrefix();
    final policyNumber = (existing.policyNumber.startsWith('POL-') && existing.policyNumber != 'PENDING_APPROVAL')
        ? existing.policyNumber
        : WorkerInsuranceModel.generateSeriesPolicyNumber(serialNumber: serial);

    final restarted = existing.copyWith(
      policyNumber: policyNumber,
      requestSerial: serial,
      policySeries: series,
      status: InsuranceStatus.active,
      verificationStatus: InsuranceVerificationStatus.verified,
      startDate: DateTime.now(),
      expiryDate: DateTime.now().add(const Duration(days: 365)),
      adminRemarks: (remarks != null && remarks.trim().isNotEmpty)
          ? remarks.trim()
          : 'Policy restarted by Federation Admin',
    );
    MockWorkerRepository.sharedInsuranceStore[workerId] = restarted;
    return restarted;
  }

  @override
  Future<WorkerInsuranceModel> rejectWorkerInsurance(String workerId, {String? remarks}) async {
    final existing = MockWorkerRepository.sharedInsuranceStore[workerId];
    final rejected = (existing ??
            WorkerInsuranceModel(
              workerId: workerId,
              policyNumber: 'PENDING_APPROVAL',
            ))
        .copyWith(
      status: InsuranceStatus.suspended,
      verificationStatus: InsuranceVerificationStatus.rejected,
      adminRemarks: (remarks != null && remarks.trim().isNotEmpty)
          ? remarks.trim()
          : 'Application rejected after review',
    );
    MockWorkerRepository.sharedInsuranceStore[workerId] = rejected;
    return rejected;
  }

  @override
  Future<void> transferWorkerFederation(
    String workerId,
    String newFederationId,
    String newFederationName, {
    String? reason,
  }) async {
    final idx = _workers.indexWhere((w) => w.id == workerId);
    if (idx != -1) {
      final old = _workers[idx];
      final pool = FederationModel.activePool;
      final targetFed = pool.firstWhere(
        (f) => f.id == newFederationId,
        orElse: () => FederationModel.resolveFederation(
          federationId: newFederationId,
          federationName: newFederationName,
        ),
      );
      _workers[idx] = WorkerProfile(
        id: old.id,
        name: old.name,
        phone: old.phone,
        profileImage: old.profileImage,
        skills: old.skills,
        experience: old.experience,
        rating: old.rating,
        completedJobs: old.completedJobs,
        isVerified: old.isVerified,
        isAvailable: old.isAvailable,
        verificationStatus: old.verificationStatus,
        earnings: old.earnings,
        guildId: old.guildId,
        guildName: newFederationName,
        serviceLocation: targetFed.city.isNotEmpty ? targetFed.city : targetFed.district,
        dob: old.dob,
        gender: old.gender,
        district: targetFed.district,
        city: targetFed.city,
        state: targetFed.state,
        pinCode: old.pinCode,
        trade: old.trade,
        primarySkill: old.primarySkill,
        skillLevel: old.skillLevel,
        membershipId: old.membershipId,
        verificationRemarks: old.verificationRemarks,
        registeredAt: old.registeredAt,
        federationRefId: newFederationId,
      );
    }
  }

  void resetMockData() {
    _initializeMockData();
    _federationAdmins.clear();
    _federationAdmins.addAll([
      {
        'id': 'scope-pune-admin-1',
        'user_id': 'ambekar-devesh-pune-uid',
        'email': 'ambekardevesh2@gmail.com',
        'full_name': 'Devesh Ambekar',
        'phone': '+91 98220 12345',
        'role': 'FEDERATION_ADMIN',
        'federation_id': '11111111-0000-0000-0000-000000000001',
        'federation_name': 'Pune District Labour Cooperative Federation',
        'scope_level': 'FEDERATION',
        'is_active': true,
        'created_at': DateTime.now().toIso8601String(),
      },
      {
        'id': 'scope-nashik-admin-1',
        'user_id': 'adil-atar-nashik-uid',
        'email': 'adilatar9494@gmail.com',
        'full_name': 'Adil Atar',
        'phone': '7822027271',
        'role': 'FEDERATION_ADMIN',
        'federation_id': '22222222-0000-0000-0000-000000000002',
        'federation_name': 'Nashik District Artisans Cooperative Union',
        'scope_level': 'FEDERATION',
        'is_active': true,
        'created_at': DateTime.now().toIso8601String(),
      },
    ]);
  }

  final List<Map<String, dynamic>> _federationAdmins = [
    {
      'id': 'scope-pune-admin-1',
      'user_id': 'ambekar-devesh-pune-uid',
      'email': 'ambekardevesh2@gmail.com',
      'full_name': 'Devesh Ambekar',
      'phone': '+91 98220 12345',
      'role': 'FEDERATION_ADMIN',
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
      'scope_level': 'FEDERATION',
      'is_active': true,
      'created_at': DateTime.now().toIso8601String(),
    },
    {
      'id': 'scope-nashik-admin-1',
      'user_id': 'adil-atar-nashik-uid',
      'email': 'adilatar9494@gmail.com',
      'full_name': 'Adil Atar',
      'phone': '7822027271',
      'role': 'FEDERATION_ADMIN',
      'federation_id': '22222222-0000-0000-0000-000000000002',
      'federation_name': 'Nashik District Artisans Cooperative Union',
      'scope_level': 'FEDERATION',
      'is_active': true,
      'created_at': DateTime.now().toIso8601String(),
    },
  ];

  @override
  Future<Map<String, dynamic>> createFederationAdmin({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required String federationId,
  }) async {
    final entry = {
      'id': 'scope-${DateTime.now().millisecondsSinceEpoch}',
      'user_id': 'user-${DateTime.now().millisecondsSinceEpoch}',
      'email': email.trim().toLowerCase(),
      'full_name': fullName.trim(),
      'phone': phone.trim(),
      'role': 'FEDERATION_ADMIN',
      'federation_id': federationId,
      'scope_level': 'FEDERATION',
      'is_active': true,
      'created_at': DateTime.now().toIso8601String(),
    };
    _federationAdmins.add(entry);
    return {'success': true, 'admin': entry};
  }

  @override
  Future<List<Map<String, dynamic>>> getFederationAdmins({String? federationId}) async {
    if (federationId != null) {
      return _federationAdmins.where((a) => a['federation_id'] == federationId).toList();
    }
    return List.from(_federationAdmins);
  }

  @override
  Future<void> reassignFederationAdmin({
    required String userId,
    required String newFederationId,
    String? oldFederationId,
  }) async {
    final index = _federationAdmins.indexWhere((a) =>
        a['user_id'] == userId &&
        (oldFederationId == null || a['federation_id'] == oldFederationId));
    if (index != -1) {
      final old = _federationAdmins[index];
      String newFedName = 'Assigned Cooperative';
      final fed = FederationModel.defaultFederations.where((f) => f.id == newFederationId).firstOrNull;
      if (fed != null) {
        newFedName = fed.name;
      }
      _federationAdmins[index] = {
        ...old,
        'federation_id': newFederationId,
        'federation_name': newFedName,
        'updated_at': DateTime.now().toIso8601String(),
      };
    }
  }

  @override
  Future<void> removeFederationAdmin({
    required String userId,
    required String federationId,
  }) async {
    _federationAdmins.removeWhere((a) =>
        a['user_id'] == userId && a['federation_id'] == federationId);
  }

  @override
  Future<void> resetFederationAdminPassword({
    required String userId,
    required String newPassword,
    bool requirePasswordChange = true,
  }) async {
    final index = _federationAdmins.indexWhere((a) => a['user_id'] == userId || a['email'] == userId);
    if (index != -1) {
      _federationAdmins[index] = {
        ..._federationAdmins[index],
        'requires_password_change': requirePasswordChange,
        'password': newPassword,
        'updated_at': DateTime.now().toIso8601String(),
      };
    }
  }

  @override
  Future<void> updateFederationAdminDetails({
    required String userId,
    String? fullName,
    String? phone,
  }) async {
    final index = _federationAdmins.indexWhere((a) => a['user_id'] == userId || a['email'] == userId);
    if (index != -1) {
      final old = _federationAdmins[index];
      _federationAdmins[index] = {
        ...old,
        if (fullName != null && fullName.trim().isNotEmpty) 'full_name': fullName.trim(),
        if (phone != null) 'phone': phone.trim(),
        'updated_at': DateTime.now().toIso8601String(),
      };
    }
  }

  @override
  Future<void> updateWorkerServiceAreas(String workerId, List<String> serviceAreas) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    final firstLoc = serviceAreas.isNotEmpty ? serviceAreas.first : 'Pune';
    if (index != -1) {
      _workers[index] = _workers[index].copyWith(
        serviceAreas: serviceAreas,
        serviceLocation: firstLoc,
      );
    }
    await MockWorkerRepository().updateWorkerServiceAreas(workerId, serviceAreas);
  }

  @override
  Future<void> updateWorkerSkills(
    String workerId, {
    required String trade,
    required String primarySkill,
    String? skillLevel,
    int? experienceYears,
  }) async {
    final index = _workers.indexWhere((w) => w.id == workerId);
    if (index != -1) {
      _workers[index] = _workers[index].copyWith(
        trade: trade.trim(),
        primarySkill: primarySkill.trim(),
        skills: [primarySkill.trim()],
        skillLevel: skillLevel?.trim() ?? _workers[index].skillLevel,
        experience: experienceYears != null ? '$experienceYears Years' : _workers[index].experience,
      );
    }
    await MockWorkerRepository().updateWorkerTrade(workerId, trade);
  }

  @override
  Future<List<Map<String, dynamic>>> getAreaChangeTickets({String? federationId}) async {
    final all = MockWorkerRepository.mockAreaTickets;
    if (federationId != null && federationId.isNotEmpty) {
      return all.where((t) => t['federation_id'] == federationId).toList();
    }
    return List<Map<String, dynamic>>.from(all);
  }

  @override
  Future<void> resolveAreaChangeTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required List<String> approvedAreas,
    String? remarks,
  }) async {
    final tickets = MockWorkerRepository.mockAreaTickets;
    final index = tickets.indexWhere((t) => t['id'] == ticketId);
    if (index != -1) {
      tickets[index] = {
        ...tickets[index],
        'status': isApproved ? 'APPROVED' : 'REJECTED',
        'admin_remarks': remarks,
        'resolved_at': DateTime.now().toIso8601String(),
      };
    }
    if (isApproved && approvedAreas.isNotEmpty) {
      await updateWorkerServiceAreas(workerId, approvedAreas);
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getSkillChangeTickets({String? federationId}) async {
    return PersistentTicketStore.getSkillTickets(federationId: federationId);
  }

  @override
  Future<void> resolveSkillChangeTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required String requestedTrade,
    required String requestedSkill,
    String? remarks,
  }) async {
    await PersistentTicketStore.resolveSkillTicket(
      ticketId: ticketId,
      workerId: workerId,
      isApproved: isApproved,
      requestedTrade: requestedTrade,
      requestedSkill: requestedSkill,
      remarks: remarks,
    );

    if (isApproved) {
      await updateWorkerSkills(
        workerId,
        trade: requestedTrade,
        primarySkill: requestedSkill,
      );
      final docs = await getWorkerDocuments(workerId);
      for (final d in docs) {
        if ((d['document_type']?.toString() ?? '').toUpperCase() == 'SKILL_CERTIFICATE') {
          d['status'] = 'APPROVED';
          if (remarks != null && remarks.trim().isNotEmpty) {
            d['admin_remarks'] = remarks.trim();
          }
        }
      }
    } else {
      final docs = await getWorkerDocuments(workerId);
      for (final d in docs) {
        if ((d['document_type']?.toString() ?? '').toUpperCase() == 'SKILL_CERTIFICATE') {
          d['status'] = 'FLAGGED';
          if (remarks != null && remarks.trim().isNotEmpty) {
            d['rejection_reason'] = remarks.trim();
          }
        }
      }
    }

    _recordHistory(
      workerId,
      'PENDING',
      isApproved ? 'SKILL_UPDATED' : 'SKILL_REJECTED',
      isApproved ? 'SKILL_TICKET_APPROVED' : 'SKILL_TICKET_REJECTED',
      remarks ??
          (isApproved
              ? 'Trade skill updated to $requestedTrade after supporting certificate verification.'
              : 'Trade skill change ticket rejected.'),
    );
  }

  @override
  Future<PaymentRecord> releasePaymentPayout({
    required String paymentId,
    required String utrNumber,
    String? transferId,
  }) async {
    final cleanUtr = utrNumber.trim().toUpperCase();
    if (cleanUtr.length < 6) {
      throw Exception('Please enter a valid UTR / transaction reference (at least 6 characters).');
    }

    final idx = _payments.indexWhere((p) => p.id == paymentId);
    if (idx == -1) {
      throw Exception('Payment record not found.');
    }
    final old = _payments[idx];
    if (old.isCashPayment) {
      throw Exception('Cash-on-Service orders are collected directly by the worker — no escrow payout is released.');
    }
    final w = old.workerId != null
        ? _workers.where((worker) => worker.id == old.workerId).firstOrNull
        : null;

    final federationFilter = await _getFederationFilter();
    final targetFedId = old.federationId ?? w?.federationRefId;
    if (federationFilter.isNotEmpty && targetFedId != null && !federationFilter.contains(targetFedId)) {
      throw Exception('Unauthorized: You can only release payouts for workers in your allocated federation.');
    }

    final isBankVerified = w?.bankVerified ?? old.workerBankVerified;
    if (!isBankVerified) {
      throw Exception('Worker bank account & passbook must be verified before releasing payout.');
    }

    final assignedTransferId = (transferId != null && transferId.trim().isNotEmpty)
        ? transferId.trim().toUpperCase()
        : old.allocatedTransferId;

    final updated = PaymentRecord(
      id: old.id,
      bookingId: old.bookingId,
      customerName: old.customerName,
      workerName: old.workerName,
      workerId: old.workerId,
      amount: old.amount,
      status: PaymentStatus.paid,
      escrowStatus: EscrowStatus.released,
      date: old.date,
      method: old.method,
      razorpayOrderId: old.razorpayOrderId,
      razorpayPaymentId: old.razorpayPaymentId,
      transferId: assignedTransferId,
      utrNumber: cleanUtr,
      payoutStatus: 'RELEASED',
      payoutReleasedAt: DateTime.now(),
      federationId: targetFedId,
      federationName: old.federationName ?? w?.guildName,
      workerBankVerified: true,
      workerBankAccountHolder: w?.bankAccountHolder ?? old.workerBankAccountHolder,
      workerBankName: w?.bankName ?? old.workerBankName,
      workerMaskedAccount: w != null && w.hasBankDetails ? w.maskedAccountNumber : old.workerMaskedAccount,
      workerIfscCode: w?.ifscCode ?? old.workerIfscCode,
      workerUpiId: w?.upiId ?? old.workerUpiId,
    );
    _payments[idx] = updated;
    return updated;
  }

  @override
  Future<List<PaymentRecord>> releaseWeeklyEscrowBatch({
    String? federationId,
    String? batchUtrPrefix,
  }) async {
    final all = await getPayments();
    final eligible = all.where((p) {
      if (!p.isReadyForWeeklyEscrowRelease || !p.workerBankVerified) return false;
      if (federationId != null && federationId.isNotEmpty && p.federationId != federationId) {
        return false;
      }
      return true;
    }).toList();

    final released = <PaymentRecord>[];
    final now = DateTime.now();
    for (var i = 0; i < eligible.length; i++) {
      final p = eligible[i];
      final utr = (batchUtrPrefix != null && batchUtrPrefix.trim().length >= 4)
          ? '${batchUtrPrefix.trim().toUpperCase()}${(i + 1).toString().padLeft(3, '0')}'
          : p.generateWeeklyUtr(sequence: i + 1, timestamp: now);
      final updated = await releasePaymentPayout(
        paymentId: p.id,
        utrNumber: utr,
        transferId: p.allocatedTransferId,
      );
      released.add(updated);
    }
    return released;
  }

  @override
  Future<List<Map<String, dynamic>>> getBankChangeRequests({String? federationId}) async {
    final all = await PersistentTicketStore.getBankRequests(federationId: federationId);
    final filter = await _getFederationFilter();
    if (filter.isEmpty) return all;
    return all.where((r) {
      final fId = r['federation_id']?.toString();
      return fId == null || fId.isEmpty || filter.contains(fId);
    }).toList();
  }

  @override
  Future<void> resolveBankChangeRequest({
    required String requestId,
    required String workerId,
    required String status,
    String? remarks,
  }) async {
    await PersistentTicketStore.resolveBankRequest(
      requestId: requestId,
      workerId: workerId,
      status: status,
      remarks: remarks,
    );
    final requests = await PersistentTicketStore.getBankRequests();
    final match = requests.where((r) => r['worker_id'] == workerId).firstOrNull;
    if (match != null) {
      final idx = _workers.indexWhere((w) => w.id == workerId);
      if (idx != -1) {
        _workers[idx] = _workers[idx].copyWith(
          bankAccountHolder: match['bank_account_holder']?.toString(),
          bankAccountNumber: match['bank_account_number']?.toString(),
          ifscCode: match['ifsc_code']?.toString(),
          bankName: match['bank_name']?.toString(),
          branchName: match['branch_name']?.toString(),
          upiId: match['upi_id']?.toString(),
        );
      }
    }
    await updateWorkerBankVerificationStatus(
      workerId,
      status: status,
      remarks: remarks,
    );
  }

  @override
  Future<Map<String, dynamic>?> getWorkerBankDetails(String workerId) async {
    final requests = await PersistentTicketStore.getBankRequests();
    final match = requests.where((r) => r['worker_id'] == workerId).firstOrNull;
    final w = _workers.where((item) => item.id == workerId).firstOrNull;
    if (match != null) {
      final matchStatus = (match['status']?.toString().trim().toUpperCase() ?? 'PENDING');
      final resolvedStatus = matchStatus.isNotEmpty ? matchStatus : (w?.bankVerificationStatus ?? 'PENDING');
      return {
        'bank_account_holder': match['bank_account_holder'] ?? w?.bankAccountHolder,
        'bank_account_number': match['bank_account_number'] ?? w?.bankAccountNumber,
        'ifsc_code': match['ifsc_code'] ?? w?.ifscCode,
        'bank_name': match['bank_name'] ?? w?.bankName,
        'branch_name': match['branch_name'] ?? w?.branchName,
        'upi_id': match['upi_id'] ?? w?.upiId,
        'bank_verified': resolvedStatus == 'APPROVED',
        'bank_verification_status': resolvedStatus,
        'bank_verification_remarks': match['admin_remarks'] ?? w?.bankVerificationRemarks,
      };
    }
    if (w != null && w.hasBankDetails) {
      return {
        'bank_account_holder': w.bankAccountHolder,
        'bank_account_number': w.bankAccountNumber,
        'ifsc_code': w.ifscCode,
        'bank_name': w.bankName,
        'branch_name': w.branchName,
        'upi_id': w.upiId,
        'bank_verified': w.bankVerified,
        'bank_verification_status': w.bankVerificationStatus,
        'bank_verification_remarks': w.bankVerificationRemarks,
      };
    }
    return null;
  }

  @override
  Future<List<FederationModel>> getFederations() async {
    return List<FederationModel>.from(FederationModel.defaultFederations);
  }

  @override
  Stream<void> watchSuperAdminDashboardChanges() {
    return _dashboardChangesController.stream;
  }
}
