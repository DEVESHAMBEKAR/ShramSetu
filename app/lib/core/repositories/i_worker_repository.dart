import '../../features/worker/data/models/worker_models.dart';
import '../models/insurance_models.dart';

abstract class IWorkerRepository {
  /// Fetch the worker's profile using their auth user ID
  Future<WorkerProfile> getWorkerProfile(String workerId);
  Future<void> updateWorkerAvailability(String workerId, bool isAvailable);
  Future<void> updateProfileImage(String workerId, String imageUrl);
  Future<List<JobRequest>> getJobRequests(String workerId);
  Future<List<Map<String, dynamic>>> getVerificationDocuments(String workerId);
  Future<void> submitVerificationDocument(String workerId, String documentType, String storagePath, String fileName, String mimeType, int fileSize);
  Future<void> submitForVerification(String workerId);

  /// Register or update worker profile details during initial onboarding with 20-field structure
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
  });

  /// Update or add worker payout bank account details (marks bank status PENDING for admin review)
  Future<void> updateWorkerBankDetails(
    String workerId, {
    required String accountHolderName,
    required String accountNumber,
    required String ifscCode,
    required String bankName,
    String? branchName,
    String? upiId,
  });

  /// Update worker designated service areas (by admin or verified ticket approval)
  Future<void> updateWorkerServiceAreas(String workerId, List<String> serviceAreas);

  /// Raise an area change ticket from a verified worker to their federation admin
  Future<void> raiseAreaChangeTicket({
    required String workerId,
    required List<String> requestedAreas,
    required String reason,
  });

  /// Get pending area change tickets for a worker
  Future<List<Map<String, dynamic>>> getAreaChangeTickets(String workerId);

  /// Update worker credentials (mobile and email)
  Future<void> updateWorkerCredentials(
    String workerId, {
    required String phone,
    required String email,
  });

  /// Update worker trade / primary skill (for initial setup / admin approval)
  Future<void> updateWorkerTrade(String workerId, String trade);

  /// Raise a trade/skill change ticket with supporting certificate for Admin verification.
  /// Worker's active trade skill only updates after Admin verifies the certificate and approves.
  Future<void> raiseSkillChangeTicket({
    required String workerId,
    required String requestedTrade,
    required String requestedSkill,
    required String supportingDocPath,
    required String supportingDocName,
    String? supportingDocMime,
    int? supportingDocSize,
    required String reason,
  });

  /// Get pending/resolved trade skill change tickets for a worker
  Future<List<Map<String, dynamic>>> getSkillChangeTickets(String workerId);

  /// Resubmit worker application after changes requested (transitions CHANGES_REQUIRED -> UNDER_REVIEW)
  Future<void> resubmitForVerification(String workerId);

  /// Fetch verification history audit trail
  Future<List<WorkerVerificationHistoryItem>> getVerificationHistory(String workerId);


  /// Fetch all active, pending, or completed jobs for the worker
  Future<List<JobRequest>> getWorkerBookings();

  /// Realtime stream watching all assigned jobs for the authenticated worker
  Stream<List<JobRequest>> watchWorkerBookings();

  /// Update the worker's current service location coordinates and timestamp
  Future<void> updateWorkerLocation(
    String workerId, {
    required double latitude,
    required double longitude,
    String? locationTag,
  });

  /// Update the status of a specific booking (e.g. pending -> confirmed -> completed)
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus);

  /// Verifies the customer-provided 4-digit completion OTP for [bookingId].
  Future<bool> verifyCompletionOtp(String bookingId, String enteredOtp);

  /// Fetch the worker's cooperative group insurance & welfare fund record
  Future<WorkerInsuranceModel?> getWorkerInsurance(String workerId);

  /// Submit application for worker welfare & group insurance coverage
  Future<WorkerInsuranceModel> applyForInsurance(String workerId, {String? coverageType, double? coverageAmount});

  /// Verify a worker publicly via QR token, formatted worker_code, or ID.
  /// Returns public non-PII worker card verification details or null if not found.
  Future<Map<String, dynamic>?> verifyWorkerByToken(String tokenOrCode);

  /// Fetch welfare benefit records (such as Tool Upgrade Loan applications) for a worker.
  Future<List<Map<String, dynamic>>> getWelfareBenefits(String workerId);

  /// Submit a 0% interest cooperative Tool Upgrade Loan application (up to ₹20,000).
  Future<Map<String, dynamic>> applyForToolLoan({
    required String workerId,
    required double amount,
    required String purpose,
    String? toolCategory,
  });

  /// Fetch ONLY the contact phone number of the worker's assigned Federation Admin / Federation support desk.
  /// Never returns personal/admin names to enforce privacy on worker screens.
  Future<String?> getAssignedFederationAdminPhone(String workerId);
}
