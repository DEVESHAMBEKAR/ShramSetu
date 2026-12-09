export '../../../../core/models/booking_status.dart';
import '../../../../core/models/booking_status.dart';

enum VerificationStatus {
  notSubmitted,
  pending,
  underReview,
  changesRequired,
  approved,
  rejected,
  suspended;

  String get label {
    switch (this) {
      case VerificationStatus.notSubmitted:
        return 'Not Submitted';
      case VerificationStatus.pending:
        return 'Pending Verification';
      case VerificationStatus.underReview:
        return 'Under Review';
      case VerificationStatus.changesRequired:
        return 'Changes Required';
      case VerificationStatus.approved:
        return 'Approved';
      case VerificationStatus.rejected:
        return 'Rejected';
      case VerificationStatus.suspended:
        return 'Suspended';
    }
  }

  static VerificationStatus fromDb(String? status) {
    if (status == null) return VerificationStatus.pending;
    final clean = status.trim().toUpperCase();
    switch (clean) {
      case 'ACTIVE':
      case 'APPROVED':
        return VerificationStatus.approved;
      case 'UNDER_REVIEW':
        return VerificationStatus.underReview;
      case 'CHANGES_REQUIRED':
        return VerificationStatus.changesRequired;
      case 'REJECTED':
      case 'INACTIVE': // fallback written when DB check constraint blocks 'REJECTED'
        return VerificationStatus.rejected;
      case 'SUSPENDED':
        return VerificationStatus.suspended;
      case 'NOT_SUBMITTED':
        return VerificationStatus.notSubmitted;
      case 'PENDING_VERIFICATION':
      case 'PENDING':
      default:
        return VerificationStatus.pending;
    }
  }

  String toDb() {
    switch (this) {
      case VerificationStatus.approved:
        return 'ACTIVE';
      case VerificationStatus.underReview:
        return 'UNDER_REVIEW';
      case VerificationStatus.changesRequired:
        return 'CHANGES_REQUIRED';
      case VerificationStatus.rejected:
        return 'REJECTED';
      case VerificationStatus.suspended:
        return 'SUSPENDED';
      case VerificationStatus.notSubmitted:
        return 'NOT_SUBMITTED';
      case VerificationStatus.pending:
        return 'PENDING_VERIFICATION';
    }
  }
}

class WorkerVerificationHistoryItem {
  final String id;
  final String workerId;
  final String? adminId;
  final String? adminName;
  final String? previousStatus;
  final String newStatus;
  final String action;
  final String? remarks;
  final DateTime createdAt;

  WorkerVerificationHistoryItem({
    required this.id,
    required this.workerId,
    this.adminId,
    this.adminName,
    this.previousStatus,
    required this.newStatus,
    required this.action,
    this.remarks,
    required this.createdAt,
  });

  factory WorkerVerificationHistoryItem.fromJson(Map<String, dynamic> json) {
    return WorkerVerificationHistoryItem(
      id: json['id'] as String? ?? '',
      workerId: json['worker_id'] as String? ?? '',
      adminId: json['admin_id'] as String?,
      adminName: json['admin_name'] as String?,
      previousStatus: json['previous_status'] as String?,
      newStatus: json['new_status'] as String? ?? 'PENDING',
      action: json['action'] as String? ?? 'REVIEW',
      remarks: json['remarks'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'worker_id': workerId,
    'admin_id': adminId,
    'admin_name': adminName,
    'previous_status': previousStatus,
    'new_status': newStatus,
    'action': action,
    'remarks': remarks,
    'created_at': createdAt.toIso8601String(),
  };

  String? get reviewedBy => adminName;
}

class WorkerProfile {
  final String id;
  final String name;
  final String profileImage;
  final String phone;
  final String? email;
  final List<String> skills;
  final String experience;
  final double rating;
  final int reviewCount;
  final int completedJobs;
  final double earnings;
  final bool isVerified;
  final VerificationStatus verificationStatus;
  final bool isAvailable;
  final String serviceLocation;
  final List<String> serviceAreas;
  final String guildName;
  final String guildId;
  final double? latitude;
  final double? longitude;
  final DateTime? locationUpdatedAt;
  
  // 20-field registration extensions
  final String? dob;
  final String? gender;
  final String? address;
  final String? city;
  final String? district;
  final String? state;
  final String? pinCode;
  final String? trade;
  final String? primarySkill;
  final String? skillLevel;
  final String? membershipId;
  final String? verificationRemarks;
  final String? bio;
  final bool declarationAccepted;
  final DateTime? registeredAt;
  final String? federationRefId;

  // Bank Account & Payout Verification Details
  final String? bankAccountHolder;
  final String? bankAccountNumber;
  final String? ifscCode;
  final String? bankName;
  final String? branchName;
  final String? upiId;
  final bool bankVerified;
  final String bankVerificationStatus;
  final String? bankVerificationRemarks;

  // Formal ShramSetu ID Card & Verification Identifiers
  final int? workerSerial;
  final String? workerCode;
  final String countryCode;
  final String? verificationToken;

  String get federationName => guildName;
  String? get pincode => pinCode;
  String? get rejectionReason => verificationRemarks;

  static String federationShortCode({
    String? federationRefId,
    String? guildName,
    String? district,
    String? city,
  }) {
    final combined = '${federationRefId ?? ''} ${guildName ?? ''} ${district ?? ''} ${city ?? ''}'.toUpperCase();
    if (combined.contains('11111111-0000-0000-0000-000000000001') || combined.contains('PUNE')) return 'PUN';
    if (combined.contains('22222222-0000-0000-0000-000000000002') || combined.contains('NASHIK') || combined.contains('NSK')) return 'NSK';
    if (combined.contains('33333333-0000-0000-0000-000000000003') || combined.contains('MUMBAI') || combined.contains('THANE')) return 'MUM';
    if (combined.contains('44444444-0000-0000-0000-000000000004') || combined.contains('SAMBHAJINAGAR') || combined.contains('AURANGABAD') || combined.contains('CSN')) return 'CSN';
    if (combined.contains('55555555-0000-0000-0000-000000000005') || combined.contains('NAGPUR') || combined.contains('NGP')) return 'NGP';
    if (combined.contains('66666666-0000-0000-0000-000000000006') || combined.contains('HYDERABAD') || combined.contains('HYD')) return 'HYD';

    final cleaned = (district?.isNotEmpty == true ? district! : (city?.isNotEmpty == true ? city! : guildName ?? 'IND'))
        .replaceAll(RegExp(r'[^A-Za-z]'), '')
        .toUpperCase();
    if (cleaned.length >= 3) return cleaned.substring(0, 3);
    return 'IND';
  }

  static String formatStructuredWorkerCode({
    String countryCode = 'IN',
    String? federationRefId,
    String? guildName,
    String? district,
    String? city,
    int serial = 1,
  }) {
    final cleanCountry = countryCode.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
    final effectiveCountry = cleanCountry.isEmpty ? 'IN' : cleanCountry;
    final fedShort = federationShortCode(
      federationRefId: federationRefId,
      guildName: guildName,
      district: district,
      city: city,
    );
    final serialPad = (serial < 1 ? 1 : serial).toString().padLeft(6, '0');
    return 'SS-$effectiveCountry-$fedShort-$serialPad';
  }

  String get formattedWorkerId {
    final wc = workerCode?.trim();
    if (wc != null && wc.startsWith('SS-')) return wc;
    final mem = membershipId?.trim();
    if (mem != null && mem.startsWith('SS-')) return mem;
    final gid = guildId.trim();
    if (gid.startsWith('SS-')) return gid;

    final parsedDigits = int.tryParse(RegExp(r'\d+').firstMatch(gid)?.group(0) ?? '');
    final effectiveSerial = (workerSerial != null && workerSerial! > 0)
        ? workerSerial!
        : parsedDigits;
    if (effectiveSerial == null || effectiveSerial <= 0) {
      return 'Pending Assignment';
    }
    return formatStructuredWorkerCode(
      countryCode: countryCode,
      federationRefId: federationRefId,
      guildName: guildName,
      district: district,
      city: city,
      serial: effectiveSerial,
    );
  }

  String get effectiveVerificationToken {
    final t = verificationToken?.trim();
    if (t != null && t.isNotEmpty) return t;
    return 'SSV-${formattedWorkerId.replaceAll('-', '')}';
  }

  String get publicVerificationUrl =>
      'https://deveshambekar.github.io/ShramSetu/#/verify/worker/${Uri.encodeComponent(effectiveVerificationToken)}';

  bool get hasBankDetails =>
      (bankAccountNumber?.trim().isNotEmpty ?? false) &&
      (ifscCode?.trim().isNotEmpty ?? false) &&
      (bankName?.trim().isNotEmpty ?? false);

  String get maskedAccountNumber {
    final clean = (bankAccountNumber ?? '').replaceAll(RegExp(r'\s+'), '');
    if (clean.isEmpty) return 'Not Added';
    if (clean.length <= 4) return clean;
    return '•••• ${clean.substring(clean.length - 4)}';
  }

  WorkerProfile({
    required this.id,
    required this.name,
    required this.profileImage,
    required this.phone,
    this.email,
    required this.skills,
    required this.experience,
    required this.rating,
    this.reviewCount = 0,
    required this.completedJobs,
    required this.earnings,
    required this.isVerified,
    required this.verificationStatus,
    required this.isAvailable,
    required this.serviceLocation,
    this.serviceAreas = const [],
    required this.guildName,
    required this.guildId,
    this.latitude,
    this.longitude,
    this.locationUpdatedAt,
    this.dob,
    this.gender,
    this.address,
    this.city,
    this.district,
    this.state,
    this.pinCode,
    this.trade,
    this.primarySkill,
    this.skillLevel,
    this.membershipId,
    this.verificationRemarks,
    this.bio,
    this.declarationAccepted = true,
    this.registeredAt,
    this.federationRefId,
    this.bankAccountHolder,
    this.bankAccountNumber,
    this.ifscCode,
    this.bankName,
    this.branchName,
    this.upiId,
    this.bankVerified = false,
    this.bankVerificationStatus = 'PENDING',
    this.bankVerificationRemarks,
    this.workerSerial,
    this.workerCode,
    this.countryCode = 'IN',
    this.verificationToken,
  });

  bool get hasLocation => latitude != null && longitude != null;

  WorkerProfile copyWith({
    String? id,
    String? name,
    String? profileImage,
    String? phone,
    String? email,
    List<String>? skills,
    String? experience,
    double? rating,
    int? reviewCount,
    int? completedJobs,
    double? earnings,
    bool? isVerified,
    VerificationStatus? verificationStatus,
    bool? isAvailable,
    String? serviceLocation,
    List<String>? serviceAreas,
    String? guildName,
    String? guildId,
    double? latitude,
    double? longitude,
    DateTime? locationUpdatedAt,
    String? dob,
    String? gender,
    String? address,
    String? city,
    String? district,
    String? state,
    String? pinCode,
    String? trade,
    String? primarySkill,
    String? skillLevel,
    String? membershipId,
    String? verificationRemarks,
    String? bio,
    bool? declarationAccepted,
    DateTime? registeredAt,
    String? federationRefId,
    String? bankAccountHolder,
    String? bankAccountNumber,
    String? ifscCode,
    String? bankName,
    String? branchName,
    String? upiId,
    bool? bankVerified,
    String? bankVerificationStatus,
    String? bankVerificationRemarks,
    int? workerSerial,
    String? workerCode,
    String? countryCode,
    String? verificationToken,
  }) {
    return WorkerProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      profileImage: profileImage ?? this.profileImage,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      skills: skills ?? this.skills,
      experience: experience ?? this.experience,
      rating: rating ?? this.rating,
      reviewCount: reviewCount ?? this.reviewCount,
      completedJobs: completedJobs ?? this.completedJobs,
      earnings: earnings ?? this.earnings,
      isVerified: isVerified ?? this.isVerified,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      isAvailable: isAvailable ?? this.isAvailable,
      serviceLocation: serviceLocation ?? this.serviceLocation,
      serviceAreas: serviceAreas ?? this.serviceAreas,
      guildName: guildName ?? this.guildName,
      guildId: guildId ?? this.guildId,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      locationUpdatedAt: locationUpdatedAt ?? this.locationUpdatedAt,
      dob: dob ?? this.dob,
      gender: gender ?? this.gender,
      address: address ?? this.address,
      city: city ?? this.city,
      district: district ?? this.district,
      state: state ?? this.state,
      pinCode: pinCode ?? this.pinCode,
      trade: trade ?? this.trade,
      primarySkill: primarySkill ?? this.primarySkill,
      skillLevel: skillLevel ?? this.skillLevel,
      membershipId: membershipId ?? this.membershipId,
      verificationRemarks: verificationRemarks ?? this.verificationRemarks,
      bio: bio ?? this.bio,
      declarationAccepted: declarationAccepted ?? this.declarationAccepted,
      registeredAt: registeredAt ?? this.registeredAt,
      federationRefId: federationRefId ?? this.federationRefId,
      bankAccountHolder: bankAccountHolder ?? this.bankAccountHolder,
      bankAccountNumber: bankAccountNumber ?? this.bankAccountNumber,
      ifscCode: ifscCode ?? this.ifscCode,
      bankName: bankName ?? this.bankName,
      branchName: branchName ?? this.branchName,
      upiId: upiId ?? this.upiId,
      bankVerified: bankVerified ?? this.bankVerified,
      bankVerificationStatus: bankVerificationStatus ?? this.bankVerificationStatus,
      bankVerificationRemarks: bankVerificationRemarks ?? this.bankVerificationRemarks,
      workerSerial: workerSerial ?? this.workerSerial,
      workerCode: workerCode ?? this.workerCode,
      countryCode: countryCode ?? this.countryCode,
      verificationToken: verificationToken ?? this.verificationToken,
    );
  }

  /// True when a currently verified/registered worker is missing payout bank details
  /// or still awaiting Federation Admin bank & passbook verification before working.
  bool get requiresBankVerificationForWork => isVerified && (!hasBankDetails || !bankVerified);
}

class JobRequest {
  final String id;
  final String customerId;
  final String customerName;
  final String customerLocation;
  final String customerPhone;
  final String serviceName;
  final String date;
  final String time;
  final double baseAmount;
  final double laborAllowance;
  final BookingStatus status;
  final String? distanceKm;
  final String createdAt;

  final String? workerId;
  final String? workerName;
  final String? workerPhone;
  final String? workerLocationTag;
  final double? workerLat;
  final double? workerLng;
  final double? customerLat;
  final double? customerLng;
  final String? federationRefId;
  final String? federationName;
  final String paymentMethod;
  final String? otp;

  double get totalAmount => baseAmount + laborAllowance;
  bool get isCash => paymentMethod.toUpperCase() == 'CASH';

  JobRequest({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.customerLocation,
    required this.customerPhone,
    required this.serviceName,
    required this.date,
    required this.time,
    required this.baseAmount,
    required this.laborAllowance,
    required this.status,
    this.distanceKm,
    required this.createdAt,
    this.workerId,
    this.workerName,
    this.workerPhone,
    this.workerLocationTag,
    this.workerLat,
    this.workerLng,
    this.customerLat,
    this.customerLng,
    this.federationRefId,
    this.federationName,
    this.paymentMethod = 'RAZORPAY',
    this.otp,
  });

  JobRequest copyWith({
    String? id,
    String? customerId,
    String? customerName,
    String? customerLocation,
    String? customerPhone,
    String? serviceName,
    String? date,
    String? time,
    double? baseAmount,
    double? laborAllowance,
    BookingStatus? status,
    String? distanceKm,
    String? createdAt,
    String? workerId,
    String? workerName,
    String? workerPhone,
    String? workerLocationTag,
    double? workerLat,
    double? workerLng,
    double? customerLat,
    double? customerLng,
    String? federationRefId,
    String? federationName,
    String? paymentMethod,
    String? otp,
  }) {
    return JobRequest(
      id: id ?? this.id,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerLocation: customerLocation ?? this.customerLocation,
      customerPhone: customerPhone ?? this.customerPhone,
      serviceName: serviceName ?? this.serviceName,
      date: date ?? this.date,
      time: time ?? this.time,
      baseAmount: baseAmount ?? this.baseAmount,
      laborAllowance: laborAllowance ?? this.laborAllowance,
      status: status ?? this.status,
      distanceKm: distanceKm ?? this.distanceKm,
      createdAt: createdAt ?? this.createdAt,
      workerId: workerId ?? this.workerId,
      workerName: workerName ?? this.workerName,
      workerPhone: workerPhone ?? this.workerPhone,
      workerLocationTag: workerLocationTag ?? this.workerLocationTag,
      workerLat: workerLat ?? this.workerLat,
      workerLng: workerLng ?? this.workerLng,
      customerLat: customerLat ?? this.customerLat,
      customerLng: customerLng ?? this.customerLng,
      federationRefId: federationRefId ?? this.federationRefId,
      federationName: federationName ?? this.federationName,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      otp: otp ?? this.otp,
    );
  }
}

