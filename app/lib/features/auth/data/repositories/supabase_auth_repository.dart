import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/models/identity_verification_models.dart';
import '../../../../core/repositories/i_auth_repository.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/services/android_native_auth_service.dart';
import '../../../../core/services/firebase_phone_auth_service.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../core/utils/uuid_util.dart';

class SupabaseAuthRepository implements IAuthRepository {
  final SupabaseClient _client;
  User? _cachedBridgeUser;
  String? _cachedBridgePhone;
  User? _cachedGoogleBridgeUser;
  String? _cachedGoogleSbUid;
  String? _cachedGoogleEmail;

  SupabaseAuthRepository(this._client);

  @override
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  void _clearCachedBridges() {
    _cachedBridgeUser = null;
    _cachedBridgePhone = null;
    _cachedGoogleBridgeUser = null;
    _cachedGoogleSbUid = null;
    _cachedGoogleEmail = null;
  }

  void _clearLocalSessionKeys() {
    for (final k in const [
      'active_session_phone',
      'active_session_role',
      'active_session_email',
      'active_session_method',
      'active_user_id',
      'active_customer_id',
      'active_worker_id',
      'customer_user_id',
      'worker_user_id',
      'pending_google_auth_role',
      'pending_google_link_user_id',
      'pending_google_link_phone',
    ]) {
      LocalStorageService.remove(k);
    }
  }

  User _buildBridgeUser({
    required String effectiveId,
    required String phone,
    String? role,
    String? fullName,
    String? email,
    String provider = 'phone',
  }) {
    final cleanRole = role?.trim().toUpperCase();
    final cleanName = fullName?.trim();
    final cleanEmail = email?.trim();
    return User(
      id: effectiveId,
      appMetadata: {
        'provider': provider,
        if (cleanRole != null && cleanRole.isNotEmpty) 'role': cleanRole,
      },
      userMetadata: {
        'phone': phone,
        if (cleanRole != null && cleanRole.isNotEmpty) 'role': cleanRole,
        if (cleanName != null && cleanName.isNotEmpty) 'full_name': cleanName,
        if (cleanName != null && cleanName.isNotEmpty) 'name': cleanName,
        if (cleanEmail != null && cleanEmail.isNotEmpty) 'email': cleanEmail,
      },
      aud: 'authenticated',
      email: (cleanEmail != null && cleanEmail.isNotEmpty) ? cleanEmail : null,
      phone: phone,
      createdAt: DateTime.now().toIso8601String(),
    );
  }

  Future<User> _resolveAuthoritativeOAuthUser(User sbUser) async {
    final cleanEmail = (sbUser.email ?? '').trim().toLowerCase();
    if (cleanEmail.isEmpty || _isSyntheticInternalEmail(cleanEmail)) {
      return sbUser;
    }
    final pendingLinkId =
        (LocalStorageService.getString('pending_google_link_user_id') ?? '').trim();
    if (pendingLinkId.isNotEmpty) {
      return sbUser;
    }
    if (_cachedGoogleBridgeUser != null &&
        _cachedGoogleSbUid == sbUser.id &&
        _cachedGoogleEmail == cleanEmail) {
      return _cachedGoogleBridgeUser!;
    }

    try {
      final authoritativeRow = await DI.userRepo.findUserByEmail(cleanEmail);
      final authRowId = authoritativeRow?['id']?.toString().trim();
      if (authoritativeRow != null && authRowId != null && authRowId.isNotEmpty) {
        if (authRowId == sbUser.id) {
          _cachedGoogleBridgeUser = sbUser;
          _cachedGoogleSbUid = sbUser.id;
          _cachedGoogleEmail = cleanEmail;
          return sbUser;
        }
        final rawProvider =
            (sbUser.appMetadata['provider']?.toString() ?? '').trim().toLowerCase();
        final bridged = _buildBridgeUser(
          effectiveId: authRowId,
          phone: authoritativeRow['phone']?.toString() ?? (sbUser.phone ?? ''),
          role: authoritativeRow['role']?.toString(),
          fullName: authoritativeRow['full_name']?.toString(),
          email: authoritativeRow['email']?.toString() ?? cleanEmail,
          provider: rawProvider.isNotEmpty ? rawProvider : 'google',
        );
        _cachedGoogleBridgeUser = bridged;
        _cachedGoogleSbUid = sbUser.id;
        _cachedGoogleEmail = cleanEmail;
        return bridged;
      }
    } catch (_) {}

    return sbUser;
  }

  bool _doesSupabaseUserMatchPhone(User? sbUser, String cleanPhone) {
    if (sbUser == null || cleanPhone.isEmpty) return false;
    final sbClean = PhoneNumberUtil.cleanIndianPhone(sbUser.phone ?? '');
    if (sbClean.isNotEmpty && sbClean == cleanPhone) return true;
    final sbEmail = (sbUser.email ?? '').toLowerCase();
    return sbEmail == 'phone_91$cleanPhone@shramsetu.internal' ||
        sbEmail == 'phone_$cleanPhone@shramsetu.internal';
  }

  @override
  Future<User?> getCurrentUser() async {
    final sbUser = _client.auth.currentUser;
    final sessionMethod = (LocalStorageService.getString('active_session_method') ?? '').trim().toLowerCase();
    final hasOAuthReturnSignal =
        (LocalStorageService.getString('pending_google_auth_role')?.isNotEmpty ?? false) ||
        (LocalStorageService.getString('pending_google_link_user_id')?.isNotEmpty ?? false) ||
        Uri.base.queryParameters.containsKey('auth_role') ||
        Uri.base.queryParameters.containsKey('code');

    if ((hasOAuthReturnSignal || sessionMethod == 'google') &&
        sbUser != null &&
        !_isSyntheticInternalEmail(sbUser.email)) {
      return await _resolveAuthoritativeOAuthUser(sbUser);
    }

    if (AppConfig.isFirebaseOtpEnabled && FirebasePhoneAuthService.instance.isAvailable) {
      try {
        var fbUser = FirebasePhoneAuthService.instance.auth.currentUser;
        if (fbUser == null &&
            (LocalStorageService.getString('active_user_id')?.isNotEmpty ?? false)) {
          fbUser = await FirebasePhoneAuthService.instance.getOrWaitForCurrentUser();
        }
        if (fbUser != null) {
          final phone = fbUser.phoneNumber ?? FirebasePhoneAuthService.instance.activePhoneNumber ?? '';
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);

          // Resolve authoritative account from public.users strictly matching this phone BEFORE trusting synthetic bridge sbUser.id!
          Map<String, dynamic>? authoritativeRow;
          if (clean.isNotEmpty) {
            try {
              authoritativeRow = await DI.userRepo.findUserByPhone(clean);
            } catch (_) {}
          }
          final authoritativeId = authoritativeRow?['id']?.toString();

          // Only return sbUser directly when no other authoritative public.users row exists for this phone
          if (sbUser != null &&
              clean.isNotEmpty &&
              _doesSupabaseUserMatchPhone(sbUser, clean) &&
              (authoritativeId == null || authoritativeId.isEmpty || authoritativeId == sbUser.id)) {
            return sbUser;
          }

          if (_cachedBridgeUser != null &&
              _cachedBridgePhone == phone &&
              (authoritativeId == null || _cachedBridgeUser!.id == authoritativeId)) {
            return _cachedBridgeUser;
          }

          String effectiveId = authoritativeId ??
              LocalStorageService.getString('active_user_id') ??
              UuidUtil.toDeterministicUuid(
                clean.isNotEmpty ? 'phone_$clean' : fbUser.uid,
              );
          String? resolvedRole =
              authoritativeRow?['role']?.toString().trim().toUpperCase() ??
              LocalStorageService.getString('active_session_role');
          String? resolvedName = (authoritativeRow?['full_name'] as String?)?.trim();
          String? resolvedEmail = (authoritativeRow?['email'] as String?)?.trim() ??
              LocalStorageService.getString('active_session_email');

          // Fallback to local persistent cache strictly keyed by THIS clean phone number
          if (clean.isNotEmpty &&
              (resolvedName == null || resolvedName.isEmpty || resolvedName.startsWith('User '))) {
            final cachedJson = LocalStorageService.getString('customer_profile_$clean');
            if (cachedJson != null && cachedJson.isNotEmpty) {
              try {
                final map = jsonDecode(cachedJson) as Map<String, dynamic>;
                final cName = (map['full_name'] as String?)?.trim();
                if (cName != null && cName.isNotEmpty && !cName.startsWith('User ')) {
                  resolvedName = cName;
                }
                resolvedEmail ??= (map['email'] as String?)?.trim();
                if (authoritativeId == null &&
                    map['id'] != null &&
                    UuidUtil.isValidUuid(map['id'].toString())) {
                  effectiveId = map['id'].toString();
                }
              } catch (_) {}
            }
          }

          final bridgeUser = _buildBridgeUser(
            effectiveId: effectiveId,
            phone: phone,
            role: resolvedRole,
            fullName: resolvedName,
            email: resolvedEmail,
          );
          _cachedBridgeUser = bridgeUser;
          _cachedBridgePhone = phone;
          return bridgeUser;
        }
      } catch (e) {
        debugPrint('[AuthRepo] Firebase getCurrentUser bridge note: $e');
      }
    }

    if (sbUser != null) {
      if (!_isSyntheticInternalEmail(sbUser.email)) {
        return await _resolveAuthoritativeOAuthUser(sbUser);
      }
      return sbUser;
    }

    // Fallback: restore saved Customer/Worker session across web page refresh when
    // Firebase IndexedDB hydration has not restored fbUser yet (never restores ADMIN without JWT).
    final savedId = (LocalStorageService.getString('active_user_id') ?? '').trim();
    final savedPhone = PhoneNumberUtil.cleanIndianPhone(
      LocalStorageService.getString('active_session_phone') ?? '',
    );
    final savedRole =
        (LocalStorageService.getString('active_session_role') ?? '').trim().toUpperCase();
    final isNonAdminSavedSession =
        savedId.isNotEmpty &&
        (savedRole == 'CUSTOMER' || savedRole == 'WORKER' || savedPhone.length == 10);

    if (isNonAdminSavedSession) {
      if (_cachedBridgeUser != null && _cachedBridgeUser!.id == savedId) {
        return _cachedBridgeUser;
      }
      String effectiveId = savedId;
      String? resolvedRole = savedRole.isNotEmpty ? savedRole : null;
      String? resolvedName;
      String? resolvedEmail = LocalStorageService.getString('active_session_email');
      String resolvedPhone = savedPhone;

      try {
        final userRow = await _client
            .from('users')
            .select('id, role, full_name, email, phone')
            .eq('id', savedId)
            .maybeSingle();
        if (userRow != null && userRow['id'] != null) {
          effectiveId = userRow['id'].toString();
          resolvedRole = userRow['role']?.toString().trim().toUpperCase() ?? resolvedRole;
          resolvedName = userRow['full_name']?.toString().trim();
          resolvedEmail = userRow['email']?.toString().trim() ?? resolvedEmail;
          resolvedPhone = userRow['phone']?.toString().trim() ?? resolvedPhone;
        }
      } catch (_) {}

      final effectiveRole = resolvedRole?.toUpperCase();
      if (effectiveRole == 'CUSTOMER' || effectiveRole == 'WORKER') {
        final bridgeUser = _buildBridgeUser(
          effectiveId: effectiveId,
          phone: resolvedPhone,
          role: effectiveRole,
          fullName: resolvedName,
          email: resolvedEmail,
        );
        _cachedBridgeUser = bridgeUser;
        _cachedBridgePhone = resolvedPhone;
        return bridgeUser;
      }
    }

    return null;
  }

  @override
  Future<String?> getUserRole() async {
    final user = await getCurrentUser();
    if (user == null) return null;

    // 1. Authoritative check in public.users table by user.id
    try {
      final data = await _client
          .from('users')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      if (data != null && data['role'] != null) {
        final dbRole = data['role'].toString().trim().toUpperCase();
        if (dbRole.isNotEmpty) return dbRole;
      }
    } catch (_) {}

    // 2. Authoritative check in public.users table by phone number (all Indian phone formats)
    if (user.phone != null && user.phone!.isNotEmpty) {
      try {
        final clean = PhoneNumberUtil.cleanIndianPhone(user.phone!);
        if (clean.isNotEmpty) {
          final data = await _client
              .from('users')
              .select('role')
              .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
              .maybeSingle();
          if (data != null && data['role'] != null) {
            final dbRole = data['role'].toString().trim().toUpperCase();
            if (dbRole.isNotEmpty) return dbRole;
          }
        }
      } catch (_) {}
    }

    // 3. Auth session metadata fallback
    final metaRole = (user.appMetadata['role'] ?? user.userMetadata?['role'])?.toString().toUpperCase();
    if (metaRole != null && metaRole.isNotEmpty) {
      return metaRole;
    }

    // 4. Known admin email fallback
    final email = user.email?.toLowerCase() ?? '';
    if (email == 'admin@shramsetu.in' || email.contains('admin@')) {
      return 'ADMIN';
    }

    return null;
  }

  String _normalizePhone(String phone) {
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);
    if (clean.length == 10) return '+91$clean';
    return phone.startsWith('+') ? phone : '+$phone';
  }

  @override
  Future<void> sendOtp(String phone) async {
    final formattedPhone = _normalizePhone(phone);
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);
    _cachedBridgeUser = null;
    _cachedBridgePhone = null;
    _clearLocalSessionKeys();

    // Clear any stale prior session before authenticating a different phone number
    final existingSb = _client.auth.currentUser;
    if (existingSb != null && !_doesSupabaseUserMatchPhone(existingSb, clean)) {
      try {
        await _client.auth.signOut();
      } catch (_) {}
    }

    if (AppConfig.isFirebaseOtpEnabled && FirebasePhoneAuthService.instance.isAvailable) {
      debugPrint('[AuthRepo] Sending SMS OTP via Firebase Phone Auth for $formattedPhone...');
      await FirebasePhoneAuthService.instance.sendOtp(formattedPhone);
    } else {
      debugPrint('[AuthRepo] Sending SMS OTP via Supabase Auth for $formattedPhone...');
      await _client.auth.signInWithOtp(phone: formattedPhone);
    }
  }

  @override
  Future<bool> verifyOtp(String phone, String otp) async {
    final formattedPhone = _normalizePhone(phone);
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);

    if (AppConfig.isFirebaseOtpEnabled && FirebasePhoneAuthService.instance.isAvailable) {
      debugPrint('[AuthRepo] Verifying OTP via Firebase Phone Auth...');
      _clearCachedBridges();
      _clearLocalSessionKeys();

      final existingSb = _client.auth.currentUser;
      if (existingSb != null && !_doesSupabaseUserMatchPhone(existingSb, clean)) {
        try {
          await _client.auth.signOut();
        } catch (_) {}
      }

      final fbResult = await FirebasePhoneAuthService.instance.verifyOtp(formattedPhone, otp);
      if (!fbResult.isSuccess) {
        throw Exception(fbResult.errorMessage ?? 'Invalid OTP code.');
      }

      // Sync verified phone with Supabase backend without inheriting a different account's session
      LocalStorageService.setString('active_session_method', 'phone');
      LocalStorageService.setString('active_session_phone', clean);
      try {
        await _syncFirebaseUserWithSupabase(formattedPhone, fbResult.uid);
      } catch (e) {
        debugPrint('[AuthRepo] Supabase bridge sync note: $e');
      }

      return true;
    }

    try {
      final response = await _client.auth.verifyOTP(
        phone: formattedPhone,
        token: otp,
        type: OtpType.sms,
      );
      if (response.session != null || response.user != null || _client.auth.currentUser != null) {
        final uid = response.session?.user.id ?? response.user?.id ?? _client.auth.currentUser?.id;
        if (uid != null) {
          try {
            await DI.notificationService.registerDeviceToken(userId: uid);
            await LifecycleNotificationService.instance.startRealtimePhoneNotificationListener(uid);
          } catch (_) {}
        }
        return true;
      }
    } catch (e) {
      debugPrint('[AuthRepo] Supabase verifyOTP note: $e');
      rethrow;
    }

    return false;
  }

  /// Establishes or syncs an authenticated Supabase user session after Firebase verifies the phone OTP.
  /// Ensures full compatibility with Supabase Row Level Security (RLS) and public.users profile records.
  Future<bool> _syncFirebaseUserWithSupabase(String formattedPhone, String? firebaseUid) async {
    final cleanDigits = formattedPhone.replaceAll(RegExp(r'\D'), '');
    final clean10 = PhoneNumberUtil.cleanIndianPhone(formattedPhone);
    final authEmail = 'phone_$cleanDigits@shramsetu.internal';
    final authPassword = 'ShramSetu_PhoneAuth_${cleanDigits}_SecureSalt';

    final existingSb = _client.auth.currentUser;
    if (existingSb != null && !_doesSupabaseUserMatchPhone(existingSb, clean10)) {
      try {
        await _client.auth.signOut();
      } catch (_) {}
    }

    try {
      // 1. Try signing in with existing bridge user account
      final res = await _client.auth.signInWithPassword(
        email: authEmail,
        password: authPassword,
      );
      if (res.session != null) {
        try {
          await DI.notificationService.registerDeviceToken(userId: res.session!.user.id);
          await LifecycleNotificationService.instance
              .startRealtimePhoneNotificationListener(res.session!.user.id);
        } catch (_) {}
        return true;
      }
    } catch (_) {
      // 2. First-time login: create isolated Supabase account for this phone number
      try {
        final signUpRes = await _client.auth.signUp(
          email: authEmail,
          password: authPassword,
          data: {
            'phone': formattedPhone,
            'firebase_uid': firebaseUid ?? '',
            'auth_method': 'FIREBASE_PHONE_OTP',
          },
        );
        final uid = signUpRes.session?.user.id ?? signUpRes.user?.id;
        if (uid != null && _client.auth.currentUser?.id == uid) {
          try {
            await DI.notificationService.registerDeviceToken(userId: uid);
            await LifecycleNotificationService.instance.startRealtimePhoneNotificationListener(uid);
          } catch (_) {}
          return true;
        }
      } catch (e) {
        debugPrint('[AuthRepo] Supabase bridge signUp note: $e');
      }
    }

    return false;
  }

  @override
  Future<bool> login(String email, String password) async {
    _clearCachedBridges();
    final res = await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    DI.federationScopeService?.clearCache();
    if (res.session != null) {
      try {
        await DI.notificationService.registerDeviceToken(userId: res.session!.user.id);
        await LifecycleNotificationService.instance
            .startRealtimePhoneNotificationListener(res.session!.user.id);
      } catch (_) {}
    }
    return true;
  }

  @override
  Future<bool> signInWithGoogle({required String role, String? loginHint}) async {
    try {
      final normalizedRole = role.toUpperCase();
      final isFreshLoginSignIn =
          (LocalStorageService.getString('pending_google_link_user_id') ?? '').trim().isEmpty;
      if (isFreshLoginSignIn) {
        // Clear any lingering prior phone/user session so logging in with Google
        // ONLY signs into the Google email's account — never bleeding another session.
        _clearCachedBridges();
        _clearLocalSessionKeys();
        try {
          await FirebasePhoneAuthService.instance.signOut();
        } catch (_) {}
      }
      LocalStorageService.setString('pending_google_auth_role', normalizedRole);
      LocalStorageService.setString('active_session_method', 'google');

      var cleanHint = (loginHint ?? '').trim();
      if (!kIsWeb && cleanHint.isEmpty && defaultTargetPlatform == TargetPlatform.android) {
        final pick = await AndroidNativeAuthService.pickGoogleAccount();
        if (pick.cancelled) {
          return false;
        }
        if (pick.email != null && pick.email!.isNotEmpty) {
          cleanHint = pick.email!;
        }
      }

      if (kIsWeb) {
        LocalStorageService.setString(
          'shramsetu_web_oauth_origin_ts',
          DateTime.now().millisecondsSinceEpoch.toString(),
        );
      }

      final webBasePath = Uri.base.path.startsWith('/ShramSetu') ? '/ShramSetu' : '';
      final redirectUrl = kIsWeb
          ? '${Uri.base.origin}$webBasePath/?auth_role=$normalizedRole'
          : 'io.supabase.shramsetu://login-callback';
      final queryParams = <String, String>{
        'prompt': 'select_account',
        if (cleanHint.isNotEmpty) 'login_hint': cleanHint,
      };
      final authUrlRes = await _client.auth.getOAuthSignInUrl(
        provider: OAuthProvider.google,
        redirectTo: redirectUrl,
        queryParams: queryParams,
      );

      // Preflight check: prevent browser redirecting to a raw 400 error page if provider is disabled in Supabase
      try {
        final preflight = await http.get(
          Uri.parse(authUrlRes.url),
          headers: _client.headers,
        );
        if (preflight.statusCode == 400 && preflight.body.contains('provider is not enabled')) {
          final callbackUrl = '${authUrlRes.url.split('/auth/v1/').first}/auth/v1/callback';
          throw Exception(
            'Google Sign-In is not enabled in your Supabase backend yet.\n\n'
            'To enable Google Sign-In in Supabase:\n'
            '1. Open Supabase Dashboard > Authentication > Providers > Google\n'
            '2. Turn ON "Enable Sign in with Google"\n'
            '3. Fill in your Google Client ID & Client Secret\n'
            '4. In Google Cloud Console, add callback URL:\n'
            '   $callbackUrl',
          );
        }
      } catch (e) {
        if (e.toString().contains('Google Sign-In is not enabled')) {
          rethrow;
        }
      }

      bool launched;
      if (kIsWeb) {
        launched = await launchUrl(
          Uri.parse(authUrlRes.url),
          webOnlyWindowName: '_self',
        );
      } else {
        // Prefer In-App Custom Tabs overlay so the Google account chooser stays attached
        // to ShramSetu and deep-links straight back via io.supabase.shramsetu://login-callback.
        launched = await launchUrl(
          Uri.parse(authUrlRes.url),
          mode: LaunchMode.inAppBrowserView,
        );
        if (!launched) {
          launched = await launchUrl(
            Uri.parse(authUrlRes.url),
            mode: LaunchMode.externalApplication,
          );
        }
      }
      DI.federationScopeService?.clearCache();
      return launched;
    } catch (e) {
      debugPrint('[AuthRepo] Supabase signInWithGoogle note: $e');
      rethrow;
    }
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    await _client.auth.updateUser(
      UserAttributes(
        password: newPassword,
        data: {'requires_password_change': false},
      ),
    );
    final user = _client.auth.currentUser;
    if (user != null) {
      try {
        await _client.from('users').update({
          'requires_password_change': false,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', user.id);
      } catch (_) {}
    }
  }

  @override
  Future<void> logout() async {
    _clearCachedBridges();
    _clearLocalSessionKeys();
    DI.federationScopeService?.clearCache();
    try {
      await DI.notificationService.deactivateCurrentToken();
    } catch (_) {}
    await FirebasePhoneAuthService.instance.signOut();
    await _client.auth.signOut();
  }

  bool _isSyntheticInternalEmail(String? email) {
    final clean = (email ?? '').trim().toLowerCase();
    return clean.isEmpty || clean.endsWith('@shramsetu.internal');
  }

  @override
  Future<bool> hasVerifiedGoogleEmailSession(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) return false;
    final candidates = [
      _client.auth.currentUser,
      await getCurrentUser(),
    ];
    for (final user in candidates) {
      if (user == null || _isSyntheticInternalEmail(user.email)) continue;
      final provider = (user.appMetadata['provider'] ?? '').toString().toLowerCase();
      final providers = (user.appMetadata['providers'] is List)
          ? (user.appMetadata['providers'] as List).map((e) => e.toString().toLowerCase()).toSet()
          : <String>{};
      final isGoogle = provider == 'google' || providers.contains('google');
      final isConfirmed = user.emailConfirmedAt != null || isGoogle;
      if (isConfirmed && (user.email ?? '').trim().toLowerCase() == cleanEmail) {
        return true;
      }
    }
    return false;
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
        provider: 'google',
        message: 'Email $cleanEmail is already verified via your Google Account.',
      );
    }

    final anonKey = AppConfig.resolvedSupabaseAnonKey;
    final activeId = LocalStorageService.getString('active_user_id') ?? (await getCurrentUser())?.id;

    // Never re-send Brevo/OTP email if this account has already verified this exact email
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

    // 1. Primary Brevo / Free OTP Edge Function (sends 6-digit OTP — never a magic link or Firebase)
    try {
      final edgeRes = await http.post(
        Uri.parse('${AppConfig.resolvedSupabaseUrl}/functions/v1/send-email-otp'),
        headers: {
          'apikey': anonKey,
          'Authorization': 'Bearer $anonKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'email': cleanEmail,
          if (activeId != null && activeId.isNotEmpty) 'userId': activeId,
        }),
      );
      if (edgeRes.statusCode >= 200 && edgeRes.statusCode < 300) {
        final decoded = jsonDecode(edgeRes.body);
        if (decoded is Map && decoded['sent'] == true) {
          return EmailOtpDispatchResult(
            sent: true,
            provider: decoded['provider']?.toString() ?? 'edge',
            message: decoded['message']?.toString() ??
                'Verification OTP sent to $cleanEmail. Check your inbox and spam folder.',
          );
        }
      } else if (edgeRes.statusCode != 404) {
        // Surface explicit Brevo / Edge configuration errors cleanly instead of silently masking them
        try {
          final decoded = jsonDecode(edgeRes.body);
          if (decoded is Map && decoded['configured'] == true) {
            if (decoded['rateLimited'] == true) {
              return EmailOtpDispatchResult(
                sent: false,
                rateLimited: true,
                message: decoded['error']?.toString() ??
                    'Too many OTP attempts for this email. Please wait a few minutes or verify with Google.',
              );
            }
            if (decoded['error'] != null) {
              throw Exception(decoded['error'].toString());
            }
          }
        } catch (innerErr) {
          if (innerErr.toString().contains('Brevo') ||
              innerErr.toString().contains('OTP') ||
              innerErr.toString().contains('Apps Script') ||
              innerErr.toString().contains('Resend')) {
            rethrow;
          }
        }
      }
    } catch (e) {
      if (e.toString().contains('Brevo') ||
          e.toString().contains('Apps Script') ||
          e.toString().contains('Resend')) {
        rethrow;
      }
      debugPrint('[AuthRepo] send-email-otp Edge fallback note: $e');
    }

    // 2. Supabase Auth OTP (routes via Custom Brevo SMTP configured in Supabase Dashboard)
    final url = '${AppConfig.resolvedSupabaseUrl}/auth/v1/otp';
    final response = await http.post(
      Uri.parse(url),
      headers: {
        'apikey': anonKey,
        'Authorization': 'Bearer $anonKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'email': cleanEmail,
        'create_user': true,
      }),
    );

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return EmailOtpDispatchResult(
        sent: true,
        alreadyVerified: false,
        provider: 'supabase',
        message: 'Verification OTP sent to $cleanEmail. Check your inbox and spam folder.',
      );
    }

    String errMsg = 'Could not send email verification code (${response.statusCode}).';
    String errorCode = '';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        errorCode = (decoded['error_code'] ?? decoded['code'] ?? '').toString().toLowerCase();
        errMsg = (decoded['msg'] ?? decoded['error_description'] ?? decoded['message'] ?? errMsg).toString();
      }
    } catch (_) {}

    final lowerErr = errMsg.toLowerCase();
    final isRateLimited = response.statusCode == 429 ||
        errorCode.contains('rate_limit') ||
        lowerErr.contains('rate limit');
    final isSmtpFailure = response.statusCode >= 500 ||
        lowerErr.contains('magic link') ||
        lowerErr.contains('confirmation email') ||
        lowerErr.contains('smtp');

    if (isRateLimited) {
      return const EmailOtpDispatchResult(
        sent: false,
        rateLimited: true,
        message:
            'Supabase email rate limit reached. Increase Rate Limits in Supabase or verify instantly with Google below.',
      );
    }

    if (isSmtpFailure) {
      throw Exception(
        'Brevo SMTP error ($errMsg). Check Supabase SMTP Login (use @smtp-brevo.com, not Gmail), SMTP Key (xsmtpsib-..., not xkeysib- API key), Port 587 & verified Sender Email — or deploy send-email-otp Edge Function.',
      );
    }

    throw Exception(errMsg);
  }

  @override
  Future<bool> checkEmailVerificationStatus(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty) return false;
    final current = await getCurrentUser();
    final activeId = LocalStorageService.getString('active_user_id') ?? current?.id;

    if (await hasVerifiedGoogleEmailSession(cleanEmail) ||
        await FirebasePhoneAuthService.instance.isEmailVerifiedViaFirebase(cleanEmail)) {
      if (activeId != null && activeId.isNotEmpty) {
        await DI.userRepo.markEmailVerified(userId: activeId, email: cleanEmail);
      }
      return true;
    }
    return false;
  }

  @override
  Future<bool> verifyEmailVerificationOtp({
    required String email,
    required String otp,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanOtp = otp.trim();
    if (cleanEmail.isEmpty || cleanOtp.length < 6) {
      return false;
    }

    final anonKey = AppConfig.resolvedSupabaseAnonKey;
    final current = await getCurrentUser();
    final activeId = LocalStorageService.getString('active_user_id') ?? current?.id;

    // 1. Check custom Edge Function OTP first
    try {
      final edgeRes = await http.post(
        Uri.parse('${AppConfig.resolvedSupabaseUrl}/functions/v1/verify-email-otp'),
        headers: {
          'apikey': anonKey,
          'Authorization': 'Bearer $anonKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'email': cleanEmail,
          'otp': cleanOtp,
          if (activeId != null && activeId.isNotEmpty) 'userId': activeId,
        }),
      );
      if (edgeRes.statusCode >= 200 && edgeRes.statusCode < 300) {
        final decoded = jsonDecode(edgeRes.body);
        if (decoded is Map && decoded['verified'] == true) {
          if (activeId != null && activeId.isNotEmpty) {
            await DI.userRepo.markEmailVerified(userId: activeId, email: cleanEmail);
          }
          return true;
        }
      }
    } catch (_) {}

    // 2. Supabase Auth OTP verify fallback
    final url = '${AppConfig.resolvedSupabaseUrl}/auth/v1/verify';

    for (final otpType in const ['email', 'magiclink', 'signup', 'email_change']) {
      try {
        final response = await http.post(
          Uri.parse(url),
          headers: {
            'apikey': anonKey,
            'Authorization': 'Bearer $anonKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'email': cleanEmail,
            'token': cleanOtp,
            'type': otpType,
          }),
        );
        if (response.statusCode >= 200 && response.statusCode < 300) {
          String? verifiedStubUserId;
          try {
            final decoded = jsonDecode(response.body);
            if (decoded is Map && decoded['user'] is Map) {
              verifiedStubUserId = decoded['user']['id']?.toString();
            }
          } catch (_) {}

          if (activeId != null && activeId.isNotEmpty) {
            if (verifiedStubUserId != null &&
                verifiedStubUserId.isNotEmpty &&
                verifiedStubUserId != activeId) {
              try {
                await DI.userRepo.releaseUnclaimedEmailStub(
                  stubUserId: verifiedStubUserId,
                  targetUserId: activeId,
                  email: cleanEmail,
                );
              } catch (_) {}
            }
            await DI.userRepo.markEmailVerified(
              userId: activeId,
              email: cleanEmail,
            );
          }
          return true;
        }
      } catch (_) {}
    }

    return false;
  }

  @override
  Future<void> sendLinkPhoneOtp(String phone) async {
    final formattedPhone = _normalizePhone(phone);
    if (AppConfig.isFirebaseOtpEnabled && FirebasePhoneAuthService.instance.isAvailable) {
      await FirebasePhoneAuthService.instance.sendOtp(formattedPhone);
      return;
    }

    final url = '${AppConfig.resolvedSupabaseUrl}/auth/v1/otp';
    final anonKey = AppConfig.resolvedSupabaseAnonKey;
    final res = await http.post(
      Uri.parse(url),
      headers: {
        'apikey': anonKey,
        'Authorization': 'Bearer $anonKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'phone': formattedPhone,
        'create_user': true,
      }),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Failed to send mobile OTP (${res.statusCode}).');
    }
  }

  @override
  Future<bool> verifyLinkPhoneOtp({
    required String phone,
    required String otp,
  }) async {
    final formattedPhone = _normalizePhone(phone);
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone);

    if (AppConfig.isFirebaseOtpEnabled && FirebasePhoneAuthService.instance.isAvailable) {
      final fbResult = await FirebasePhoneAuthService.instance.verifyOtp(formattedPhone, otp);
      if (!fbResult.isSuccess) {
        throw Exception(fbResult.errorMessage ?? 'Invalid OTP code.');
      }

      // If primary session is a Google/Email Supabase user, sign out transient Firebase
      // handle cleanly so Firebase bridge never shadows the primary Google email session.
      final sbUser = _client.auth.currentUser;
      if (sbUser != null && !_isSyntheticInternalEmail(sbUser.email)) {
        try {
          await FirebasePhoneAuthService.instance.signOut();
        } catch (_) {}
      }

      final activeId = LocalStorageService.getString('active_user_id') ?? sbUser?.id;
      if (activeId != null && activeId.isNotEmpty) {
        await DI.userRepo.markPhoneVerified(
          userId: activeId,
          phone: cleanPhone.isNotEmpty ? cleanPhone : formattedPhone,
        );
      }
      return true;
    }

    final url = '${AppConfig.resolvedSupabaseUrl}/auth/v1/verify';
    final anonKey = AppConfig.resolvedSupabaseAnonKey;
    final res = await http.post(
      Uri.parse(url),
      headers: {
        'apikey': anonKey,
        'Authorization': 'Bearer $anonKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'phone': formattedPhone,
        'token': otp.trim(),
        'type': 'sms',
      }),
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      final activeId = LocalStorageService.getString('active_user_id') ?? _client.auth.currentUser?.id;
      if (activeId != null && activeId.isNotEmpty) {
        await DI.userRepo.markPhoneVerified(
          userId: activeId,
          phone: cleanPhone.isNotEmpty ? cleanPhone : formattedPhone,
        );
      }
      return true;
    }
    return false;
  }
}
