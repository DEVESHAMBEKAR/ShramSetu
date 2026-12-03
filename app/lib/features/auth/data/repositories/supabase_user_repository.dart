import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/repositories/i_user_repository.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/models/identity_verification_models.dart';
import '../../../../features/customer/data/models/customer_profile.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../core/utils/uuid_util.dart';
import '../../../../core/services/firebase_phone_auth_service.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/local_storage_service.dart';

class SupabaseUserRepository implements IUserRepository {
  final SupabaseClient _client;

  SupabaseUserRepository(this._client);

  void _cacheCustomerProfile(CustomerProfile profile) {
    try {
      final jsonStr = jsonEncode(profile.toMap());
      if (profile.id.isNotEmpty) {
        LocalStorageService.setString('customer_profile_${profile.id}', jsonStr);
      }
      final clean = PhoneNumberUtil.cleanIndianPhone(profile.phone);
      if (clean.isNotEmpty) {
        LocalStorageService.setString('customer_profile_$clean', jsonStr);
        if (profile.isComplete) {
          LocalStorageService.setBool('customer_is_complete_$clean', true);
        }
      }
      if (profile.isComplete && profile.id.isNotEmpty) {
        LocalStorageService.setBool('customer_is_complete_${profile.id}', true);
      }
    } catch (_) {}
  }

  bool _isSyntheticBridgeEmail(String? email) {
    if (email == null || email.trim().isEmpty) return true;
    return email.trim().toLowerCase().endsWith('@shramsetu.internal');
  }

  CustomerProfile? _getCachedCustomerProfile(String? id, [String? phone]) {
    try {
      String? jsonStr;
      if (id != null && id.isNotEmpty) {
        jsonStr = LocalStorageService.getString('customer_profile_$id');
      }
      if (jsonStr == null && phone != null && phone.isNotEmpty) {
        final clean = PhoneNumberUtil.cleanIndianPhone(phone);
        if (clean.isNotEmpty) {
          jsonStr = LocalStorageService.getString('customer_profile_$clean');
        }
      }
      if (jsonStr == null && (id == null || id.isEmpty) && (phone == null || phone.isEmpty)) {
        final activePhone = _getActiveUserPhone();
        if (activePhone != null && activePhone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(activePhone);
          if (clean.isNotEmpty) {
            jsonStr = LocalStorageService.getString('customer_profile_$clean');
          }
        }
      }
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final map = jsonDecode(jsonStr) as Map<String, dynamic>;
        return CustomerProfile.fromMap(map);
      }
    } catch (_) {}
    return null;
  }

  void _cacheCustomerAddress(String userId, String? phone, CustomerAddress address) {
    try {
      final jsonStr = jsonEncode(address.toMap());
      if (userId.isNotEmpty) {
        LocalStorageService.setString('customer_address_$userId', jsonStr);
      }
      if (phone != null && phone.isNotEmpty) {
        final clean = PhoneNumberUtil.cleanIndianPhone(phone);
        if (clean.isNotEmpty) {
          LocalStorageService.setString('customer_address_$clean', jsonStr);
        }
      }
    } catch (_) {}
  }

  CustomerAddress? _getCachedCustomerAddress(String? userId, [String? phone]) {
    try {
      String? jsonStr;
      if (userId != null && userId.isNotEmpty) {
        jsonStr = LocalStorageService.getString('customer_address_$userId');
      }
      if (jsonStr == null && phone != null && phone.isNotEmpty) {
        final clean = PhoneNumberUtil.cleanIndianPhone(phone);
        if (clean.isNotEmpty) {
          jsonStr = LocalStorageService.getString('customer_address_$clean');
        }
      }
      if (jsonStr == null && (userId == null || userId.isEmpty) && (phone == null || phone.isEmpty)) {
        final activePhone = _getActiveUserPhone();
        if (activePhone != null && activePhone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(activePhone);
          if (clean.isNotEmpty) {
            jsonStr = LocalStorageService.getString('customer_address_$clean');
          }
        }
      }
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final map = jsonDecode(jsonStr) as Map<String, dynamic>;
        return CustomerAddress.fromMap(map);
      }
    } catch (_) {}
    return null;
  }

  String? _getActiveUserPhone() {
    final sessionPhone = LocalStorageService.getString('active_session_phone');
    if (sessionPhone != null && sessionPhone.isNotEmpty) return sessionPhone;
    final sbPhone = _client.auth.currentUser?.phone;
    if (sbPhone != null && sbPhone.isNotEmpty) return sbPhone;
    if (FirebasePhoneAuthService.instance.isAvailable) {
      try {
        final fbUser = FirebasePhoneAuthService.instance.auth.currentUser;
        return fbUser?.phoneNumber ?? FirebasePhoneAuthService.instance.activePhoneNumber;
      } catch (_) {}
    }
    return null;
  }

  // ─────────────────────── Core Auth Methods ───────────────────────

  @override
  Future<String?> getUserRole(String userId) async {
    // 1. Authoritative check in public.users table first by ID
    try {
      final response = await _client
          .from('users')
          .select('role')
          .eq('id', userId)
          .maybeSingle();
      if (response != null && response['role'] != null) {
        final dbRole = response['role'].toString().trim().toUpperCase();
        if (dbRole.isNotEmpty) return dbRole;
      }
    } catch (_) {
      // If database query fails, fallback
    }

    // 2. Check active session phone only when userId was omitted
    if (userId.trim().isEmpty) {
      try {
        final phone = _getActiveUserPhone();
        if (phone != null && phone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);
          if (clean.isNotEmpty) {
            final response = await _client
                .from('users')
                .select('role')
                .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                .maybeSingle();
            if (response != null && response['role'] != null) {
              final dbRole = response['role'].toString().trim().toUpperCase();
              if (dbRole.isNotEmpty) return dbRole;
            }
          }
        }
      } catch (_) {}
    }

    // 3. Auth session metadata fallback
    final currentUser = _client.auth.currentUser;
    if (currentUser != null && currentUser.id == userId) {
      final metaRole = (currentUser.appMetadata['role'] ?? currentUser.userMetadata?['role'])?.toString().toUpperCase();
      if (metaRole != null && metaRole.isNotEmpty) {
        return metaRole;
      }
      final email = currentUser.email?.toLowerCase() ?? '';
      if (email == 'admin@shramsetu.in' || email.contains('admin@')) {
        return 'ADMIN';
      }
    }
    return null;
  }

  @override
  Future<String?> getUserRoleByPhone(String phone) async {
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);
    if (clean.isEmpty) return null;

    // 1. Authoritative check in public.users table across all Indian phone formats
    try {
      final response = await _client
          .from('users')
          .select('role')
          .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
          .maybeSingle();
      if (response != null && response['role'] != null) {
        final dbRole = response['role'].toString().trim().toUpperCase();
        if (dbRole.isNotEmpty) {
          LocalStorageService.setString('user_role_$clean', dbRole);
          return dbRole;
        }
      }
    } catch (_) {}

    // 2. Check public.workers table in case worker record exists
    try {
      final userRow = await _client
          .from('users')
          .select('id, role')
          .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
          .maybeSingle();
      if (userRow != null && userRow['id'] != null) {
        final dbId = userRow['id'] as String;
        final w = await _client.from('workers').select('id').eq('id', dbId).maybeSingle();
        if (w != null) {
          LocalStorageService.setString('user_role_$clean', 'WORKER');
          return 'WORKER';
        }
      }
    } catch (_) {}

    // 3. Fallback to local persistent cache
    final cachedRole = LocalStorageService.getString('user_role_$clean');
    if (cachedRole != null && cachedRole.isNotEmpty) {
      return cachedRole.toUpperCase();
    }
    if (LocalStorageService.getBool('worker_registered_$clean') == true) {
      return 'WORKER';
    }
    if (LocalStorageService.getBool('customer_is_complete_$clean') == true) {
      return 'CUSTOMER';
    }

    return null;
  }

  @override
  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    try {
      final response = await _client
          .from('users')
          .select('id, full_name, phone, email, role, avatar_url')
          .eq('id', userId)
          .maybeSingle();
      if (response != null) {
        return response;
      }
    } catch (_) {}

    // Check by active session phone only when userId was omitted
    if (userId.trim().isEmpty) {
      try {
        final phone = _getActiveUserPhone();
        if (phone != null && phone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);
          if (clean.isNotEmpty) {
            final response = await _client
                .from('users')
                .select('id, full_name, phone, email, role, avatar_url')
                .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                .maybeSingle();
            if (response != null) {
              return response;
            }
          }
        }
      } catch (_) {}
    }

    // Fallback to active auth session metadata
    final currentUser = _client.auth.currentUser;
    if (currentUser != null && (currentUser.id == userId || userId.isEmpty)) {
      return {
        'id': currentUser.id,
        'full_name': currentUser.userMetadata?['full_name'] ?? currentUser.userMetadata?['name'],
        'phone': currentUser.phone,
        'email': currentUser.email,
        'role': (currentUser.appMetadata['role'] ?? currentUser.userMetadata?['role'])?.toString().toUpperCase(),
        'avatar_url': currentUser.userMetadata?['avatar_url'],
      };
    }
    return null;
  }

  @override
  Future<void> upsertUserProfile({
    required String userId,
    required String role,
    required String phone,
    String? fullName,
    String? federationId,
  }) async {
    var safeUserId = UuidUtil.isValidUuid(userId) ? userId : UuidUtil.toDeterministicUuid(userId);
    final trimmedPhone = phone.trim();
    final cleanDigits = PhoneNumberUtil.cleanIndianPhone(trimmedPhone);

    final currentUser = _client.auth.currentUser;
    final rawSbEmail = currentUser?.email;
    final sbMatchesTarget = currentUser != null &&
        ((currentUser.id == safeUserId) ||
            (cleanDigits.isNotEmpty &&
                (PhoneNumberUtil.cleanIndianPhone(currentUser.phone ?? '') == cleanDigits ||
                    (rawSbEmail ?? '').toLowerCase().contains(cleanDigits))));
    final effectiveEmail = (sbMatchesTarget && !_isSyntheticBridgeEmail(rawSbEmail))
        ? rawSbEmail
        : null;
    final effectiveAvatar = sbMatchesTarget
        ? (currentUser.userMetadata?['avatar_url'] ?? currentUser.userMetadata?['picture'])
        : null;

    try {
      // Check phone FIRST so a new phone never overwrites an unrelated user's row
      Map<String, dynamic>? existing;
      if (cleanDigits.isNotEmpty) {
        try {
          existing = await _client
              .from('users')
              .select('id, full_name, role, phone, email, avatar_url')
              .or('phone.eq.$cleanDigits,phone.eq.+91$cleanDigits,phone.eq.91$cleanDigits')
              .maybeSingle();
        } catch (_) {}
      }

      if (existing == null) {
        final byId = await _client
            .from('users')
            .select('id, full_name, role, phone, email, avatar_url')
            .eq('id', safeUserId)
            .maybeSingle();
        if (byId != null) {
          final byIdCleanPhone = PhoneNumberUtil.cleanIndianPhone(byId['phone']?.toString() ?? '');
          if (cleanDigits.isNotEmpty &&
              byIdCleanPhone.isNotEmpty &&
              byIdCleanPhone != cleanDigits) {
            // Never overwrite an existing account's phone with a different number
            safeUserId = UuidUtil.toDeterministicUuid('phone_$cleanDigits');
          } else {
            existing = byId;
          }
        }
      }

      if (existing != null) {
        final targetId = existing['id'] as String;
        safeUserId = targetId;
        final existingName = existing['full_name'] as String?;
        final existingRole = (existing['role'] as String?)?.toUpperCase() ?? role;
        if (cleanDigits.isNotEmpty) {
          LocalStorageService.setString('user_role_$cleanDigits', existingRole);
        }
        final updates = <String, dynamic>{
          'updated_at': DateTime.now().toIso8601String(),
        };

        if (trimmedPhone.isNotEmpty) {
          updates['phone'] = trimmedPhone;
        }

        if (effectiveEmail != null && effectiveEmail.isNotEmpty) {
          updates['email'] = effectiveEmail;
        }

        if (effectiveAvatar != null && effectiveAvatar.toString().isNotEmpty) {
          updates['avatar_url'] = effectiveAvatar;
        }

        // Only update full_name if explicitly provided, or if previously missing/empty
        if (fullName != null && fullName.isNotEmpty) {
          updates['full_name'] = fullName;
        } else if (existingName == null || existingName.isEmpty) {
          updates['full_name'] = trimmedPhone.length >= 4
              ? 'User ${trimmedPhone.substring(trimmedPhone.length - 4)}'
              : (effectiveEmail != null ? effectiveEmail.split('@').first : 'User');
        }

        await _client.from('users').update(updates).eq('id', targetId);
      } else {
        final effectiveName = (fullName != null && fullName.isNotEmpty)
            ? fullName
            : (trimmedPhone.length >= 4
                ? 'User ${trimmedPhone.substring(trimmedPhone.length - 4)}'
                : (effectiveEmail != null ? effectiveEmail.split('@').first : 'User'));

        if (cleanDigits.isNotEmpty) {
          LocalStorageService.setString('user_role_$cleanDigits', role.toUpperCase());
        }

        final insertData = <String, dynamic>{
          'id': safeUserId,
          'role': role,
          'full_name': effectiveName,
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        };

        if (trimmedPhone.isNotEmpty) {
          insertData['phone'] = trimmedPhone;
        }
        if (effectiveEmail != null && effectiveEmail.isNotEmpty) {
          insertData['email'] = effectiveEmail;
        }
        if (effectiveAvatar != null && effectiveAvatar.toString().isNotEmpty) {
          insertData['avatar_url'] = effectiveAvatar;
        }

        await _client.from('users').upsert(insertData, onConflict: 'id');
      }

      // Try updating federation_id separately if provided
      if (federationId != null && federationId.isNotEmpty) {
        try {
          await _client.from('users').update({'federation_id': federationId}).eq('id', safeUserId);
        } catch (_) {}
      }

      // If role is WORKER, ensure a worker profile row exists.
      if (role == 'WORKER') {
        final workerExists = await _client
            .from('workers')
            .select('id')
            .eq('id', safeUserId)
            .maybeSingle();

        if (workerExists == null) {
          await _client.from('workers').insert({
            'id': safeUserId,
            'worker_status': 'PENDING_VERIFICATION',
            if (federationId != null) 'federation_ref_id': federationId,
          });
        }
      }
    } catch (e) {
      debugPrint('[UserRepository] Primary upsert note: $e - attempting resilient fallback');
      // Resilient fallback: upsert with base columns
      try {
        final fallbackData = <String, dynamic>{
          'id': safeUserId,
          'role': role,
          'full_name': (fullName != null && fullName.isNotEmpty)
              ? fullName
              : (trimmedPhone.length >= 4 ? 'User ${trimmedPhone.substring(trimmedPhone.length - 4)}' : 'User'),
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (trimmedPhone.isNotEmpty) fallbackData['phone'] = trimmedPhone;
        if (effectiveEmail != null && effectiveEmail.isNotEmpty) fallbackData['email'] = effectiveEmail;
        if (effectiveAvatar != null) fallbackData['avatar_url'] = effectiveAvatar;

        await _client.from('users').upsert(fallbackData, onConflict: 'id');
      } catch (err) {
        debugPrint('[UserRepository] Fallback upsert error: $err');
      }
    }
  }

  // ─────────────────────── Customer Profile Methods ───────────────────────

  @override
  Future<CustomerProfile?> getCustomerProfile(String userId) async {
    try {
      var userRow = await _client
          .from('users')
          .select('id, full_name, phone, email, avatar_url')
          .eq('id', userId)
          .maybeSingle();

      // Resolve by active session phone only when explicit userId was omitted
      if (userRow == null && userId.trim().isEmpty) {
        try {
          final phone = _getActiveUserPhone();
          if (phone != null && phone.isNotEmpty) {
            final clean = PhoneNumberUtil.cleanIndianPhone(phone);
            if (clean.isNotEmpty) {
              userRow = await _client
                  .from('users')
                  .select('id, full_name, phone, email, avatar_url')
                  .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                  .maybeSingle();
            }
          }
        } catch (_) {}
      }

      if (userRow != null) {
        final effectiveUserId = userRow['id'] as String;
        final defaultAddr = await getDefaultAddress(effectiveUserId);
        String? fedId;
        String? fedName;

        if (defaultAddr != null) {
          final resolved = FederationModel.findFederationForLocation(
            district: defaultAddr.district,
            city: defaultAddr.city,
            state: defaultAddr.state,
            location: defaultAddr.area,
            address: defaultAddr.addressLine,
            pincode: defaultAddr.postalCode,
          );
          fedId = resolved?.id;
          fedName = resolved?.name;
          final currentDbFed = (userRow['federation_id'] ?? userRow['federation_ref_id']) as String?;
          if (currentDbFed != fedId) {
            try {
              await _client.from('users').update({
                'federation_id': fedId,
                'federation_ref_id': fedId,
                'updated_at': DateTime.now().toIso8601String(),
              }).eq('id', effectiveUserId);
            } catch (_) {}
          }
        } else {
          final rawFedId = (userRow['federation_id'] ?? userRow['federation_ref_id']) as String?;
          if (rawFedId != null && rawFedId.isNotEmpty) {
            final resolved = FederationModel.findFederationForLocation(federationId: rawFedId);
            fedId = resolved?.id;
            fedName = resolved?.name;
          }
        }

        final currentUser = _client.auth.currentUser;
        final matchesSessionUser = currentUser != null && currentUser.id == effectiveUserId;
        final rawEmail = userRow['email'] as String?;
        final rawName = (userRow['full_name'] as String?)?.trim() ?? '';
        final metaEmail = matchesSessionUser ? (currentUser.userMetadata?['email'] as String?) : null;
        final metaName = matchesSessionUser
            ? ((currentUser.userMetadata?['full_name'] ?? currentUser.userMetadata?['name']) as String?)
            : null;

        final effectiveEmail = !_isSyntheticBridgeEmail(rawEmail)
            ? rawEmail
            : ((!_isSyntheticBridgeEmail(metaEmail))
                ? metaEmail
                : ((matchesSessionUser && !_isSyntheticBridgeEmail(currentUser.email)) ? currentUser.email : null));

        final isPlaceholderName = rawName.isEmpty ||
            RegExp(r'^\+?\d{10,13}$').hasMatch(rawName) ||
            rawName.toLowerCase().startsWith('user ');

        final effectiveName = (!isPlaceholderName)
            ? rawName
            : ((metaName != null && metaName.trim().isNotEmpty && !RegExp(r'^\+?\d{10,13}$').hasMatch(metaName.trim()))
                ? metaName.trim()
                : rawName);

        final patchedMap = Map<String, dynamic>.from(userRow)
          ..['email'] = effectiveEmail
          ..['full_name'] = effectiveName
          ..['federation_id'] = fedId
          ..['federation_ref_id'] = fedId;

        final prof = CustomerProfile.fromMap(
          patchedMap,
          defaultAddress: defaultAddr,
          federationName: fedName,
        );
        _cacheCustomerProfile(prof);
        return prof;
      }
    } catch (e) {
      // Fall through to auth session check
    }

    final currentUser = _client.auth.currentUser;
    if (currentUser != null && (currentUser.id == userId || userId.isEmpty)) {
      final defaultAddr = await getDefaultAddress(currentUser.id);
      String? fedId;
      String? fedName;
      if (defaultAddr != null) {
        final resolved = FederationModel.findFederationForLocation(
          district: defaultAddr.district,
          city: defaultAddr.city,
          state: defaultAddr.state,
          location: defaultAddr.area,
          address: defaultAddr.addressLine,
          pincode: defaultAddr.postalCode,
        );
        fedId = resolved?.id;
        fedName = resolved?.name;
      }
      final metaName = (currentUser.userMetadata?['full_name'] ?? currentUser.userMetadata?['name'] ?? '').toString().trim();
      final rawMetaEmail = (currentUser.userMetadata?['email'] as String?) ?? currentUser.email;
      final metaEmail = _isSyntheticBridgeEmail(rawMetaEmail) ? null : rawMetaEmail;
      final prof = CustomerProfile(
        id: currentUser.id,
        fullName: metaName,
        phone: currentUser.phone ?? '',
        email: metaEmail,
        avatarUrl: currentUser.userMetadata?['avatar_url']?.toString(),
        defaultAddress: defaultAddr,
        federationId: fedId,
        federationName: fedName,
      );
      _cacheCustomerProfile(prof);
      return prof;
    }
    return _getCachedCustomerProfile(
      userId.trim().isNotEmpty ? userId : null,
      userId.trim().isEmpty ? _getActiveUserPhone() : null,
    );
  }

  @override
  Future<CustomerProfile?> getCustomerProfileByPhone(String phone) async {
    try {
      final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone);
      if (cleanPhone.isEmpty) return null;
      // Check phone in all Indian formats (+91, plain 10-digit, 91 without plus)
      final userRow = await _client
          .from('users')
          .select('id, full_name, phone, email, avatar_url')
          .or('phone.eq.$cleanPhone,phone.eq.+91$cleanPhone,phone.eq.91$cleanPhone')
          .maybeSingle();

      if (userRow == null) {
        return _getCachedCustomerProfile(null, cleanPhone);
      }

      final userId = userRow['id'] as String;
      final defaultAddr = await getDefaultAddress(userId);
      String? fedId;
      String? fedName;

      if (defaultAddr != null) {
        final resolved = FederationModel.findFederationForLocation(
          district: defaultAddr.district,
          city: defaultAddr.city,
          state: defaultAddr.state,
          location: defaultAddr.area,
          address: defaultAddr.addressLine,
          pincode: defaultAddr.postalCode,
        );
        fedId = resolved?.id;
        fedName = resolved?.name;
      } else {
        final rawFed = (userRow['federation_id'] ?? userRow['federation_ref_id']) as String?;
        if (rawFed != null && rawFed.isNotEmpty) {
          final resolved = FederationModel.findFederationForLocation(federationId: rawFed);
          fedId = resolved?.id;
          fedName = resolved?.name;
        }
      }

      final patchedMap = Map<String, dynamic>.from(userRow)
        ..['federation_id'] = fedId
        ..['federation_ref_id'] = fedId;

      final prof = CustomerProfile.fromMap(
        patchedMap,
        defaultAddress: defaultAddr,
        federationName: fedName,
      );
      _cacheCustomerProfile(prof);
      return prof;
    } catch (e) {
      return _getCachedCustomerProfile(null, phone);
    }
  }

  @override
  Future<void> updateCustomerProfile({
    required String userId,
    required String fullName,
    String? phone,
    String? email,
    String? avatarUrl,
    String? federationId,
  }) async {
    final cleanName = fullName.trim();
    final cleanEmail = (email != null && email.trim().isNotEmpty) ? email.trim().toLowerCase() : null;
    final cleanPhoneArg = phone != null ? PhoneNumberUtil.cleanIndianPhone(phone.trim()) : '';

    if (cleanEmail != null && !_isSyntheticBridgeEmail(cleanEmail)) {
      final owner = await findUserByEmail(cleanEmail);
      if (owner != null && owner['id']?.toString() != userId.trim()) {
        final rawOwnerPhone = PhoneNumberUtil.cleanIndianPhone(owner['phone']?.toString() ?? '');
        if (cleanPhoneArg.isEmpty || (rawOwnerPhone.isNotEmpty && rawOwnerPhone != cleanPhoneArg)) {
          throw Exception('This email address is already registered to another account. Please sign in with Google or use a different email.');
        }
      }
    }

    // 1. Synchronize Supabase Auth user metadata & email ONLY when session user matches target
    try {
      final currentUser = _client.auth.currentUser;
      final matchesUser = currentUser != null &&
          ((userId.trim().isNotEmpty && currentUser.id == userId.trim()) ||
              (userId.trim().isEmpty &&
                  (cleanPhoneArg.isEmpty ||
                      PhoneNumberUtil.cleanIndianPhone(currentUser.phone ?? '') == cleanPhoneArg ||
                      (currentUser.email ?? '').toLowerCase().contains(cleanPhoneArg))));
      if (matchesUser) {
        await _client.auth.updateUser(
          UserAttributes(
            data: {
              if (cleanName.isNotEmpty) 'full_name': cleanName,
              if (cleanName.isNotEmpty) 'name': cleanName,
              if (cleanEmail != null) 'email': cleanEmail,
            },
          ),
        );
      }
    } catch (e) {
      debugPrint('[SupabaseUserRepo] updateCustomerProfile auth.updateUser note: $e');
    }

    // 2. Synchronize public.users database row strictly respecting the caller's userId
    final rawUserId = userId.trim().isNotEmpty
        ? userId.trim()
        : (_client.auth.currentUser?.id ?? '');
    var effectiveUserId = UuidUtil.isValidUuid(rawUserId) ? rawUserId : UuidUtil.toDeterministicUuid(rawUserId);

    if (cleanPhoneArg.isNotEmpty) {
      try {
        final phoneRow = await _client
            .from('users')
            .select('id')
            .or('phone.eq.$cleanPhoneArg,phone.eq.+91$cleanPhoneArg,phone.eq.91$cleanPhoneArg')
            .maybeSingle();
        if (phoneRow != null && phoneRow['id'] != null) {
          effectiveUserId = phoneRow['id'] as String;
        } else {
          final idRow = await _client
              .from('users')
              .select('id, phone')
              .eq('id', effectiveUserId)
              .maybeSingle();
          if (idRow != null) {
            final rowPhone = PhoneNumberUtil.cleanIndianPhone(idRow['phone']?.toString() ?? '');
            if (rowPhone.isNotEmpty && rowPhone != cleanPhoneArg) {
              effectiveUserId = UuidUtil.toDeterministicUuid('phone_$cleanPhoneArg');
            }
          }
        }
      } catch (_) {}
    }

    final updates = <String, dynamic>{
      'full_name': cleanName,
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (cleanEmail != null) {
      updates['email'] = cleanEmail;
    }
    if (avatarUrl != null) {
      updates['avatar_url'] = avatarUrl;
    }

    try {
      final res = await _client.from('users').update(updates).eq('id', effectiveUserId).select('id').maybeSingle();
      if (res == null) {
        // User record doesn't exist yet, insert with role CUSTOMER
        final insertPayload = Map<String, dynamic>.from(updates)
          ..['id'] = effectiveUserId
          ..['role'] = 'CUSTOMER'
          ..['created_at'] = DateTime.now().toIso8601String();
        if (phone != null && phone.trim().isNotEmpty) {
          final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone.trim());
          insertPayload['phone'] = cleanPhone.isNotEmpty ? cleanPhone : phone.trim();
        }
        await _client.from('users').upsert(insertPayload);
      }
    } catch (e) {
      debugPrint('[SupabaseUserRepo] updateCustomerProfile primary update error: $e');
      try {
        final fallbackPayload = <String, dynamic>{
          'id': effectiveUserId,
          'role': 'CUSTOMER',
          'full_name': cleanName,
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (phone != null && phone.trim().isNotEmpty) {
          final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone.trim());
          fallbackPayload['phone'] = cleanPhone.isNotEmpty ? cleanPhone : phone.trim();
        }
        if (avatarUrl != null) fallbackPayload['avatar_url'] = avatarUrl;
        await _client.from('users').upsert(fallbackPayload);
      } catch (e2) {
        debugPrint('[SupabaseUserRepo] updateCustomerProfile fallback upsert note: $e2');
      }
    }

    // Attempt to update federation_id if provided (silent try-catch)
    final fid = (federationId != null && federationId.isNotEmpty) ? federationId : null;
    if (fid != null) {
      try {
        await _client.from('users').update({
          'federation_id': fid,
        }).eq('id', effectiveUserId);
      } catch (_) {}
    }

    // Cache updated profile locally so it survives sessions
    final activePhone = phone ?? _getActiveUserPhone();
    final cleanPhone = activePhone != null ? PhoneNumberUtil.cleanIndianPhone(activePhone) : '';
    final existingAddr = _getCachedCustomerAddress(effectiveUserId, cleanPhone);
    final cachedProf = CustomerProfile(
      id: effectiveUserId,
      fullName: cleanName,
      phone: cleanPhone.isNotEmpty ? cleanPhone : (phone ?? ''),
      email: cleanEmail,
      avatarUrl: avatarUrl,
      defaultAddress: existingAddr,
      federationId: fid,
    );
    _cacheCustomerProfile(cachedProf);

    final isPlaceholderName = cleanName.isEmpty ||
        cleanName.startsWith('User ') ||
        RegExp(r'^\+?\d{10,13}$').hasMatch(cleanName);
    if (!isPlaceholderName) {
      try {
        await LifecycleNotificationService.instance.notifyAccountCreated(
          userId: effectiveUserId,
          fullName: cleanName,
          role: 'CUSTOMER',
          email: (cleanEmail != null && !_isSyntheticBridgeEmail(cleanEmail)) ? cleanEmail : null,
          phone: cleanPhone.isNotEmpty ? cleanPhone : phone,
        );
      } catch (_) {}
    }
  }

  @override
  Future<String?> assignCustomerFederation({
    required String userId,
    String? district,
    String? city,
    String? state,
    String? area,
    String? addressLine,
    String? federationId,
  }) async {
    try {
      final targetFed = FederationModel.findFederationForLocation(
        federationId: federationId,
        district: district,
        city: city,
        state: state,
        location: area,
        address: addressLine,
      );

      await _client.from('users').update({
        'federation_id': targetFed?.id,
        'federation_ref_id': targetFed?.id,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', userId);

      return targetFed?.id;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> isProfileComplete(String userId) async {
    // 1. Fast check in persistent local cache scoped to this user
    if (userId.isNotEmpty && LocalStorageService.getBool('customer_is_complete_$userId') == true) {
      return true;
    }
    final activeUserId = LocalStorageService.getString('active_user_id');
    final activePhone = _getActiveUserPhone();
    final cleanPhone = activePhone != null ? PhoneNumberUtil.cleanIndianPhone(activePhone) : '';
    final canTrustActivePhoneCache =
        userId.isEmpty || activeUserId == null || activeUserId.isEmpty || activeUserId == userId;
    if (canTrustActivePhoneCache &&
        cleanPhone.isNotEmpty &&
        LocalStorageService.getBool('customer_is_complete_$cleanPhone') == true) {
      return true;
    }

    try {
      final profile = await getCustomerProfile(userId);
      if (profile != null && profile.isComplete) {
        _cacheCustomerProfile(profile);
        return true;
      }

      // Resilient fallback: verify directly if users table has a real name
      // and addresses table has at least 1 saved address for this customer
      var userRow = await _client
          .from('users')
          .select('id, full_name')
          .eq('id', userId)
          .maybeSingle();

      if (userRow == null && cleanPhone.isNotEmpty) {
        try {
          userRow = await _client
              .from('users')
              .select('id, full_name')
              .or('phone.eq.$cleanPhone,phone.eq.+91$cleanPhone,phone.eq.91$cleanPhone')
              .maybeSingle();
        } catch (_) {}
      }

      if (userRow != null) {
        final effectiveId = userRow['id'] as String;
        final name = (userRow['full_name'] as String?)?.trim() ?? '';
        final isRealName = name.isNotEmpty &&
            !name.toLowerCase().startsWith('user ') &&
            name.toLowerCase() != 'ananya' &&
            name.toLowerCase() != 'demo user' &&
            name.toLowerCase() != 'test user';
        if (isRealName) {
          final addrs = await _client
              .from('addresses')
              .select('id')
              .eq('user_id', effectiveId)
              .limit(1);
          if ((addrs as List).isNotEmpty) {
            if (cleanPhone.isNotEmpty) LocalStorageService.setBool('customer_is_complete_$cleanPhone', true);
            LocalStorageService.setBool('customer_is_complete_$effectiveId', true);
            return true;
          }
        }
      }

      // Check cached address and profile
      if (cleanPhone.isNotEmpty) {
        final cached = _getCachedCustomerProfile(userId, cleanPhone);
        if (cached != null && cached.isComplete) {
          return true;
        }
      }
      return false;
    } catch (e) {
      debugPrint('[SupabaseUserRepo] isProfileComplete error: $e');
      if (cleanPhone.isNotEmpty) {
        final cached = _getCachedCustomerProfile(userId, cleanPhone);
        if (cached != null && cached.isComplete) {
          return true;
        }
      }
      return false;
    }
  }

  @override
  Future<CustomerAddress> createAddress({
    required String userId,
    required String addressLine,
    required String area,
    required String city,
    required String state,
    required String postalCode,
    String? district,
    String? federationId,
    String? label,
    double? latitude,
    double? longitude,
  }) async {
    final rawUserId = userId.trim().isNotEmpty
        ? userId.trim()
        : (_client.auth.currentUser?.id ?? '');
    final effectiveUserId = UuidUtil.isValidUuid(rawUserId) ? rawUserId : UuidUtil.toDeterministicUuid(rawUserId);

    // Ensure the customer record exists in public.users to satisfy foreign key constraint
    try {
      final userCheck = await _client.from('users').select('id').eq('id', effectiveUserId).maybeSingle();
      if (userCheck == null) {
        final curUser = _client.auth.currentUser;
        final matchesCur = curUser != null && curUser.id == effectiveUserId;
        final activePhone = _getActiveUserPhone();
        final cleanPhone = activePhone != null ? PhoneNumberUtil.cleanIndianPhone(activePhone) : null;
        await _client.from('users').upsert({
          'id': effectiveUserId,
          'role': 'CUSTOMER',
          if (matchesCur && curUser.phone != null && curUser.phone!.isNotEmpty)
            'phone': curUser.phone
          else if (cleanPhone != null && cleanPhone.isNotEmpty)
            'phone': cleanPhone,
          if (matchesCur && !_isSyntheticBridgeEmail(curUser.email)) 'email': curUser.email,
          'full_name': (matchesCur ? (curUser.userMetadata?['full_name'] ?? curUser.userMetadata?['name']) : null) ?? 'Customer',
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
      }
    } catch (e) {
      debugPrint('[SupabaseUserRepo] ensure user in users table note: $e');
    }

    // Determine if this is the first address — if so, make it default.
    bool isFirst = true;
    try {
      final existing = await _client
          .from('addresses')
          .select('id')
          .eq('user_id', effectiveUserId)
          .limit(1);
      isFirst = (existing as List).isEmpty;
    } catch (_) {
      isFirst = true;
    }

    // Resolve federation from provided geographic location
    final effectiveDistrict = (district != null && district.trim().isNotEmpty) ? district.trim() : city.trim();
    final resolvedFed = FederationModel.findFederationForLocation(
      federationId: federationId,
      district: effectiveDistrict,
      city: city.trim(),
      state: state.trim(),
      location: area.trim(),
      address: addressLine.trim(),
      pincode: postalCode.trim(),
    );

    // Guaranteed base schema columns in public.addresses
    final basePayload = <String, dynamic>{
      'user_id': effectiveUserId,
      'label': label ?? 'Home',
      'address_line': addressLine.trim(),
      'area': area.trim(),
      'city': city.trim(),
      'state': state.trim(),
      'postal_code': postalCode.trim(),
      'is_default': isFirst,
      'created_at': DateTime.now().toIso8601String(),
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (latitude != null) basePayload['latitude'] = latitude;
    if (longitude != null) basePayload['longitude'] = longitude;

    Map<String, dynamic>? row;
    try {
      row = await _client.from('addresses').insert(basePayload).select().maybeSingle();
    } catch (e) {
      debugPrint('[SupabaseUserRepo] createAddress insert with select note: $e');
      try {
        await _client.from('addresses').insert(basePayload);
      } catch (e2) {
        debugPrint('[SupabaseUserRepo] createAddress blind insert note: $e2');
      }
    }

    // Synchronize user's federation in public.users if column exists (silent try-catch)
    if (resolvedFed?.id != null) {
      try {
        await _client.from('users').update({
          'federation_id': resolvedFed!.id,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', effectiveUserId);
      } catch (_) {}
    }

    CustomerAddress finalAddr;
    if (row != null) {
      final patchedRow = Map<String, dynamic>.from(row)
        ..putIfAbsent('district', () => effectiveDistrict)
        ..putIfAbsent('federation_id', () => resolvedFed?.id);
      finalAddr = CustomerAddress.fromMap(patchedRow);
    } else {
      // Reliable fallback: Return complete CustomerAddress model
      finalAddr = CustomerAddress(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        addressLine: addressLine.trim(),
        area: area.trim(),
        city: city.trim(),
        state: state.trim(),
        postalCode: postalCode.trim(),
        isDefault: isFirst,
        district: effectiveDistrict,
        federationId: resolvedFed?.id,
        latitude: latitude,
        longitude: longitude,
      );
    }

    // Persist to local cache so user never has to re-enter
    final activePhone = _getActiveUserPhone();
    final cleanPhone = activePhone != null ? PhoneNumberUtil.cleanIndianPhone(activePhone) : '';
    _cacheCustomerAddress(effectiveUserId, activePhone, finalAddr);
    if (cleanPhone.isNotEmpty) {
      LocalStorageService.setBool('customer_is_complete_$cleanPhone', true);
    }
    LocalStorageService.setBool('customer_is_complete_$effectiveUserId', true);
    return finalAddr;
  }

  @override
  Future<CustomerAddress?> getDefaultAddress(String userId) async {
    final safeUserId = UuidUtil.isValidUuid(userId) ? userId : UuidUtil.toDeterministicUuid(userId);
    try {
      final rows = await _client
          .from('addresses')
          .select()
          .eq('user_id', safeUserId)
          .order('is_default', ascending: false)
          .order('created_at', ascending: false)
          .limit(1);

      if ((rows as List).isNotEmpty) {
        final addr = CustomerAddress.fromMap(rows.first);
        _cacheCustomerAddress(safeUserId, _getActiveUserPhone(), addr);
        return addr;
      }

      // If no address found by userId, try resolving real DB user id via active user phone
      try {
        final phone = _getActiveUserPhone();
        if (phone != null && phone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);
          if (clean.isNotEmpty) {
            final userRow = await _client
                .from('users')
                .select('id')
                .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                .maybeSingle();
            if (userRow != null && userRow['id'] != null && userRow['id'] != safeUserId) {
              final altRows = await _client
                  .from('addresses')
                  .select()
                  .eq('user_id', userRow['id'] as String)
                  .order('is_default', ascending: false)
                  .order('created_at', ascending: false)
                  .limit(1);
              if ((altRows as List).isNotEmpty) {
                final addr = CustomerAddress.fromMap(altRows.first);
                _cacheCustomerAddress(safeUserId, clean, addr);
                return addr;
              }
            }
          }
        }
      } catch (_) {}

      return _getCachedCustomerAddress(safeUserId, _getActiveUserPhone());
    } catch (e) {
      debugPrint('[SupabaseUserRepo] getDefaultAddress error: $e');
      return _getCachedCustomerAddress(safeUserId, _getActiveUserPhone());
    }
  }

  @override
  Future<List<CustomerAddress>> getUserAddresses(String userId) async {
    try {
      final rows = await _client
          .from('addresses')
          .select()
          .eq('user_id', userId)
          .order('is_default', ascending: false)
          .order('created_at', ascending: false);
      if ((rows as List).isNotEmpty) {
        return (rows as List).map((r) => CustomerAddress.fromMap(r as Map<String, dynamic>)).toList();
      }

      // Check by active user phone if userId had no addresses
      try {
        final phone = _getActiveUserPhone();
        if (phone != null && phone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);
          if (clean.isNotEmpty) {
            final userRow = await _client
                .from('users')
                .select('id')
                .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                .maybeSingle();
            if (userRow != null && userRow['id'] != null && userRow['id'] != userId) {
              final altRows = await _client
                  .from('addresses')
                  .select()
                  .eq('user_id', userRow['id'] as String)
                  .order('is_default', ascending: false)
                  .order('created_at', ascending: false);
              if ((altRows as List).isNotEmpty) {
                return (altRows as List).map((r) => CustomerAddress.fromMap(r as Map<String, dynamic>)).toList();
              }
            }
          }
        }
      } catch (_) {}

      return [];
    } catch (e) {
      return [];
    }
  }

  @override
  Future<void> setDefaultAddress({required String userId, required String addressId}) async {
    try {
      // 1. Unset all defaults for this user
      await _client
          .from('addresses')
          .update({'is_default': false})
          .eq('user_id', userId);

      // 2. Set the chosen address as default
      final updated = await _client
          .from('addresses')
          .update({'is_default': true})
          .eq('id', addressId)
          .select()
          .maybeSingle();

      // Synchronize customer federation to match new default address
      if (updated != null) {
        final fedId = updated['federation_id'] as String?;
        if (fedId != null && fedId.isNotEmpty) {
          await _client.from('users').update({
            'federation_id': fedId,
            'federation_ref_id': fedId,
            'updated_at': DateTime.now().toIso8601String(),
          }).eq('id', userId);
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> deleteAddress({required String userId, required String addressId}) async {
    try {
      await _client
          .from('addresses')
          .delete()
          .eq('id', addressId)
          .eq('user_id', userId);
    } catch (_) {}
  }

  @override
  Future<void> updateAddress({
    required String userId,
    required String addressId,
    required String addressLine,
    required String area,
    required String city,
    required String state,
    required String postalCode,
    String? district,
    String? federationId,
    double? latitude,
    double? longitude,
  }) async {
    try {
      final effectiveDistrict = (district != null && district.trim().isNotEmpty) ? district.trim() : city.trim();
      final resolvedFed = FederationModel.findFederationForLocation(
        federationId: federationId,
        district: effectiveDistrict,
        city: city.trim(),
        state: state.trim(),
        location: area.trim(),
        address: addressLine.trim(),
        pincode: postalCode.trim(),
      );

      final updatePayload = <String, dynamic>{
        'address_line': addressLine.trim(),
        'area': area.trim(),
        'city': city.trim(),
        'district': effectiveDistrict,
        'state': state.trim(),
        'postal_code': postalCode.trim(),
        'federation_id': resolvedFed?.id,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'updated_at': DateTime.now().toIso8601String(),
      };

      final updated = await _client
          .from('addresses')
          .update(updatePayload)
          .eq('id', addressId)
          .eq('user_id', userId)
          .select()
          .maybeSingle();

      if (updated != null && updated['is_default'] == true) {
        await _client.from('users').update({
          'federation_id': resolvedFed?.id,
          'federation_ref_id': resolvedFed?.id,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', userId);
      }
    } catch (_) {}
  }

  @override
  Future<Map<String, dynamic>?> findUserByEmail(String email) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty || _isSyntheticBridgeEmail(clean)) return null;

    List<Map<String, dynamic>> rows = [];
    try {
      final res = await _client
          .from('users')
          .select('id, role, full_name, phone, email, avatar_url, email_verified, phone_verified, is_active, created_at')
          .ilike('email', clean)
          .limit(10);
      rows = (res as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      try {
        final res = await _client
            .from('users')
            .select('id, role, full_name, phone, email, avatar_url, created_at')
            .ilike('email', clean)
            .limit(10);
        rows = (res as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      } catch (_) {}
    }

    final exactMatches = rows
        .where((r) => (r['email']?.toString() ?? '').trim().toLowerCase() == clean)
        .toList();
    if (exactMatches.isNotEmpty) {
      int scoreRow(Map<String, dynamic> r) {
        final hasPhone = PhoneNumberUtil.cleanIndianPhone(r['phone']?.toString() ?? '').length == 10;
        final phoneVerified = r['phone_verified'] == true;
        final emailVerified = r['email_verified'] == true;
        final hasName = (r['full_name']?.toString().trim().isNotEmpty ?? false) &&
            !r['full_name'].toString().startsWith('User ');
        int score = 0;
        if (hasPhone && phoneVerified) {
          score -= 100;
        } else if (hasPhone) {
          score -= 50;
        }
        if (emailVerified) score -= 20;
        if (hasName) score -= 5;
        return score;
      }

      exactMatches.sort((a, b) {
        final cmp = scoreRow(a).compareTo(scoreRow(b));
        if (cmp != 0) return cmp;
        return (a['created_at']?.toString() ?? '').compareTo(b['created_at']?.toString() ?? '');
      });
      return exactMatches.first;
    }

    return null;
  }

  @override
  Future<Map<String, dynamic>?> findUserByPhone(String phone) async {
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);
    if (clean.isEmpty) return null;

    List<Map<String, dynamic>> rows = [];
    try {
      final res = await _client
          .from('users')
          .select('id, role, full_name, phone, email, avatar_url, email_verified, phone_verified, is_active, created_at')
          .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
          .limit(10);
      rows = (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      try {
        final res = await _client
            .from('users')
            .select('id, role, full_name, phone, email, avatar_url')
            .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
            .limit(10);
        rows = (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {}
    }

    if (rows.isEmpty) return null;

    // Prefer active accounts with both verified email & phone, then earliest created
    final activeRows = rows.where((r) => r['is_active'] != false).toList();
    final pool = activeRows.isNotEmpty ? activeRows : rows;
    pool.sort((a, b) {
      int score(Map<String, dynamic> r) {
        final email = (r['email']?.toString() ?? '').trim().toLowerCase();
        final hasRealEmail = email.isNotEmpty && !_isSyntheticBridgeEmail(email);
        final emailVerified = r['email_verified'] == true && hasRealEmail;
        final phoneVerified = r['phone_verified'] == true;
        return (emailVerified ? 4 : (hasRealEmail ? 2 : 0)) + (phoneVerified ? 1 : 0);
      }

      final diff = score(b).compareTo(score(a));
      if (diff != 0) return diff;
      return (a['created_at']?.toString() ?? '').compareTo(b['created_at']?.toString() ?? '');
    });
    return pool.first;
  }

  @override
  Future<String?> getUserRoleByEmail(String email) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty || _isSyntheticBridgeEmail(clean)) return null;
    final row = await findUserByEmail(clean);
    final role = row?['role']?.toString().trim().toUpperCase();
    if (role != null && role.isNotEmpty) return role;
    if (clean == 'admin@shramsetu.in' || clean.contains('admin@')) return 'ADMIN';
    return null;
  }

  @override
  Future<IdentityVerificationStatus> getIdentityVerificationStatus(String userId) async {
    Map<String, dynamic>? row;
    try {
      row = await _client
          .from('users')
          .select('id, role, full_name, email, phone, email_verified, phone_verified')
          .eq('id', userId)
          .maybeSingle();
    } catch (_) {
      try {
        row = await _client
            .from('users')
            .select('id, role, full_name, email, phone')
            .eq('id', userId)
            .maybeSingle();
      } catch (_) {}
    }

    final currentUser = _client.auth.currentUser;
    final rawDbEmail = row?['email']?.toString().trim();
    final rawAuthEmail = (currentUser != null && currentUser.id == userId && !_isSyntheticBridgeEmail(currentUser.email))
        ? currentUser.email?.trim()
        : null;
    final effectiveEmail = (rawDbEmail != null && rawDbEmail.isNotEmpty && !_isSyntheticBridgeEmail(rawDbEmail))
        ? rawDbEmail
        : rawAuthEmail;

    final rawDbPhone = row?['phone']?.toString().trim();
    final activePhone = _getActiveUserPhone();
    final effectivePhone = (rawDbPhone != null && rawDbPhone.isNotEmpty)
        ? rawDbPhone
        : ((currentUser != null && currentUser.id == userId) ? (currentUser.phone ?? activePhone) : activePhone);

    final cleanEmail = (effectiveEmail ?? '').trim().toLowerCase();
    final cleanPhone = effectivePhone != null ? PhoneNumberUtil.cleanIndianPhone(effectivePhone) : '';

    final bool authEmailConfirmed = currentUser != null &&
        !_isSyntheticBridgeEmail(currentUser.email) &&
        cleanEmail.isNotEmpty &&
        (currentUser.email ?? '').trim().toLowerCase() == cleanEmail &&
        (currentUser.emailConfirmedAt != null ||
            (currentUser.appMetadata['provider'] ?? '').toString().toLowerCase() == 'google');

    final bool emailVerified = (row?['email_verified'] == true) ||
        authEmailConfirmed ||
        (cleanEmail.isNotEmpty &&
            LocalStorageService.getBool('verified_email_${userId}_$cleanEmail') == true) ||
        (cleanEmail.isNotEmpty &&
            LocalStorageService.getBool('verified_email_$cleanEmail') == true);

    final bool phoneVerified = (row?['phone_verified'] == true) ||
        (cleanPhone.length == 10 &&
            LocalStorageService.getBool('verified_phone_${userId}_$cleanPhone') == true) ||
        (cleanPhone.length == 10 &&
            LocalStorageService.getBool('verified_phone_$cleanPhone') == true);

    return IdentityVerificationStatus(
      userId: userId,
      role: row?['role']?.toString(),
      fullName: row?['full_name']?.toString(),
      email: effectiveEmail,
      phone: effectivePhone,
      emailVerified: emailVerified,
      phoneVerified: phoneVerified,
    );
  }

  Future<bool> _hasConflictingVerifiedPhone({
    required Map<String, dynamic> existingRow,
    required String targetUserId,
  }) async {
    final existingPhone = PhoneNumberUtil.cleanIndianPhone(existingRow['phone']?.toString() ?? '');
    if (existingPhone.length != 10) return false;

    String targetPhone = '';
    try {
      final targetRow = await getUserProfile(targetUserId);
      targetPhone = PhoneNumberUtil.cleanIndianPhone(targetRow?['phone']?.toString() ?? '');
    } catch (_) {}
    if (targetPhone.isEmpty) {
      targetPhone = _getActiveUserPhone() ?? '';
    }
    return targetPhone.isEmpty || existingPhone != targetPhone;
  }

  @override
  Future<void> releaseUnclaimedEmailStub({
    required String stubUserId,
    required String targetUserId,
    required String email,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (stubUserId.trim().isEmpty || stubUserId == targetUserId || cleanEmail.isEmpty) {
      return;
    }

    try {
      final stubRow = await getUserProfile(stubUserId);
      if (stubRow != null &&
          await _hasConflictingVerifiedPhone(existingRow: stubRow, targetUserId: targetUserId)) {
        throw Exception('This email address is already linked to another mobile account.');
      }

      // First try atomic SECURITY DEFINER cleanup RPC if migration 038 is deployed
      try {
        await _client.rpc('merge_unclaimed_email_stub', params: {
          'p_stub_user_id': stubUserId,
          'p_target_user_id': targetUserId,
          'p_email': cleanEmail,
        });
        return;
      } catch (_) {}

      // Fallback under existing 031 RLS UPDATE policy: clear email from orphan row
      try {
        await _client.from('users').update({
          'email': null,
          'email_verified': false,
          'is_active': false,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', stubUserId);
      } catch (_) {
        await _client.from('users').update({
          'email': null,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', stubUserId);
      }
    } catch (e) {
      if (e.toString().contains('already linked to another mobile account')) rethrow;
    }
  }

  @override
  Future<void> markEmailVerified({required String userId, required String email}) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || _isSyntheticBridgeEmail(cleanEmail)) return;

    final existingOwner = await findUserByEmail(cleanEmail);
    if (existingOwner != null && existingOwner['id']?.toString() != userId) {
      final hasConflict = await _hasConflictingVerifiedPhone(
        existingRow: existingOwner,
        targetUserId: userId,
      );
      if (hasConflict) {
        throw Exception('This email address is already linked to another account.');
      }
      await releaseUnclaimedEmailStub(
        stubUserId: existingOwner['id'].toString(),
        targetUserId: userId,
        email: cleanEmail,
      );
    }

    LocalStorageService.setBool('verified_email_${userId}_$cleanEmail', true);
    LocalStorageService.setBool('verified_email_$cleanEmail', true);

    try {
      await _client.from('users').update({
        'email': cleanEmail,
        'email_verified': true,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', userId);
    } catch (_) {
      try {
        await _client.from('users').update({
          'email': cleanEmail,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', userId);
      } catch (_) {}
    }

    final currentUser = _client.auth.currentUser;
    if (currentUser != null && currentUser.id == userId) {
      try {
        await _client.auth.updateUser(
          UserAttributes(data: {'verified_email': cleanEmail, 'email_verified': true}),
        );
      } catch (_) {}
    }

    try {
      await LifecycleNotificationService.instance.notifyApprovalEvent(
        recipientUserId: userId,
        recipientName: currentUser?.userMetadata?['full_name']?.toString() ?? 'Member',
        stageLabel: 'Email Verified',
        title: 'Primary Email Verified',
        body: 'Your email address $cleanEmail is now verified and active for ShramSetu alerts and receipts.',
        email: cleanEmail,
        details: [
          {'label': 'Verified Email', 'value': cleanEmail},
        ],
      );
    } catch (_) {}
  }

  @override
  Future<void> markPhoneVerified({required String userId, required String phone}) async {
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone);
    final effectivePhone = cleanPhone.length == 10 ? cleanPhone : phone.trim();
    if (effectivePhone.isEmpty) return;

    final existingOwner = await findUserByPhone(effectivePhone);
    if (existingOwner != null && existingOwner['id']?.toString() != userId) {
      throw Exception('This mobile number is already linked to another account.');
    }

    if (cleanPhone.length == 10) {
      LocalStorageService.setBool('verified_phone_${userId}_$cleanPhone', true);
      LocalStorageService.setBool('verified_phone_$cleanPhone', true);
      LocalStorageService.setString('active_session_phone', cleanPhone);
    }

    try {
      await _client.from('users').update({
        'phone': effectivePhone,
        'phone_verified': true,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', userId);
    } catch (_) {
      try {
        await _client.from('users').update({
          'phone': effectivePhone,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', userId);
      } catch (_) {}
    }

    try {
      await LifecycleNotificationService.instance.notifyApprovalEvent(
        recipientUserId: userId,
        recipientName: _client.auth.currentUser?.userMetadata?['full_name']?.toString() ?? 'Member',
        stageLabel: 'Phone Verified',
        title: 'Mobile Number Verified',
        body: 'Your mobile number $effectivePhone is verified and enabled for ShramSetu phone alerts.',
        phone: effectivePhone,
        details: [
          {'label': 'Verified Phone', 'value': effectivePhone},
        ],
      );
    } catch (_) {}
  }
}
