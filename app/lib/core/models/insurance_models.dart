/// Typed models for Worker Welfare & Group Insurance Profile in ShramSetu.
/// NOTE: External insurance provider integration pending. This represents
/// the authoritative cooperative registry and federation administration record layer.
library;

import 'dart:math';

enum InsuranceStatus {
  notApplied,
  pending,
  active,
  expired,
  suspended,
  cancelled;

  String toDbString() {
    switch (this) {
      case InsuranceStatus.notApplied:
        return 'NOT_APPLIED';
      case InsuranceStatus.pending:
        return 'PENDING';
      case InsuranceStatus.active:
        return 'ACTIVE';
      case InsuranceStatus.expired:
        return 'EXPIRED';
      case InsuranceStatus.suspended:
        return 'SUSPENDED';
      case InsuranceStatus.cancelled:
        return 'CANCELLED';
    }
  }

  static InsuranceStatus fromDbString(String? val) {
    if (val == null) return InsuranceStatus.notApplied;
    switch (val.trim().toUpperCase()) {
      case 'ACTIVE':
        return InsuranceStatus.active;
      case 'EXPIRED':
        return InsuranceStatus.expired;
      case 'SUSPENDED':
        return InsuranceStatus.suspended;
      case 'CANCELLED':
        return InsuranceStatus.cancelled;
      case 'PENDING':
      case 'PENDING_APPROVAL':
        return InsuranceStatus.pending;
      case 'NOT_APPLIED':
      default:
        return InsuranceStatus.notApplied;
    }
  }

  String get displayLabel {
    switch (this) {
      case InsuranceStatus.notApplied:
        return 'Not Applied';
      case InsuranceStatus.pending:
        return 'Pending Approval';
      case InsuranceStatus.active:
        return 'Active Policy';
      case InsuranceStatus.expired:
        return 'Policy Expired';
      case InsuranceStatus.suspended:
        return 'Suspended';
      case InsuranceStatus.cancelled:
        return 'Cancelled';
    }
  }
}

enum InsuranceVerificationStatus {
  verified,
  pending,
  rejected;

  String toDbString() => name.toUpperCase();

  static InsuranceVerificationStatus fromDbString(String? val) {
    if (val == null) return InsuranceVerificationStatus.pending;
    switch (val.trim().toUpperCase()) {
      case 'VERIFIED':
        return InsuranceVerificationStatus.verified;
      case 'REJECTED':
        return InsuranceVerificationStatus.rejected;
      case 'PENDING':
      default:
        return InsuranceVerificationStatus.pending;
    }
  }
}

class WorkerInsuranceModel {
  final String id;
  final String workerId;
  final String providerName;
  final String policyNumber;
  final String coverageType;
  final double coverageAmount;
  final DateTime startDate;
  final DateTime expiryDate;
  final InsuranceStatus status;
  final InsuranceVerificationStatus verificationStatus;
  final String? adminRemarks;
  final String? claimSupportPhone;
  final String? claimInstructions;
  final bool isExternalIntegrationPending;
  final int? requestSerial;
  final String? policySeries;

  WorkerInsuranceModel({
    String? id,
    required this.workerId,
    this.providerName = 'Maharashtra State Cooperative Labour Federation Welfare Pool',
    required this.policyNumber,
    this.coverageType = 'Accidental & Medical Health Cover',
    this.coverageAmount = 500000.0,
    DateTime? startDate,
    DateTime? expiryDate,
    DateTime? validUntil,
    this.status = InsuranceStatus.active,
    this.verificationStatus = InsuranceVerificationStatus.pending,
    this.adminRemarks,
    this.claimSupportPhone = '1800-266-9090',
    this.claimInstructions,
    this.isExternalIntegrationPending = true,
    this.requestSerial,
    this.policySeries,
  })  : id = id ?? 'ins-$workerId',
        startDate = startDate ?? DateTime.now(),
        expiryDate = expiryDate ?? validUntil ?? DateTime.now().add(const Duration(days: 365));

  DateTime get validUntil => expiryDate;

  /// Generates a series-consistent policy number tied serially to the request order
  /// with a secure randomized suffix: e.g. `POL-2026-0001-4829`.
  static String generateSeriesPolicyNumber({
    required int serialNumber,
    int? year,
    Random? random,
  }) {
    final effectiveYear = year ?? DateTime.now().year;
    final serialPad = serialNumber < 1 ? '0001' : serialNumber.toString().padLeft(4, '0');
    final rng = random ?? Random.secure();
    final randPart = (1000 + rng.nextInt(9000)).toString();
    return 'POL-$effectiveYear-$serialPad-$randPart';
  }

  static String currentSeriesPrefix([int? year]) => 'POL-${year ?? DateTime.now().year}';

  String get formattedSerial {
    final s = requestSerial ?? 1;
    return 'REQ-${s.toString().padLeft(4, '0')}';
  }

  /// Returns masked policy number (e.g., 'POL-••••-4921') to protect worker sensitive data.
  String get maskedPolicyNumber {
    if (policyNumber == 'PENDING_APPROVAL' || policyNumber.isEmpty) {
      return 'Pending Issuance';
    }
    if (policyNumber.length <= 4) return policyNumber;
    final last4 = policyNumber.substring(policyNumber.length - 4);
    return 'POL-••••-$last4';
  }

  bool get isPendingApproval => status == InsuranceStatus.pending;
  bool get isApproved => status == InsuranceStatus.active;
  bool get isCancelled => status == InsuranceStatus.cancelled || status == InsuranceStatus.suspended;
  bool get isRejected => verificationStatus == InsuranceVerificationStatus.rejected && !isApproved;
  bool get isNotApplied => status == InsuranceStatus.notApplied;
  bool get isExpired => DateTime.now().isAfter(expiryDate);

  WorkerInsuranceModel copyWith({
    String? id,
    String? workerId,
    String? providerName,
    String? policyNumber,
    String? coverageType,
    double? coverageAmount,
    DateTime? startDate,
    DateTime? expiryDate,
    InsuranceStatus? status,
    InsuranceVerificationStatus? verificationStatus,
    String? adminRemarks,
    String? claimSupportPhone,
    String? claimInstructions,
    bool? isExternalIntegrationPending,
    int? requestSerial,
    String? policySeries,
  }) {
    return WorkerInsuranceModel(
      id: id ?? this.id,
      workerId: workerId ?? this.workerId,
      providerName: providerName ?? this.providerName,
      policyNumber: policyNumber ?? this.policyNumber,
      coverageType: coverageType ?? this.coverageType,
      coverageAmount: coverageAmount ?? this.coverageAmount,
      startDate: startDate ?? this.startDate,
      expiryDate: expiryDate ?? this.expiryDate,
      status: status ?? this.status,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      adminRemarks: adminRemarks ?? this.adminRemarks,
      claimSupportPhone: claimSupportPhone ?? this.claimSupportPhone,
      claimInstructions: claimInstructions ?? this.claimInstructions,
      isExternalIntegrationPending: isExternalIntegrationPending ?? this.isExternalIntegrationPending,
      requestSerial: requestSerial ?? this.requestSerial,
      policySeries: policySeries ?? this.policySeries,
    );
  }

  factory WorkerInsuranceModel.fromJson(Map<String, dynamic> json) {
    final status = InsuranceStatus.fromDbString(json['status'] as String?);
    final verStatus = InsuranceVerificationStatus.fromDbString(json['verification_status'] as String?);
    final amt = (json['coverage_amount'] as num?)?.toDouble() ?? 500000.0;

    DateTime start;
    try {
      start = DateTime.parse(json['start_date'] as String);
    } catch (_) {
      start = DateTime.now().subtract(const Duration(days: 30));
    }

    DateTime expiry;
    try {
      expiry = DateTime.parse(json['expiry_date'] as String);
    } catch (_) {
      expiry = DateTime.now().add(const Duration(days: 335));
    }

    return WorkerInsuranceModel(
      id: json['id'] as String? ?? '',
      workerId: json['worker_id'] as String? ?? '',
      providerName: json['provider_name'] as String? ?? 'National Insurance Co. / Union Group Policy',
      policyNumber: json['policy_number'] as String? ?? 'NIC-GRP-0000',
      coverageType: json['coverage_type'] as String? ?? 'Accidental & Health Insurance',
      coverageAmount: amt,
      startDate: start,
      expiryDate: expiry,
      status: status,
      verificationStatus: verStatus,
      adminRemarks: json['admin_remarks'] as String?,
      requestSerial: (json['request_serial'] as num?)?.toInt(),
      policySeries: json['policy_series'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'worker_id': workerId,
        'provider_name': providerName,
        'policy_number': policyNumber,
        'coverage_type': coverageType,
        'coverage_amount': coverageAmount,
        'start_date': startDate.toIso8601String().split('T').first,
        'expiry_date': expiryDate.toIso8601String().split('T').first,
        'status': status.toDbString(),
        'verification_status': verificationStatus.toDbString(),
        if (adminRemarks != null) 'admin_remarks': adminRemarks,
        if (requestSerial != null) 'request_serial': requestSerial,
        if (policySeries != null) 'policy_series': policySeries,
      };
}
