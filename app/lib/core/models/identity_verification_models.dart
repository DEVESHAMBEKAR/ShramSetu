import '../utils/phone_number_util.dart';

/// Represents the dual-primary identity verification state of a user
/// across both mobile number and email address.
class IdentityVerificationStatus {
  final String userId;
  final String? role;
  final String? fullName;
  final String? email;
  final String? phone;
  final bool emailVerified;
  final bool phoneVerified;

  const IdentityVerificationStatus({
    required this.userId,
    this.role,
    this.fullName,
    this.email,
    this.phone,
    this.emailVerified = false,
    this.phoneVerified = false,
  });

  bool get hasRealEmail {
    final clean = email?.trim() ?? '';
    if (clean.isEmpty) return false;
    if (clean.toLowerCase().endsWith('@shramsetu.internal')) return false;
    return RegExp(r'^[\w\.-]+@[\w-]+\.\w{2,}$').hasMatch(clean);
  }

  bool get hasValidPhone =>
      phone != null && PhoneNumberUtil.cleanIndianPhone(phone!).length == 10;

  /// True only when BOTH primary identifiers (10-digit mobile + real email)
  /// are present and verified.
  bool get isDualVerified =>
      hasRealEmail && emailVerified && hasValidPhone && phoneVerified;

  bool get needsEmailVerification => !hasRealEmail || !emailVerified;
  bool get needsPhoneVerification => !hasValidPhone || !phoneVerified;
}

/// Result returned after sending an email verification OTP/link.
class EmailOtpDispatchResult {
  final bool sent;
  final bool alreadyVerified;
  final bool rateLimited;
  final bool linkSent;
  final String? provider;
  final String? message;

  const EmailOtpDispatchResult({
    required this.sent,
    this.alreadyVerified = false,
    this.rateLimited = false,
    this.linkSent = false,
    this.provider,
    this.message,
  });
}

/// Resolution outcome after Google OAuth sign-in across Customer and Worker portals.
class GoogleAuthResolution {
  final String effectiveUserId;
  final String role;
  final bool accountAlreadyExists;
  final String email;
  final String phone;
  final String fullName;
  final String? avatarUrl;
  final bool emailVerified;
  final bool phoneVerified;
  final bool isProfileComplete;
  final bool isWorkerRegistered;
  final String? workerStatus;

  const GoogleAuthResolution({
    required this.effectiveUserId,
    required this.role,
    required this.accountAlreadyExists,
    required this.email,
    required this.phone,
    required this.fullName,
    this.avatarUrl,
    this.emailVerified = true,
    this.phoneVerified = false,
    this.isProfileComplete = false,
    this.isWorkerRegistered = false,
    this.workerStatus,
  });

  bool get hasValidPhone => PhoneNumberUtil.cleanIndianPhone(phone).length == 10;
  bool get needsPhoneVerification => !hasValidPhone || !phoneVerified;
  bool get needsEmailVerification => email.trim().isEmpty || !emailVerified;
}
