import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/dependency_injection.dart';
import '../models/identity_verification_models.dart';
import '../utils/phone_number_util.dart';
import 'firebase_phone_auth_service.dart';
import 'local_storage_service.dart';
import '../../features/worker/data/models/worker_models.dart';

/// Orchestrates unified dual-primary (Email + Mobile) identity resolution,
/// Google OAuth login-vs-registration, and cross-portal security checks.
class AuthIdentityService {
  AuthIdentityService._();
  static final AuthIdentityService instance = AuthIdentityService._();

  bool _isSyntheticEmail(String? email) {
    final clean = (email ?? '').trim().toLowerCase();
    return clean.isEmpty || clean.endsWith('@shramsetu.internal');
  }

  /// Resolves an authenticated Google OAuth user against primary email + user records:
  /// - If an account with the verified Google email already exists for [portalRole], logs into it.
  /// - If registered for a DIFFERENT role (e.g., Worker vs Customer vs Admin), logs out & rejects.
  /// - If no account exists yet for that email, provisions a new account with email pre-verified
  ///   and flags phone verification as still required.
  Future<GoogleAuthResolution> resolveGoogleSignIn({
    required User user,
    required String portalRole,
  }) async {
    final targetRole = portalRole.trim().toUpperCase();
    final pendingLinkUserId = LocalStorageService.getString('pending_google_link_user_id')?.trim();
    final pendingLinkPhoneRaw = LocalStorageService.getString('pending_google_link_phone')?.trim();
    final pendingLinkPhone = pendingLinkPhoneRaw != null
        ? PhoneNumberUtil.cleanIndianPhone(pendingLinkPhoneRaw)
        : '';

    void clearPendingKeys() {
      LocalStorageService.remove('pending_google_auth_role');
      LocalStorageService.remove('pending_google_link_user_id');
      LocalStorageService.remove('pending_google_link_phone');
    }

    final googleEmail = (user.email ?? '').trim().toLowerCase();
    if (googleEmail.isEmpty || _isSyntheticEmail(googleEmail)) {
      clearPendingKeys();
      await DI.authRepo.logout();
      throw Exception('Google account did not return a verified email address.');
    }

    final isLinkingExistingAccount =
        pendingLinkUserId != null && pendingLinkUserId.isNotEmpty;

    if (!isLinkingExistingAccount) {
      // Fresh Google sign-in must never inherit a lingering Firebase Phone session or
      // cached local user IDs from a previously logged-in mobile/email account.
      try {
        if (FirebasePhoneAuthService.instance.isAvailable) {
          await FirebasePhoneAuthService.instance.signOut();
        }
      } catch (_) {}
      LocalStorageService.remove('active_user_id');
      LocalStorageService.remove('active_customer_id');
      LocalStorageService.remove('active_worker_id');
      LocalStorageService.remove('worker_user_id');
      LocalStorageService.remove('active_session_phone');
      LocalStorageService.remove('active_session_email');
    }

    // 1. Primary lookup strictly by verified email (or explicit pending link target)
    final existingByEmail = await DI.userRepo.findUserByEmail(googleEmail);
    final existingByPending = isLinkingExistingAccount
        ? await DI.userRepo.getUserProfile(pendingLinkUserId)
        : null;
    final rawExistingById = await DI.userRepo.getUserProfile(user.id);
    final existingIdEmail =
        (rawExistingById?['email']?.toString() ?? '').trim().toLowerCase();
    final existingById = (rawExistingById != null &&
            (isLinkingExistingAccount ||
                existingIdEmail.isEmpty ||
                _isSyntheticEmail(existingIdEmail) ||
                existingIdEmail == googleEmail))
        ? rawExistingById
        : null;
    final existingByPhone = (isLinkingExistingAccount && pendingLinkPhone.length == 10)
        ? await DI.userRepo.findUserByPhone(pendingLinkPhone)
        : null;

    Map<String, dynamic>? primaryRecord = isLinkingExistingAccount
        ? (existingByPending ?? existingByEmail ?? existingByPhone ?? existingById)
        : (existingByEmail ?? existingById);

    // Cross-role check across all matched identity records
    for (final candidate in [existingByPending, existingByEmail, existingByPhone, existingById]) {
      if (candidate == null) continue;
      final r = candidate['role']?.toString().trim().toUpperCase();
      if (r != null && r.isNotEmpty && r != targetRole) {
        clearPendingKeys();
        await DI.authRepo.logout();
        final label = switch (r) {
          'WORKER' => 'Worker Partner',
          'CUSTOMER' => 'Customer',
          'ADMIN' || 'SUPER_ADMIN' || 'FEDERATION_ADMIN' => 'Cooperative Administrator',
          _ => r,
        };
        throw Exception(
          'Access denied: $googleEmail is already registered as a $label. Please use the $label portal to sign in.',
        );
      }
    }

    if (isLinkingExistingAccount &&
        existingByEmail != null &&
        existingByEmail['id']?.toString() != pendingLinkUserId) {
      final existingEmailPhone =
          PhoneNumberUtil.cleanIndianPhone(existingByEmail['phone']?.toString() ?? '');
      if (existingEmailPhone.length == 10 && existingEmailPhone != pendingLinkPhone) {
        clearPendingKeys();
        throw Exception(
          'This email ($googleEmail) is already registered to another mobile account (+91 $existingEmailPhone).',
        );
      }
      await DI.userRepo.releaseUnclaimedEmailStub(
        stubUserId: existingByEmail['id'].toString(),
        targetUserId: pendingLinkUserId,
        email: googleEmail,
      );
    }

    if (isLinkingExistingAccount && user.id != pendingLinkUserId) {
      await DI.userRepo.releaseUnclaimedEmailStub(
        stubUserId: user.id,
        targetUserId: pendingLinkUserId,
        email: googleEmail,
      );
    }

    final bool accountAlreadyExists = isLinkingExistingAccount || existingByEmail != null;
    final String effectiveUserId = isLinkingExistingAccount
        ? pendingLinkUserId
        : ((existingByEmail?['id']?.toString().isNotEmpty == true)
            ? existingByEmail!['id'].toString()
            : (primaryRecord?['id']?.toString().isNotEmpty == true
                ? primaryRecord!['id'].toString()
                : user.id));

    final metaName = (user.userMetadata?['full_name'] ??
            user.userMetadata?['name'] ??
            '')
        .toString()
        .trim();
    final existingName = (primaryRecord?['full_name']?.toString() ?? '').trim();
    final effectiveName = (existingName.isNotEmpty && !existingName.startsWith('User '))
        ? existingName
        : (metaName.isNotEmpty ? metaName : googleEmail.split('@').first);

    final existingPhone = (primaryRecord?['phone']?.toString() ??
            (isLinkingExistingAccount && pendingLinkPhone.isNotEmpty
                ? pendingLinkPhone
                : ''))
        .trim();
    final cleanPhone = pendingLinkPhone.length == 10
        ? pendingLinkPhone
        : PhoneNumberUtil.cleanIndianPhone(existingPhone);
    final avatarUrl = (user.userMetadata?['avatar_url'] ??
            user.userMetadata?['picture'] ??
            primaryRecord?['avatar_url'])
        ?.toString();

    // Provision new account if missing, or sync verified Google email onto existing account
    try {
      await DI.userRepo.upsertUserProfile(
        userId: effectiveUserId,
        role: targetRole,
        phone: cleanPhone.isNotEmpty ? cleanPhone : existingPhone,
        fullName: effectiveName,
      );
      await DI.userRepo.markEmailVerified(
        userId: effectiveUserId,
        email: googleEmail,
      );
      if (cleanPhone.length == 10 && isLinkingExistingAccount) {
        await DI.userRepo.markPhoneVerified(
          userId: effectiveUserId,
          phone: cleanPhone,
        );
      }
      if (targetRole == 'CUSTOMER' && accountAlreadyExists) {
        await DI.userRepo.updateCustomerProfile(
          userId: effectiveUserId,
          fullName: effectiveName,
          phone: cleanPhone.isNotEmpty ? cleanPhone : existingPhone,
          email: googleEmail,
          avatarUrl: avatarUrl,
        );
      }
    } catch (_) {}

    // Persist session identity markers strictly for the resolved account
    LocalStorageService.setString('active_session_method', 'google');
    LocalStorageService.setString('active_user_id', effectiveUserId);
    LocalStorageService.setString('active_session_role', targetRole);
    LocalStorageService.setString('active_session_email', googleEmail);
    if (targetRole == 'CUSTOMER') {
      LocalStorageService.setString('active_customer_id', effectiveUserId);
    } else if (targetRole == 'WORKER') {
      LocalStorageService.setString('active_worker_id', effectiveUserId);
      LocalStorageService.setString('worker_user_id', effectiveUserId);
    }
    if (cleanPhone.isNotEmpty) {
      LocalStorageService.setString('active_session_phone', cleanPhone);
      LocalStorageService.setString('user_role_$cleanPhone', targetRole);
    }
    clearPendingKeys();

    final identityStatus = await DI.userRepo.getIdentityVerificationStatus(effectiveUserId);
    bool isProfileComplete = false;
    bool isWorkerRegistered = false;
    String? workerStatus;

    bool hasRealWorkerTrade(String? trade) {
      final t = (trade ?? '').trim().toLowerCase();
      return t.isNotEmpty &&
          t != 'general service' &&
          t != 'general services' &&
          t != 'artisan';
    }

    if (targetRole == 'CUSTOMER') {
      isProfileComplete = await DI.userRepo.isProfileComplete(effectiveUserId);
    } else if (targetRole == 'WORKER') {
      try {
        final profile = await DI.workerRepo.getWorkerProfile(effectiveUserId);
        final docs = await DI.workerRepo.getVerificationDocuments(profile.id);
        isWorkerRegistered = isWorkerRegistrationComplete(
          profile: profile,
          docs: docs,
          userId: effectiveUserId,
          phone: cleanPhone,
          hasRealTradeOverride: hasRealWorkerTrade(profile.trade),
        );
        workerStatus = profile.verificationStatus.toDb();
      } catch (_) {}
    }

    return GoogleAuthResolution(
      effectiveUserId: effectiveUserId,
      role: targetRole,
      accountAlreadyExists: accountAlreadyExists,
      email: googleEmail,
      phone: identityStatus.phone ?? existingPhone,
      fullName: effectiveName,
      avatarUrl: avatarUrl,
      emailVerified: true,
      phoneVerified: identityStatus.phoneVerified,
      isProfileComplete: isProfileComplete,
      isWorkerRegistered: isWorkerRegistered,
      workerStatus: workerStatus,
    );
  }

  /// Ensures [email] is not already bound to another mobile-verified account before verification.
  /// Unclaimed/un-phoned stub rows created during prior verification attempts are allowed so
  /// OTP or Google proof can cleanly reclaim the email onto [currentUserId].
  Future<void> ensureEmailAvailableForUser({
    required String email,
    required String currentUserId,
    String? expectedRole,
    String? currentPhone,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || _isSyntheticEmail(cleanEmail)) {
      throw Exception('Please enter a valid personal email address.');
    }
    final existing = await DI.userRepo.findUserByEmail(cleanEmail);
    if (existing != null && existing['id']?.toString() != currentUserId) {
      final existingRole = existing['role']?.toString().trim().toUpperCase();
      if (expectedRole != null &&
          expectedRole.trim().isNotEmpty &&
          existingRole != null &&
          existingRole.isNotEmpty &&
          existingRole != expectedRole.trim().toUpperCase()) {
        throw Exception(
          'Access denied: $cleanEmail is already registered under a different portal role ($existingRole).',
        );
      }

      final existingPhone =
          PhoneNumberUtil.cleanIndianPhone(existing['phone']?.toString() ?? '');
      if (existingPhone.length == 10) {
        String callerPhone = PhoneNumberUtil.cleanIndianPhone(currentPhone ?? '');
        if (callerPhone.isEmpty) {
          final currentProfile = await DI.userRepo.getUserProfile(currentUserId);
          callerPhone =
              PhoneNumberUtil.cleanIndianPhone(currentProfile?['phone']?.toString() ?? '');
        }
        if (callerPhone.isEmpty) {
          callerPhone = PhoneNumberUtil.cleanIndianPhone(
            LocalStorageService.getString('active_session_phone') ?? '',
          );
        }

        if (callerPhone.isEmpty || existingPhone != callerPhone) {
          throw Exception(
            'This email ($cleanEmail) is already registered to another account (+91 $existingPhone). Please sign in with that account or use a different email.',
          );
        }
      }
    }
  }

  /// Returns true ONLY when the worker has genuinely completed the registration form
  /// (never returning true for a fresh empty/auto-inserted row).
  bool isWorkerRegistrationComplete({
    required WorkerProfile profile,
    required List<dynamic> docs,
    String? userId,
    String? phone,
    bool? hasRealTradeOverride,
  }) {
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone ?? profile.phone);
    final resolvedUserId = (userId ?? profile.id).trim();
    if ((cleanPhone.isNotEmpty &&
            LocalStorageService.getBool('worker_registered_$cleanPhone') == true) ||
        (resolvedUserId.isNotEmpty &&
            LocalStorageService.getBool('worker_registered_$resolvedUserId') == true)) {
      return true;
    }

    final cleanTrade = (profile.trade ?? '').trim().toLowerCase();
    final hasRealTrade = hasRealTradeOverride ??
        (cleanTrade.isNotEmpty &&
            cleanTrade != 'general service' &&
            cleanTrade != 'general services' &&
            cleanTrade != 'artisan');

    final hasRealName = profile.name.trim().isNotEmpty &&
        !profile.name.startsWith('Artisan') &&
        !profile.name.startsWith('User ');

    final hasSubmittedWorkflowStatus =
        profile.verificationStatus == VerificationStatus.approved ||
        profile.verificationStatus == VerificationStatus.underReview ||
        profile.verificationStatus == VerificationStatus.changesRequired ||
        profile.verificationStatus == VerificationStatus.rejected ||
        profile.verificationStatus == VerificationStatus.suspended;

    return hasRealName &&
        (docs.isNotEmpty || hasRealTrade || hasSubmittedWorkflowStatus);
  }

  /// Ensures [phone] is not already bound to a different role or user account before verification.
  Future<void> ensurePhoneAvailableForUser({
    required String phone,
    required String currentUserId,
    required String expectedRole,
  }) async {
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone);
    if (cleanPhone.length != 10) {
      throw Exception('Please enter a valid 10-digit Indian mobile number.');
    }
    final existing = await DI.userRepo.findUserByPhone(cleanPhone);
    if (existing != null && existing['id']?.toString() != currentUserId) {
      final existingRole = existing['role']?.toString().trim().toUpperCase();
      if (existingRole != null && existingRole != expectedRole.toUpperCase()) {
        throw Exception(
          'Access denied: +91 $cleanPhone is registered under a different portal role ($existingRole).',
        );
      }
      throw Exception(
        'Mobile +91 $cleanPhone is already registered to another account. Please sign in with that mobile number instead.',
      );
    }
  }
}
