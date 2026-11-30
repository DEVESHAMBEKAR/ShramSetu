import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/models/identity_verification_models.dart';
import '../../../../core/repositories/i_auth_repository.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/services/local_storage_service.dart';

class MockAuthRepository implements IAuthRepository {
  bool _isLoggedIn = false;
  String _mockRole = 'CUSTOMER';
  User? _currentUser;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty(); // Simple mock

  @override
  Future<User?> getCurrentUser() async {
    return _isLoggedIn ? _currentUser : null;
  }

  @override
  Future<String?> getUserRole() async {
    if (!_isLoggedIn) return null;
    if (_currentUser != null) {
      try {
        final role = await DI.userRepo.getUserRole(_currentUser!.id);
        if (role != null) return role;
      } catch (_) {}
    }
    return _mockRole;
  }

  @override
  Future<void> sendOtp(String phone) async {
    // Simulates sending OTP. Does nothing but wait slightly.
    await Future.delayed(const Duration(milliseconds: 500));
  }

  @override
  Future<bool> verifyOtp(String phone, String otp) async {
    await Future.delayed(const Duration(milliseconds: 500));
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    final isTestOtp = otp == '123456' || RegExp(r'^(\d)\1{5}$').hasMatch(otp);

    if (isTestOtp) {
      _isLoggedIn = true;
      String? knownOwnerId;
      try {
        final owner = await DI.userRepo.findUserByPhone(cleanPhone);
        knownOwnerId = owner?['id']?.toString();
      } catch (_) {}

      final userId = (knownOwnerId != null && knownOwnerId.isNotEmpty)
          ? knownOwnerId
          : (cleanPhone == '9876543210')
              ? 'mock_customer_01'
              : (cleanPhone == '9823145890')
                  ? 'mock_customer_02'
                  : 'mock_user_$cleanPhone';

      LocalStorageService.setString('active_session_method', 'phone');
      LocalStorageService.setString('active_session_phone', cleanPhone);

      _currentUser = User.fromJson(<String, dynamic>{
        'id': userId,
        'phone': phone,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{'role': 'CUSTOMER'},
        'user_metadata': <String, dynamic>{'role': 'CUSTOMER'},
        'created_at': DateTime.now().toIso8601String(),
      });

      try {
        await DI.notificationService.registerDeviceToken(userId: userId);
      } catch (_) {}
      return true;
    }
    return false;
  }

  @override
  Future<bool> login(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();
    final isValidEmail = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(cleanEmail);
    if (!isValidEmail || password.length < 6) {
      return false;
    }

    final isSuper = cleanEmail.contains('super');
    final role = isSuper ? 'SUPER_ADMIN' : 'ADMIN';
    _isLoggedIn = true;
    _mockRole = role;
    final adminId = 'admin_${cleanEmail.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')}';

    _currentUser = User.fromJson(<String, dynamic>{
      'id': adminId,
      'email': cleanEmail,
      'aud': 'authenticated',
      'app_metadata': <String, dynamic>{'role': role},
      'user_metadata': <String, dynamic>{'role': role},
      'created_at': DateTime.now().toIso8601String(),
    });

    try {
      await DI.userRepo.upsertUserProfile(
        userId: adminId,
        role: role,
        phone: '+91 98765 00000',
        fullName: isSuper ? 'Super Administrator' : 'Admin (${cleanEmail.split('@').first})',
      );
    } catch (_) {}

    try {
      await DI.notificationService.registerDeviceToken(userId: adminId);
    } catch (_) {}
    return true;
  }

  @override
  Future<bool> signInWithGoogle({required String role, String? loginHint}) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _isLoggedIn = true;
    _mockRole = role.toUpperCase();
    final isWorker = role.toUpperCase() == 'WORKER';
    final cleanHint = (loginHint ?? '').trim().toLowerCase();
    final mockEmail = cleanHint.isNotEmpty
        ? cleanHint
        : (isWorker ? 'ramesh.worker@gmail.com' : 'rajesh.customer@gmail.com');
    final mockName = isWorker ? 'Ramesh Kumar' : 'Rajesh Deshmukh';
    final pendingLinkId = LocalStorageService.getString('pending_google_link_user_id');
    String? knownEmailOwnerId;
    String? knownEmailPhone;
    if (pendingLinkId == null || pendingLinkId.isEmpty) {
      LocalStorageService.remove('active_user_id');
      LocalStorageService.remove('active_customer_id');
      LocalStorageService.remove('active_worker_id');
      LocalStorageService.remove('worker_user_id');
      LocalStorageService.remove('active_session_phone');
      LocalStorageService.setString('active_session_method', 'google');
      try {
        final owner = await DI.userRepo.findUserByEmail(mockEmail);
        knownEmailOwnerId = owner?['id']?.toString();
        knownEmailPhone = owner?['phone']?.toString();
      } catch (_) {}
    }

    final userId = (pendingLinkId != null && pendingLinkId.isNotEmpty)
        ? pendingLinkId
        : (knownEmailOwnerId != null && knownEmailOwnerId.isNotEmpty)
            ? knownEmailOwnerId
            : (cleanHint.isNotEmpty &&
                    cleanHint != 'ramesh.worker@gmail.com' &&
                    cleanHint != 'rajesh.customer@gmail.com')
                ? 'mock_google_${cleanHint.replaceAll(RegExp(r'[^a-z0-9]'), '_')}'
                : (isWorker ? 'mock_worker_01' : 'mock_customer_01');

    _currentUser = User.fromJson(<String, dynamic>{
      'id': userId,
      'email': mockEmail,
      'aud': 'authenticated',
      'app_metadata': <String, dynamic>{'role': _mockRole, 'provider': 'google'},
      'user_metadata': <String, dynamic>{
        'role': _mockRole,
        'full_name': mockName,
        'email': mockEmail,
        'avatar_url': 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&q=80&w=256',
      },
      'created_at': DateTime.now().toIso8601String(),
    });

    try {
      await DI.userRepo.upsertUserProfile(
        userId: userId,
        role: _mockRole,
        phone: (knownEmailPhone != null && knownEmailPhone.isNotEmpty)
            ? knownEmailPhone
            : (cleanHint.isEmpty
                ? (isWorker ? '+91 98765 43210' : '+91 98220 12345')
                : ''),
        fullName: mockName,
      );
    } catch (_) {}

    try {
      await DI.notificationService.registerDeviceToken(userId: userId);
    } catch (_) {}

    return true;
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    // Mock password update
  }

  @override
  Future<void> logout() async {
    _isLoggedIn = false;
    _currentUser = null;
    try {
      await DI.notificationService.deactivateCurrentToken();
    } catch (_) {}
  }

  @override
  Future<EmailOtpDispatchResult> sendEmailVerificationOtp(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!RegExp(r'^[\w\.-]+@[\w-]+\.\w{2,}$').hasMatch(cleanEmail)) {
      throw Exception('Please enter a valid email address.');
    }
    if (await hasVerifiedGoogleEmailSession(cleanEmail)) {
      return EmailOtpDispatchResult(
        sent: true,
        alreadyVerified: true,
        message: 'Verified directly via Google Account ($cleanEmail).',
      );
    }
    final activeId = LocalStorageService.getString('active_user_id') ?? (await getCurrentUser())?.id;
    if (activeId != null && activeId.isNotEmpty) {
      try {
        final idStatus = await DI.userRepo.getIdentityVerificationStatus(activeId);
        if (idStatus.emailVerified &&
            idStatus.hasRealEmail &&
            (idStatus.email ?? '').trim().toLowerCase() == cleanEmail) {
          return EmailOtpDispatchResult(
            sent: true,
            alreadyVerified: true,
            provider: 'verified',
            message: 'Email $cleanEmail is already verified.',
          );
        }
      } catch (_) {}
    }
    return EmailOtpDispatchResult(
      sent: true,
      alreadyVerified: false,
      message: 'Verification OTP sent to $cleanEmail (Demo code: 123456).',
    );
  }

  @override
  Future<bool> verifyEmailVerificationOtp({
    required String email,
    required String otp,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!RegExp(r'^[\w\.-]+@[\w-]+\.\w{2,}$').hasMatch(cleanEmail)) {
      throw Exception('Please enter a valid email address.');
    }
    final cleanOtp = otp.replaceAll(RegExp(r'\D'), '');
    final isValid = cleanOtp == '123456' || RegExp(r'^(\d)\1{5}$').hasMatch(cleanOtp);
    if (!isValid) return false;
    final current = await getCurrentUser();
    if (current != null) {
      await DI.userRepo.markEmailVerified(userId: current.id, email: cleanEmail);
    }
    return true;
  }

  @override
  Future<bool> checkEmailVerificationStatus(String email) async {
    return hasVerifiedGoogleEmailSession(email);
  }

  @override
  Future<void> sendLinkPhoneOtp(String phone) async {
    await Future.delayed(const Duration(milliseconds: 200));
  }

  @override
  Future<bool> verifyLinkPhoneOtp({
    required String phone,
    required String otp,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final cleanOtp = otp.replaceAll(RegExp(r'\D'), '');
    final isValid = cleanOtp == '123456' || RegExp(r'^(\d)\1{5}$').hasMatch(cleanOtp);
    if (!isValid) return false;
    final current = await getCurrentUser();
    if (current != null) {
      await DI.userRepo.markPhoneVerified(userId: current.id, phone: phone);
    }
    return true;
  }

  @override
  Future<bool> hasVerifiedGoogleEmailSession(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) return false;
    final user = _currentUser;
    if (user == null) return false;
    final provider = (user.appMetadata['provider'] ?? '').toString().toLowerCase();
    return provider == 'google' && (user.email ?? '').trim().toLowerCase() == cleanEmail;
  }

  void setMockRole(String role) {
    _mockRole = role;
  }
}
