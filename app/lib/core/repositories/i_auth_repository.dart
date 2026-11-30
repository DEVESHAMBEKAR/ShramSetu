import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/identity_verification_models.dart';

abstract class IAuthRepository {
  Future<void> sendOtp(String phone);
  Future<bool> verifyOtp(String phone, String otp);
  Future<bool> login(String email, String password);
  Future<bool> signInWithGoogle({required String role, String? loginHint});
  Future<void> logout();
  Future<void> updatePassword(String newPassword);
  Future<User?> getCurrentUser();
  Future<String?> getUserRole();
  Stream<AuthState> get authStateChanges;

  /// Sends a 6-digit verification code to [email] without replacing the active session.
  Future<EmailOtpDispatchResult> sendEmailVerificationOtp(String email);

  /// Verifies the 6-digit [otp] sent to [email] for identity verification.
  Future<bool> verifyEmailVerificationOtp({required String email, required String otp});

  /// Sends SMS OTP to verify & link [phone] without signing out an active Google session.
  Future<void> sendLinkPhoneOtp(String phone);

  /// Verifies SMS OTP for [phone] without replacing an active Google OAuth user.
  Future<bool> verifyLinkPhoneOtp({required String phone, required String otp});

  /// Returns true when the current active auth session already verified [email] via Google OAuth.
  Future<bool> hasVerifiedGoogleEmailSession(String email);

  /// Re-checks whether [email] was verified asynchronously (e.g. Firebase verification link or Google session).
  Future<bool> checkEmailVerificationStatus(String email);
}
