import '../../../../core/config/dependency_injection.dart';
import '../../../../core/repositories/i_worker_repository.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/persistent_ticket_store.dart';
import '../../../../core/services/shared_booking_store.dart';
import '../models/worker_models.dart';
import '../../../../core/models/insurance_models.dart';
import '../../../../core/models/federation_models.dart';
import '../../../customer/data/models/customer_models.dart';
import '../../../customer/data/repositories/mock_customer_repository.dart';

class MockWorkerRepository implements IWorkerRepository {
  static final MockWorkerRepository _instance = MockWorkerRepository._internal();
  factory MockWorkerRepository() => _instance;

  MockWorkerRepository._internal() {
    _initDemoData();
  }

  late WorkerProfile currentWorker;

  /// Shared welfare records (e.g. Tool Upgrade Loan applications) visible across Worker & Admin consoles in mock mode.
  static final List<Map<String, dynamic>> sharedWelfareStore = [];

  void _initDemoData() {
    currentWorker = WorkerProfile(
      id: 'w101',
      name: 'Rahul Patil',
      profileImage: '',
      phone: '+91 98765 43210',
      email: 'rahul.patil@shramsetu.in',
      skills: ['Plumbing', 'Pipe Fitting'],
      experience: '5 Years',
      rating: 4.88,
      reviewCount: 42,
      completedJobs: 126,
      earnings: 1850.0,
      isVerified: true,
      verificationStatus: VerificationStatus.approved,
      isAvailable: true,
      serviceLocation: 'Kothrud, Pune',
      serviceAreas: ['Kothrud, Pune', 'Karve Nagar, Pune'],
      guildName: 'Pune District Labour Cooperative Federation',
      federationRefId: '11111111-0000-0000-0000-000000000001',
      guildId: 'SS-IN-PUN-000001',
      membershipId: 'SS-IN-PUN-000001',
      workerSerial: 1,
      workerCode: 'SS-IN-PUN-000001',
      countryCode: 'IN',
      verificationToken: 'SSV-DEMO-PUN-000001',
      trade: 'Plumbing',
      primarySkill: 'Plumbing & Pipe Fitting',
      registeredAt: DateTime(2026, 3, 15),
    );
  }

  @override
  Future<WorkerProfile> getWorkerProfile(String workerId) async {
    if (workerId.startsWith('mock_user_')) {
      final phoneDigits = workerId.replaceFirst('mock_user_', '');
      return WorkerProfile(
        id: workerId,
        name: phoneDigits.isNotEmpty ? 'Artisan ($phoneDigits)' : 'Artisan Partner',
        profileImage: '',
        phone: phoneDigits,
        skills: const [],
        experience: '0 Years',
        rating: 0.0,
        reviewCount: 0,
        completedJobs: 0,
        earnings: 0.0,
        isVerified: false,
        verificationStatus: VerificationStatus.notSubmitted,
        isAvailable: true,
        serviceLocation: '',
        guildName: 'Pune District Labour Cooperative Federation',
        guildId: 'Pending Assignment',
      );
    }
    final locLower = currentWorker.serviceLocation.toLowerCase();
    if ((locLower.contains('nagpur') || locLower.contains('sitabuldi') || locLower.contains('dharampeth') || locLower.contains('sadar')) &&
        (currentWorker.guildName.toLowerCase().contains('pune') || currentWorker.federationRefId == '11111111-0000-0000-0000-000000000001')) {
      final nagpurFed = FederationModel.defaultFederations.firstWhere((f) => f.id == '55555555-0000-0000-0000-000000000005');
      currentWorker = currentWorker.copyWith(
        guildName: nagpurFed.name,
        federationRefId: nagpurFed.id,
        district: nagpurFed.district,
        city: nagpurFed.city,
      );
    }
    return currentWorker;
  }

  @override
  Future<void> updateWorkerAvailability(String workerId, bool isAvailable) async {
    currentWorker = currentWorker.copyWith(isAvailable: isAvailable);
  }

  @override
  Future<void> updateWorkerLocation(
    String workerId, {
    required double latitude,
    required double longitude,
    String? locationTag,
  }) async {
    currentWorker = currentWorker.copyWith(
      latitude: latitude,
      longitude: longitude,
      locationUpdatedAt: DateTime.now(),
      serviceLocation: locationTag ?? currentWorker.serviceLocation,
    );
  }

  @override
  Future<void> updateProfileImage(String workerId, String imageUrl) async {
    currentWorker = currentWorker.copyWith(profileImage: imageUrl);
  }

  @override
  Future<List<JobRequest>> getWorkerBookings() async {
    return SharedBookingStore.instance.getWorkerBookings();
  }

  @override
  Stream<List<JobRequest>> watchWorkerBookings() {
    return SharedBookingStore.instance.watchWorkerBookings();
  }

  @override
  Future<List<JobRequest>> getJobRequests(String workerId) async {
    return SharedBookingStore.instance.getWorkerBookings(workerId: workerId);
  }

  @override
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus) async {
    await LiveLocationTrackingService.instance.publishBookingStatus(
      bookingId: bookingId,
      status: newStatus,
      workerId: currentWorker.id,
    );
    await SharedBookingStore.instance.updateBookingStatus(bookingId, newStatus);
  }

  @override
  Future<bool> verifyCompletionOtp(String bookingId, String enteredOtp) async {
    final cleanEntered = enteredOtp.replaceAll(RegExp(r'\D'), '');
    if (cleanEntered.length != 4) return false;
    final storedOtp = SharedBookingStore.instance.getBookingById(bookingId)?['otp']?.toString().trim() ?? '';
    final expected = storedOtp.length == 4 ? storedOtp : '8492';
    return cleanEntered == expected;
  }

  final List<Map<String, dynamic>> _mockDocuments = [];

  @override
  Future<List<Map<String, dynamic>>> getVerificationDocuments(String workerId) async {
    return _mockDocuments.where((d) => d['worker_id'] == workerId).toList();
  }

  @override
  Future<void> submitVerificationDocument(
    String workerId,
    String documentType,
    String storagePath,
    String fileName,
    String mimeType,
    int fileSize,
  ) async {
    _mockDocuments.removeWhere((d) => d['worker_id'] == workerId && d['document_type'] == documentType);
    _mockDocuments.add({
      'id': 'doc_${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'document_type': documentType,
      'storage_path': storagePath,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_size': fileSize,
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  final List<WorkerVerificationHistoryItem> _mockHistory = [];

  @override
  Future<List<WorkerVerificationHistoryItem>> getVerificationHistory(String workerId) async {
    return _mockHistory.where((h) => h.workerId == workerId).toList();
  }

  void addHistoryItem(WorkerVerificationHistoryItem item) {
    _mockHistory.insert(0, item);
  }

  @override
  Future<void> submitForVerification(String workerId) async {
    currentWorker = currentWorker.copyWith(
      verificationStatus: VerificationStatus.pending,
      isVerified: false,
    );
    addHistoryItem(WorkerVerificationHistoryItem(
      id: 'h_${DateTime.now().millisecondsSinceEpoch}',
      workerId: workerId,
      previousStatus: 'NOT_SUBMITTED',
      newStatus: 'PENDING',
      action: 'SUBMIT_REGISTRATION',
      remarks: 'Worker submitted registration for verification',
      createdAt: DateTime.now(),
    ));
  }

  @override
  Future<void> resubmitForVerification(String workerId) async {
    final prev = currentWorker.verificationStatus.label;
    currentWorker = currentWorker.copyWith(
      verificationStatus: VerificationStatus.underReview,
      isVerified: false,
    );
    addHistoryItem(WorkerVerificationHistoryItem(
      id: 'h_${DateTime.now().millisecondsSinceEpoch}',
      workerId: workerId,
      previousStatus: prev,
      newStatus: 'UNDER_REVIEW',
      action: 'RESUBMIT',
      remarks: 'Worker corrected and resubmitted required information',
      createdAt: DateTime.now(),
    ));
  }

  @override
  Future<void> registerWorker({
    required String workerId,
    required String fullName,
    required String phone,
    String? email,
    required String skill,
    required int experienceYears,
    required String serviceLocation,
    List<String>? serviceAreas,
    String? dob,
    String? gender,
    String? address,
    String? city,
    String? district,
    String? pinCode,
    String? trade,
    String? skillLevel,
    String? federationName,
    String? federationId,
    String? membershipId,
    String? bio,
    bool declarationAccepted = true,
    String? bankAccountHolder,
    String? bankAccountNumber,
    String? ifscCode,
    String? bankName,
    String? branchName,
    String? upiId,
  }) async {
    final resolvedFed = FederationModel.resolveFederation(
      federationId: federationId,
      federationName: federationName,
      district: district,
      city: city,
      location: serviceLocation,
      address: address,
    );
    String effFedId = resolvedFed.id;
    String effFedName = resolvedFed.name;

    currentWorker = currentWorker.copyWith(
      id: workerId,
      name: fullName,
      phone: phone,
      email: email,
      skills: [skill],
      experience: '$experienceYears Years',
      serviceLocation: serviceLocation,
      serviceAreas: serviceAreas ?? [serviceLocation],
      dob: dob,
      gender: gender,
      address: address,
      city: city,
      district: district ?? 'Pune',
      pinCode: pinCode,
      trade: trade ?? skill,
      primarySkill: skill,
      skillLevel: skillLevel ?? 'Intermediate',
      guildName: effFedName,
      federationRefId: effFedId,
      membershipId: membershipId,
      bio: bio,
      declarationAccepted: declarationAccepted,
      rating: 0.0,
      reviewCount: 0,
      completedJobs: 0,
      earnings: 0.0,
      isVerified: false,
      verificationStatus: VerificationStatus.pending,
      isAvailable: false,
      bankAccountHolder: bankAccountHolder?.trim(),
      bankAccountNumber: bankAccountNumber?.replaceAll(RegExp(r'\s+'), ''),
      ifscCode: ifscCode?.trim().toUpperCase(),
      bankName: bankName?.trim(),
      branchName: branchName?.trim(),
      upiId: upiId?.trim(),
      bankVerified: false,
      bankVerificationStatus: 'PENDING',
    );

    final String catId;
    final lowerSkill = skill.toLowerCase();
    final lowerTrade = (trade ?? '').toLowerCase();
    if (lowerSkill.contains('elect') || lowerTrade.contains('elect')) {
      catId = 'c1';
    } else if (lowerSkill.contains('plumb') || lowerTrade.contains('plumb')) {
      catId = 'c2';
    } else if (lowerSkill.contains('carpent') || lowerTrade.contains('carpent')) {
      catId = 'c3';
    } else if (lowerSkill.contains('clean') || lowerTrade.contains('clean')) {
      catId = 'c4';
    } else if (lowerSkill.contains('paint') || lowerTrade.contains('paint')) {
      catId = 'c5';
    } else if (lowerSkill.contains('appliance') || lowerTrade.contains('appliance')) {
      catId = 'c6';
    } else if (lowerSkill.contains('garden') || lowerTrade.contains('yard')) {
      catId = 'c7';
    } else {
      catId = 'c2';
    }

    final newWorker = Worker(
      id: workerId,
      name: fullName,
      categoryId: catId,
      rate: 349,
      rating: 0.0,
      reviewCount: 0,
      jobsCompleted: 0,
      distanceKm: 1.5,
      experience: '$experienceYears yrs exp',
      availability: 'Available Today',
      specializations: [skill, trade ?? skill, 'Union Certified'],
      locationTag: serviceLocation.contains('Pune') ? serviceLocation : '$serviceLocation, Pune',
      imageUrl: '',
      customTag: 'Union Certified Artisan',
      bio: bio ?? 'Certified $skill artisan serving $serviceLocation with $experienceYears years of experience.',
      federationId: effFedId,
      insuranceAmount: 'Up to ₹1,50,000',
      languages: ['मराठी', 'हिंदी', 'English'],
      serviceAreas: [serviceLocation.replaceAll(', Pune', '').trim(), 'Pune', 'All Areas'],
      isUnionGold: true,
      isCoopMaster: true,
      workerCode: (membershipId?.trim().startsWith('SS-') == true) ? membershipId!.trim() : null,
      federationRefId: effFedId,
      federationName: effFedName,
    );

    MockCustomerRepository.registerOrUpdateWorker(newWorker);

    try {
      await LifecycleNotificationService.instance.notifyWorkerRegistrationSubmitted(
        workerId: workerId,
        workerName: fullName,
        trade: trade ?? skill,
        federationName: effFedName,
        email: email,
        phone: phone,
      );
    } catch (_) {}
  }

  static final WorkerInsuranceModel _samplePolicy = WorkerInsuranceModel(
    workerId: 'test-worker-01',
    policyNumber: 'POL-${DateTime.now().year}-0001-8941',
    coverageAmount: 500000.0,
    status: InsuranceStatus.active,
    verificationStatus: InsuranceVerificationStatus.verified,
    requestSerial: 1,
    policySeries: WorkerInsuranceModel.currentSeriesPrefix(),
  );

  static final Map<String, WorkerInsuranceModel> sharedInsuranceStore = {
    'test-worker-01': _samplePolicy,
  };
  static int nextInsuranceSerial = 2;

  static int allocateNextInsuranceSerial() => nextInsuranceSerial++;

  static void resetInsuranceStoreForTesting() {
    sharedInsuranceStore
      ..clear()
      ..['test-worker-01'] = _samplePolicy;
    nextInsuranceSerial = 2;
  }

  @override
  Future<WorkerInsuranceModel?> getWorkerInsurance(String workerId) async {
    return sharedInsuranceStore[workerId];
  }

  @override
  Future<WorkerInsuranceModel> applyForInsurance(String workerId, {String? coverageType, double? coverageAmount}) async {
    final existing = sharedInsuranceStore[workerId];
    if (existing != null && existing.isApproved) {
      return existing;
    }
    final serial = existing?.requestSerial ?? allocateNextInsuranceSerial();
    final pending = WorkerInsuranceModel(
      workerId: workerId,
      policyNumber: 'PENDING_APPROVAL',
      providerName: 'Maharashtra State Cooperative Labour Federation Welfare Pool',
      coverageType: coverageType ?? existing?.coverageType ?? 'Accidental & Medical Health Cover',
      coverageAmount: coverageAmount ?? existing?.coverageAmount ?? 500000.0,
      startDate: DateTime.now(),
      expiryDate: DateTime.now().add(const Duration(days: 365)),
      status: InsuranceStatus.pending,
      verificationStatus: InsuranceVerificationStatus.pending,
      requestSerial: serial,
      policySeries: WorkerInsuranceModel.currentSeriesPrefix(),
    );
    sharedInsuranceStore[workerId] = pending;
    return pending;
  }

  @override
  Future<void> updateWorkerCredentials(
    String workerId, {
    required String phone,
    required String email,
  }) async {
    currentWorker = currentWorker.copyWith(
      phone: phone.trim(),
      email: email.trim(),
    );
  }

  @override
  Future<void> updateWorkerBankDetails(
    String workerId, {
    required String accountHolderName,
    required String accountNumber,
    required String ifscCode,
    required String bankName,
    String? branchName,
    String? upiId,
  }) async {
    currentWorker = currentWorker.copyWith(
      bankAccountHolder: accountHolderName.trim(),
      bankAccountNumber: accountNumber.replaceAll(RegExp(r'\s+'), ''),
      ifscCode: ifscCode.trim().toUpperCase(),
      bankName: bankName.trim(),
      branchName: branchName?.trim(),
      upiId: upiId?.trim(),
      bankVerified: false,
      bankVerificationStatus: 'PENDING',
      bankVerificationRemarks: null,
    );
    await PersistentTicketStore.upsertBankRequest({
      'id': 'REQ-BANK-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'worker_name': currentWorker.name,
      'worker_phone': currentWorker.phone,
      'federation_id': currentWorker.federationRefId,
      'bank_account_holder': currentWorker.bankAccountHolder,
      'bank_account_number': currentWorker.bankAccountNumber,
      'ifsc_code': currentWorker.ifscCode,
      'bank_name': currentWorker.bankName,
      'branch_name': currentWorker.branchName,
      'upi_id': currentWorker.upiId,
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> updateWorkerTrade(String workerId, String trade) async {
    currentWorker = currentWorker.copyWith(
      trade: trade.trim(),
      primarySkill: trade.trim(),
      skills: [trade.trim()],
    );
  }

  @override
  Future<void> raiseSkillChangeTicket({
    required String workerId,
    required String requestedTrade,
    required String requestedSkill,
    required String supportingDocPath,
    required String supportingDocName,
    String? supportingDocMime,
    int? supportingDocSize,
    required String reason,
  }) async {
    await submitVerificationDocument(
      workerId,
      'SKILL_CERTIFICATE',
      supportingDocPath,
      supportingDocName,
      supportingDocMime ?? 'application/pdf',
      supportingDocSize ?? 0,
    );
    await PersistentTicketStore.addSkillTicket({
      'id': 'TKT-SKILL-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'worker_name': currentWorker.name,
      'federation_id': currentWorker.federationRefId,
      'federation_name': currentWorker.guildName,
      'current_trade': currentWorker.trade ?? currentWorker.primarySkill ?? 'Unassigned',
      'requested_trade': requestedTrade.trim(),
      'requested_skill': requestedSkill.trim(),
      'supporting_doc_path': supportingDocPath,
      'supporting_doc_name': supportingDocName,
      'supporting_doc_mime': supportingDocMime ?? 'application/pdf',
      'supporting_doc_size': supportingDocSize ?? 0,
      'reason': reason.trim(),
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<List<Map<String, dynamic>>> getSkillChangeTickets(String workerId) async {
    final all = await PersistentTicketStore.getSkillTickets();
    return all.where((t) => t['worker_id'] == workerId).toList();
  }

  static final List<Map<String, dynamic>> mockAreaTickets = [
    {
      'id': 'TKT-AREA-101',
      'worker_id': '19b8e615-d600-4945-8ecf-173a6e6d079e', // Real Devesh UUID in Supabase
      'worker_name': 'Devesh',
      'worker_trade': 'Plumbing & Pipe Fitting',
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
      'current_areas': ['Katraj & Dhankawadi, Pune'],
      'requested_areas': ['Katraj & Dhankawadi, Pune', 'Sinhagad Road', 'Kothrud, Pune'],
      'reason': 'Customer volume surging in Sinhagad Road and Kothrud sectors. Requesting territory expansion.',
      'status': 'PENDING',
      'created_at': DateTime.now().subtract(const Duration(hours: 3)).toIso8601String(),
    },
    {
      'id': 'TKT-AREA-102',
      'worker_id': 'f3af7b05-79f8-43e7-a0ea-7bde1c218b72', // Real Dev UUID in Supabase
      'worker_name': 'Dev',
      'worker_trade': 'Electrician',
      'federation_id': '55555555-0000-0000-0000-000000000005',
      'federation_name': 'Nagpur District Shramik Cooperative Union',
      'current_areas': ['Sadar & Civil Lines, Nagpur'],
      'requested_areas': ['Sadar & Civil Lines, Nagpur', 'Dharampeth, Nagpur', 'Sitabuldi, Nagpur'],
      'reason': 'Customer volume high near industrial hub, requesting additional operating localities.',
      'status': 'PENDING',
      'created_at': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
    },
  ];

  @override
  Future<void> updateWorkerServiceAreas(String workerId, List<String> serviceAreas) async {
    final firstLoc = serviceAreas.isNotEmpty ? serviceAreas.first : currentWorker.serviceLocation;
    currentWorker = currentWorker.copyWith(
      serviceAreas: serviceAreas,
      serviceLocation: firstLoc,
    );
  }

  @override
  Future<void> raiseAreaChangeTicket({
    required String workerId,
    required List<String> requestedAreas,
    required String reason,
  }) async {
    final ticket = <String, dynamic>{
      'id': 'ticket-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'worker_name': currentWorker.name,
      'federation_id': currentWorker.federationRefId ?? 'fed-1',
      'current_areas': List<String>.from(currentWorker.serviceAreas),
      'requested_areas': List<String>.from(requestedAreas),
      'reason': reason.trim(),
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    };
    mockAreaTickets.insert(0, ticket);
  }

  @override
  Future<List<Map<String, dynamic>>> getAreaChangeTickets(String workerId) async {
    return mockAreaTickets.where((t) => t['worker_id'] == workerId).toList();
  }

  @override
  Future<Map<String, dynamic>?> verifyWorkerByToken(String tokenOrCode) async {
    final clean = tokenOrCode.trim();
    if (clean.isEmpty) return null;
    final w = currentWorker;
    final matchesCurrent = clean == w.effectiveVerificationToken ||
        clean.toUpperCase() == w.formattedWorkerId.toUpperCase() ||
        clean == w.id;
    if (!matchesCurrent) return null;
    return {
      'found': true,
      'worker_id': w.id,
      'worker_code': w.formattedWorkerId,
      'worker_serial': w.workerSerial ?? 1,
      'country_code': w.countryCode,
      'verification_token': w.effectiveVerificationToken,
      'full_name': w.name,
      'avatar_url': w.profileImage,
      'trade': w.trade ?? (w.skills.isNotEmpty ? w.skills.first : 'Skilled Service'),
      'primary_skill': w.primarySkill ?? (w.skills.isNotEmpty ? w.skills.join(', ') : 'Skilled Service'),
      'experience_years': int.tryParse(RegExp(r'\d+').firstMatch(w.experience)?.group(0) ?? '') ?? 3,
      'federation_name': w.guildName,
      'service_area': w.serviceAreas.isNotEmpty ? w.serviceAreas.join(', ') : w.serviceLocation,
      'worker_status': w.verificationStatus.toDb(),
      'is_verified': w.isVerified,
      'is_available': w.isAvailable,
      'issued_at': (w.registeredAt ?? DateTime.now()).toIso8601String(),
    };
  }

  @override
  Future<List<Map<String, dynamic>>> getWelfareBenefits(String workerId) async {
    return sharedWelfareStore
        .where((r) => r['worker_id'] == workerId)
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> applyForToolLoan({
    required String workerId,
    required double amount,
    required String purpose,
    String? toolCategory,
  }) async {
    final cleanPurpose = purpose.trim();
    if (amount < 1000 || amount > 20000) {
      throw Exception('Loan amount must be between ₹1,000 and ₹20,000.');
    }
    if (cleanPurpose.isEmpty) {
      throw Exception('Please enter the tools or equipment you intend to purchase.');
    }

    final existingActive = sharedWelfareStore.where((r) {
      final st = (r['status']?.toString().toUpperCase() ?? '');
      return r['worker_id'] == workerId &&
          (r['type']?.toString() ?? '').toLowerCase().contains('tool') &&
          (st == 'PENDING' || st == 'APPROVED' || st == 'DISBURSED' || st == 'ACTIVE');
    }).firstOrNull;
    if (existingActive != null) {
      return Map<String, dynamic>.from(existingActive);
    }

    final cat = (toolCategory?.trim().isNotEmpty ?? false) ? toolCategory!.trim() : 'Approved Trade Tools';
    final record = <String, dynamic>{
      'id': 'WLF-LOAN-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'worker_name': currentWorker.name,
      'federation_id': currentWorker.federationRefId ?? '11111111-0000-0000-0000-000000000001',
      'federation_name': currentWorker.guildName,
      'type': 'Tool Upgrade Loan',
      'amount': amount,
      'status': 'PENDING',
      'description': 'Tool Upgrade Loan (0% Cooperative Interest) • $cat — $cleanPurpose',
      'admin_remarks': null,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
    sharedWelfareStore.insert(0, record);
    return Map<String, dynamic>.from(record);
  }

  @override
  Future<String?> getAssignedFederationAdminPhone(String workerId) async {
    final profile = await getWorkerProfile(workerId);
    final resolvedFed = FederationModel.resolveFederation(
      federationId: profile.federationRefId,
      federationName: profile.guildName,
      city: profile.city,
      district: profile.district,
    );
    try {
      final admins = await DI.adminRepo.getFederationAdmins(federationId: resolvedFed.id);
      for (final admin in admins) {
        final phone = (admin['phone']?.toString() ?? '').trim();
        if (phone.isNotEmpty) {
          return phone;
        }
      }
    } catch (_) {}
    final fedPhone = resolvedFed.contactPhone?.trim();
    return (fedPhone != null && fedPhone.isNotEmpty) ? fedPhone : null;
  }
}
