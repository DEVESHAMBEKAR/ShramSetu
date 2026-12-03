import '../../features/admin/data/models/admin_models.dart';
import '../../features/worker/data/models/worker_models.dart';
import '../models/federation_models.dart';
import '../models/insurance_models.dart';

abstract class IAdminRepository {
  Future<AdminDashboardStats> getDashboardStats();

  Future<List<WorkerProfile>> getWorkers();
  Future<void> startReview(String workerId, {String? remarks});
  Future<void> approveWorker(String workerId, {String? remarks});
  Future<void> requestChanges(String workerId, {required String remarks});
  Future<void> rejectWorker(String workerId, {String? remarks});
  Future<void> suspendWorker(String workerId, {String? remarks});

  /// Fetch KYC documents uploaded by a specific worker.
  Future<List<Map<String, dynamic>>> getWorkerDocuments(String workerId);

  /// Update inspection status for a specific uploaded document.
  Future<void> updateDocumentStatus(String documentId, String status, {String? remarks});

  /// Verify, flag, or request resubmission of a worker's payout bank account & passbook.
  Future<void> updateWorkerBankVerificationStatus(
    String workerId, {
    required String status,
    String? remarks,
  });

  /// Fetch verification history audit trail for a worker.
  Future<List<WorkerVerificationHistoryItem>> getVerificationHistory(String workerId);

  /// Fetch worker welfare & insurance policy
  Future<WorkerInsuranceModel?> getWorkerInsurance(String workerId);

  /// Update worker insurance policy / verification status
  Future<void> updateWorkerInsurance(WorkerInsuranceModel insurance);

  /// Approve worker insurance application, assign series+serial policy number, and activate
  Future<WorkerInsuranceModel> approveWorkerInsurance(String workerId, {String? remarks});

  /// Cancel/suspend an active worker insurance policy (preserves serial & policy record so admin can restart it)
  Future<WorkerInsuranceModel> cancelWorkerInsurance(String workerId, {String? remarks});

  /// Restart a previously cancelled or suspended worker insurance policy
  Future<WorkerInsuranceModel> restartWorkerInsurance(String workerId, {String? remarks});

  /// Reject a pending worker insurance application with admin analysis remarks
  Future<WorkerInsuranceModel> rejectWorkerInsurance(String workerId, {String? remarks});

  /// Update worker designated service areas (by admin)
  Future<void> updateWorkerServiceAreas(String workerId, List<String> serviceAreas);

  /// Update worker trade, primary skill, skill level, and experience in database (by admin)
  Future<void> updateWorkerSkills(
    String workerId, {
    required String trade,
    required String primarySkill,
    String? skillLevel,
    int? experienceYears,
  });

  /// Fetch area change tickets raised by workers
  Future<List<Map<String, dynamic>>> getAreaChangeTickets({String? federationId});

  /// Resolve an area change ticket (approve or reject)
  Future<void> resolveAreaChangeTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required List<String> approvedAreas,
    String? remarks,
  });

  Future<List<JobRequest>> getBookings();
  Stream<List<JobRequest>> watchBookings();
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus);

  Future<List<PaymentRecord>> getPayments();

  Future<List<Complaint>> getComplaints();
  Future<void> updateComplaintStatus(String complaintId, ComplaintStatus newStatus);

  Future<List<WelfareRecord>> getWelfareRecords();
  Future<WelfareRecord> createWelfareRecord({
    required String workerId,
    required String type,
    required double amount,
    required String description,
    String status = 'APPROVED',
  });
  Future<void> updateWelfareRecordStatus(
    String recordId, {
    required String status,
    String sourceTable = 'welfare',
    String? workerId,
    String? remarks,
  });

  Future<List<AdminCustomerProfile>> getCustomers();

  /// Update customer details including name, phone, email, address, and assigned federation.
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
  });

  /// Modify customer booking / order (status, scheduled date/time, notes)
  Future<void> modifyBooking({
    required String bookingId,
    BookingStatus? status,
    String? scheduledDate,
    String? scheduledTime,
    String? notes,
  });

  Future<List<AdminService>> getServices();
  Future<void> toggleServiceStatus(String serviceId);
  Future<AdminService> addService({
    required String name,
    required String icon,
    String? description,
    String? category,
    String? federationId,
    String? federationName,
    bool isActive = true,
  });
  Future<AdminService> updateService(
    String serviceId, {
    required String name,
    required String icon,
    String? description,
    String? category,
    String? federationId,
    String? federationName,
    required bool isActive,
  });
  Future<void> deleteService(String serviceId);

  /// Transfer a worker to a new cooperative federation (Super Admin action).
  Future<void> transferWorkerFederation(
    String workerId,
    String newFederationId,
    String newFederationName, {
    String? reason,
  });

  /// Provision a new Federation Admin with login credentials and assigned scope
  Future<Map<String, dynamic>> createFederationAdmin({
    required String email,
    required String password,
    required String fullName,
    required String phone,
    required String federationId,
  });

  /// Get list of assigned federation admins, optionally filtered by federationId
  Future<List<Map<String, dynamic>>> getFederationAdmins({String? federationId});

  /// Reassign an assigned federation admin to a new federation.
  Future<void> reassignFederationAdmin({
    required String userId,
    required String newFederationId,
    String? oldFederationId,
  });

  /// Remove/de-assign an admin from a federation.
  Future<void> removeFederationAdmin({
    required String userId,
    required String federationId,
  });

  /// Reset or change a federation admin's password (Super Admin action).
  Future<void> resetFederationAdminPassword({
    required String userId,
    required String newPassword,
    bool requirePasswordChange = true,
  });

  /// Update federation admin user details (e.g. full name, phone).
  Future<void> updateFederationAdminDetails({
    required String userId,
    String? fullName,
    String? phone,
  });

  /// Get trade/skill change tickets (optionally scoped by federationId).
  Future<List<Map<String, dynamic>>> getSkillChangeTickets({String? federationId});

  /// Inspect & resolve a worker trade skill change ticket.
  /// Applying the requested trade & skill ONLY happens when isApproved is true.
  Future<void> resolveSkillChangeTicket({
    required String ticketId,
    required String workerId,
    required bool isApproved,
    required String requestedTrade,
    required String requestedSkill,
    String? remarks,
  });

  /// Release a payout to a bank-verified worker from their allocated federation
  /// while assigning/updating the Transfer ID and UTR number.
  Future<PaymentRecord> releasePaymentPayout({
    required String paymentId,
    required String utrNumber,
    String? transferId,
  });

  /// Manually trigger the weekly Federation Admin 1-click batch release for all
  /// bank-verified Gateway escrow payments (never includes Cash payments), generating UTRs.
  Future<List<PaymentRecord>> releaseWeeklyEscrowBatch({
    String? federationId,
    String? batchUtrPrefix,
  });

  /// Fetch worker bank account verification requests (optionally scoped by federationId).
  Future<List<Map<String, dynamic>>> getBankChangeRequests({String? federationId});

  /// Inspect and resolve a worker bank account verification request (APPROVED / RESUBMIT / FLAGGED).
  Future<void> resolveBankChangeRequest({
    required String requestId,
    required String workerId,
    required String status,
    String? remarks,
  });

  /// Directly fetch live bank & passbook columns for a worker when inspecting details.
  Future<Map<String, dynamic>?> getWorkerBankDetails(String workerId);

  /// Fetch all cooperative federations with active status and state metadata.
  Future<List<FederationModel>> getFederations();

  /// Realtime event stream notifying listeners when any core Super Admin entity changes.
  Stream<void> watchSuperAdminDashboardChanges();
}
