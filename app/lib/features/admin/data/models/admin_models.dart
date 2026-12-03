
enum PaymentStatus { pending, paid, refunded, failed, cancelled }
enum EscrowStatus { notFunded, held, releasePending, released, refundPending, refunded }
enum ComplaintStatus { open, inReview, resolved, closed }
enum ServiceStatus { active, inactive }

class PaymentRecord {
  final String id;
  final String bookingId;
  final String customerName;
  final String workerName;
  final String? workerId;
  final double amount;
  final PaymentStatus status;
  final EscrowStatus escrowStatus;
  final DateTime date;
  final String method;
  final String? razorpayOrderId;
  final String? razorpayPaymentId;
  final String? transferId;
  final String? utrNumber;
  final String payoutStatus;
  final DateTime? payoutReleasedAt;
  final String? federationId;
  final String? federationName;
  final bool workerBankVerified;
  final String? workerBankAccountHolder;
  final String? workerBankName;
  final String? workerMaskedAccount;
  final String? workerIfscCode;
  final String? workerUpiId;

  PaymentRecord({
    required this.id,
    required this.bookingId,
    required this.customerName,
    required this.workerName,
    this.workerId,
    required this.amount,
    required this.status,
    this.escrowStatus = EscrowStatus.notFunded,
    required this.date,
    required this.method,
    this.razorpayOrderId,
    this.razorpayPaymentId,
    this.transferId,
    this.utrNumber,
    this.payoutStatus = 'PENDING',
    this.payoutReleasedAt,
    this.federationId,
    this.federationName,
    this.workerBankVerified = false,
    this.workerBankAccountHolder,
    this.workerBankName,
    this.workerMaskedAccount,
    this.workerIfscCode,
    this.workerUpiId,
  });

  bool get isPayoutReleased => payoutStatus.toUpperCase() == 'RELEASED';

  bool get isCashPayment => method.trim().toUpperCase().contains('CASH');

  bool get isGatewayEscrow => !isCashPayment;

  bool get isReadyForWeeklyEscrowRelease =>
      isGatewayEscrow && status == PaymentStatus.paid && !isPayoutReleased;

  String generateWeeklyUtr({int sequence = 1, DateTime? timestamp}) {
    final now = timestamp ?? DateTime.now();
    final y = now.year.toString();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final cleanId = id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final suffix = cleanId.length >= 4 ? cleanId.substring(cleanId.length - 4) : cleanId.padLeft(4, '0');
    final seqStr = sequence.toString().padLeft(2, '0');
    return 'UTR$y$m$d$seqStr$suffix';
  }

  String get allocatedTransferId {
    if (transferId != null && transferId!.isNotEmpty) return transferId!;
    final clean = id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final shortId = clean.length >= 8 ? clean.substring(0, 8) : clean.padRight(6, '0');
    return 'TRF-${date.year}-$shortId';
  }
}

class Complaint {
  final String id;
  final String customerName;
  final String workerName;
  final String bookingId;
  final String subject;
  final String description;
  final DateTime date;
  final String priority; // 'High', 'Medium', 'Low'
  final ComplaintStatus status;

  Complaint({
    required this.id,
    required this.customerName,
    required this.workerName,
    required this.bookingId,
    required this.subject,
    required this.description,
    required this.date,
    required this.priority,
    required this.status,
  });
}

class WelfareRecord {
  final String id;
  final String title;
  final String details;
  final String type;
  final String status;
  final String? workerId;
  final String? workerName;
  final double amount;
  final String? federationId;
  final String? federationName;
  final String sourceTable; // 'welfare' | 'insurance'
  final DateTime? createdAt;
  final String? adminRemarks;

  WelfareRecord({
    required this.id,
    required this.title,
    required this.details,
    required this.type,
    required this.status,
    this.workerId,
    this.workerName,
    this.amount = 0.0,
    this.federationId,
    this.federationName,
    this.sourceTable = 'welfare',
    this.createdAt,
    this.adminRemarks,
  });

  WelfareRecord copyWith({
    String? status,
    String? adminRemarks,
    String? details,
  }) {
    return WelfareRecord(
      id: id,
      title: title,
      details: details ?? this.details,
      type: type,
      status: status ?? this.status,
      workerId: workerId,
      workerName: workerName,
      amount: amount,
      federationId: federationId,
      federationName: federationName,
      sourceTable: sourceTable,
      createdAt: createdAt,
      adminRemarks: adminRemarks ?? this.adminRemarks,
    );
  }
}

class AdminDashboardStats {
  final int totalWorkers;
  final int verifiedWorkers;
  final int pendingVerifications;
  final int activeBookings;
  final double escrowLocked;
  final double welfarePool;
  final double fairWorkIndex;

  AdminDashboardStats({
    required this.totalWorkers,
    required this.verifiedWorkers,
    required this.pendingVerifications,
    required this.activeBookings,
    required this.escrowLocked,
    required this.welfarePool,
    required this.fairWorkIndex,
  });
}

class AdminCustomerProfile {
  final String id;
  final String name;
  final String phone;
  final int totalBookings;
  final DateTime lastBooking;
  final String status;
  final String? email;
  final String? state;
  final String? district;
  final String? city;
  final String? area;
  final String? federationId;
  final String? federationName;
  final DateTime? createdAt;

  AdminCustomerProfile({
    required this.id,
    required this.name,
    required this.phone,
    required this.totalBookings,
    required this.lastBooking,
    required this.status,
    this.email,
    this.state,
    this.district,
    this.city,
    this.area,
    this.federationId,
    this.federationName,
    this.createdAt,
  });

  String get locationSummary {
    final parts = [city, district, state].where((p) => p != null && p.isNotEmpty).toSet().toList();
    if (parts.isEmpty) return 'India';
    return parts.join(', ');
  }
}

class AdminService {
  final String id;
  final String name;
  final String icon;
  final ServiceStatus status;
  final String? description;
  final String? category;
  final String? federationId;
  final String? federationName;

  AdminService({
    required this.id,
    required this.name,
    required this.icon,
    required this.status,
    this.description,
    this.category,
    this.federationId,
    this.federationName,
  });

  bool get isGlobal => federationId == null || federationId!.isEmpty;
  bool get isActive => status == ServiceStatus.active;

  AdminService copyWith({
    String? id,
    String? name,
    String? icon,
    ServiceStatus? status,
    String? description,
    String? category,
    String? federationId,
    String? federationName,
    bool clearFederation = false,
  }) {
    return AdminService(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      status: status ?? this.status,
      description: description ?? this.description,
      category: category ?? this.category,
      federationId: clearFederation ? null : (federationId ?? this.federationId),
      federationName: clearFederation ? null : (federationName ?? this.federationName),
    );
  }
}
