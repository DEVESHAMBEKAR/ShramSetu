import '../../../../core/models/identity_verification_models.dart';
import '../../../../core/repositories/i_user_repository.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../features/customer/data/models/customer_profile.dart';

class MockUserRepository implements IUserRepository {
  final Map<String, Map<String, dynamic>> _mockUsers = {};
  final Map<String, List<Map<String, dynamic>>> _mockAddresses = {};
  int _addrCounter = 1;

  MockUserRepository() {
    _seedDefaultMockData();
  }

  void _seedDefaultMockData() {
    // 1. Priya Sharma (9876543210) - Pune District
    _mockUsers['mock_customer_01'] = {
      'id': 'mock_customer_01',
      'role': 'CUSTOMER',
      'phone': '9876543210',
      'email': 'priya.sharma@shramsetu.in',
      'email_verified': true,
      'phone_verified': true,
      'full_name': 'Priya Sharma',
      'avatar_url': null,
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
    };
    _mockAddresses['mock_customer_01'] = [
      {
        'id': 'mock_addr_01',
        'user_id': 'mock_customer_01',
        'label': 'Home',
        'address_line': '45 Deccan Gymkhana Road',
        'area': 'Deccan',
        'city': 'Pune',
        'district': 'Pune',
        'state': 'Maharashtra',
        'postal_code': '411004',
        'is_default': true,
        'latitude': 18.5173,
        'longitude': 73.8415,
        'federation_id': '11111111-0000-0000-0000-000000000001',
      }
    ];

    // 2. Rajesh Patil (9823145890) - Pune District
    _mockUsers['mock_customer_02'] = {
      'id': 'mock_customer_02',
      'role': 'CUSTOMER',
      'phone': '9823145890',
      'email': 'rajesh.patil@shramsetu.in',
      'email_verified': true,
      'phone_verified': true,
      'full_name': 'Rajesh Patil',
      'avatar_url': null,
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
    };
    _mockAddresses['mock_customer_02'] = [
      {
        'id': 'mock_addr_02',
        'user_id': 'mock_customer_02',
        'label': 'Home',
        'address_line': '12 Mayur Colony, Kothrud',
        'area': 'Kothrud',
        'city': 'Pune',
        'district': 'Pune',
        'state': 'Maharashtra',
        'postal_code': '411038',
        'is_default': true,
        'latitude': 18.5074,
        'longitude': 73.8077,
        'federation_id': '11111111-0000-0000-0000-000000000001',
      }
    ];

    // 3. Worker: Rahul Patil
    _mockUsers['mock_worker_01'] = {
      'id': 'mock_worker_01',
      'role': 'WORKER',
      'phone': '9800012345',
      'email': 'rahul.patil@shramsetu.in',
      'email_verified': true,
      'phone_verified': true,
      'full_name': 'Rahul Patil',
      'avatar_url': null,
      'federation_id': '11111111-0000-0000-0000-000000000001',
      'federation_name': 'Pune District Labour Cooperative Federation',
    };
    _mockUsers['mock-worker-id'] = _mockUsers['mock_worker_01']!;

    // 4. Admin: Federation Administrator
    _mockUsers['mock_admin_01'] = {
      'id': 'mock_admin_01',
      'role': 'ADMIN',
      'phone': '9811122233',
      'email': 'admin@shramsetu.in',
      'full_name': 'Devendra Ambdekar (Federation Admin)',
      'avatar_url': null,
      'federation_id': '11111111-0000-0000-0000-000000000001',
    };
    _mockUsers['mock-admin-id'] = _mockUsers['mock_admin_01']!;
  }

  @override
  Future<String?> getUserRole(String userId) async {
    return _mockUsers[userId]?['role'] as String?;
  }

  @override
  Future<String?> getUserRoleByPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    for (final entry in _mockUsers.entries) {
      final p = (entry.value['phone'] as String? ?? '').replaceAll(RegExp(r'\D'), '');
      if (p.isNotEmpty && clean.isNotEmpty) {
        if (p == clean || (p.endsWith(clean) && clean.length >= 10) || (clean.endsWith(p) && p.length >= 10)) {
          return entry.value['role'] as String?;
        }
      }
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    if (_mockUsers.containsKey(userId)) {
      return _mockUsers[userId];
    }
    for (final entry in _mockUsers.entries) {
      if (entry.key == userId || entry.value['id'] == userId) {
        return entry.value;
      }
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
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    String targetId = userId;
    Map<String, dynamic>? existing = _mockUsers[userId];
    if (existing == null) {
      for (final entry in _mockUsers.entries) {
        final p = (entry.value['phone'] as String? ?? '').replaceAll(RegExp(r'\D'), '');
        if (p == cleanPhone) {
          targetId = entry.key;
          existing = entry.value;
          break;
        }
      }
    }

    String? fedName;
    if (federationId != null && federationId.isNotEmpty) {
      fedName = FederationModel.resolveFederation(federationId: federationId).name;
    }

    if (existing != null) {
      final existingName = existing['full_name'] as String?;
      _mockUsers[targetId] = {
        ...existing,
        'phone': phone,
        if (fullName != null && fullName.isNotEmpty)
          'full_name': fullName
        else if (existingName == null || existingName.isEmpty)
          'full_name': 'User ${phone.length >= 4 ? phone.substring(phone.length - 4) : phone}',
        if (federationId != null) 'federation_id': federationId,
        if (fedName != null) 'federation_name': fedName,
      };
    } else {
      _mockUsers[userId] = {
        'id': userId,
        'role': role,
        'phone': phone,
        'full_name': fullName ?? 'User ${phone.length >= 4 ? phone.substring(phone.length - 4) : phone}',
        'avatar_url': null,
        if (federationId != null) 'federation_id': federationId,
        if (fedName != null) 'federation_name': fedName,
      };
    }
  }

  @override
  Future<CustomerProfile?> getCustomerProfile(String userId) async {
    Map<String, dynamic>? user = _mockUsers[userId];
    String targetId = userId;

    if (user == null) {
      // Check pre-seeded fallback
      if (userId == 'mock_customer_01' || userId == 'mock_user_id') {
        user = _mockUsers['mock_customer_01'];
        targetId = 'mock_customer_01';
      } else if (userId == 'mock_customer_02') {
        user = _mockUsers['mock_customer_02'];
        targetId = 'mock_customer_02';
      }
    }

    if (user == null) {
      return null;
    }

    final addrs = _mockAddresses[targetId] ?? [];
    CustomerAddress? defaultAddr;
    if (addrs.isNotEmpty) {
      final defRow = addrs.firstWhere(
        (a) => a['is_default'] == true,
        orElse: () => addrs.first,
      );
      defaultAddr = CustomerAddress.fromMap(defRow);
    }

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
      _mockUsers[targetId] = {
        ...user,
        'federation_id': fedId,
        'federation_name': fedName,
      };
    } else {
      fedId = user['federation_id'] as String?;
      if (fedId != null && fedId.isNotEmpty) {
        final matched = FederationModel.findFederationForLocation(federationId: fedId);
        fedName = matched?.name;
      }
    }

    return CustomerProfile(
      id: targetId,
      fullName: user['full_name'] as String? ?? '',
      phone: user['phone'] as String? ?? '',
      email: user['email'] as String?,
      avatarUrl: user['avatar_url'] as String?,
      defaultAddress: defaultAddr,
      federationId: fedId,
      federationName: fedName,
    );
  }

  @override
  Future<CustomerProfile?> getCustomerProfileByPhone(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    for (final entry in _mockUsers.entries) {
      final p = (entry.value['phone'] as String? ?? '').replaceAll(RegExp(r'\D'), '');
      if (p.endsWith(cleanPhone) || cleanPhone.endsWith(p)) {
        return getCustomerProfile(entry.key);
      }
    }
    return null;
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
    final user = _mockUsers[userId] ?? {};
    String? fedName;
    if (federationId != null && federationId.isNotEmpty) {
      final matched = FederationModel.findFederationForLocation(federationId: federationId);
      fedName = matched?.name;
    }

    _mockUsers[userId] = {
      ...user,
      'id': userId,
      'full_name': fullName.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (avatarUrl != null) 'avatar_url': avatarUrl,
      'federation_id': federationId,
      'federation_name': fedName,
    };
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
    final targetFed = FederationModel.findFederationForLocation(
      federationId: federationId,
      district: district,
      city: city,
      state: state,
      location: area,
      address: addressLine,
    );

    final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
    _mockUsers[userId] = {
      ...user,
      'federation_id': targetFed?.id,
      'federation_name': targetFed?.name,
    };

    return targetFed?.id;
  }

  @override
  Future<bool> isProfileComplete(String userId) async {
    if (userId.isNotEmpty &&
        LocalStorageService.getBool('customer_is_complete_$userId') == true) {
      return true;
    }
    final profile = await getCustomerProfile(userId);
    return profile?.isComplete ?? false;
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
    final isFirst = (_mockAddresses[userId] ?? []).isEmpty;
    final effectiveDistrict = (district != null && district.trim().isNotEmpty) ? district.trim() : city.trim();

    // Auto-resolve federation from location
    final resolvedFed = FederationModel.findFederationForLocation(
      federationId: federationId,
      district: effectiveDistrict,
      city: city.trim(),
      state: state.trim(),
      location: area.trim(),
      address: addressLine.trim(),
      pincode: postalCode.trim(),
    );

    final addr = {
      'id': 'mock_addr_${DateTime.now().microsecondsSinceEpoch}_${_addrCounter++}',
      'user_id': userId,
      'label': label ?? 'Home',
      'address_line': addressLine,
      'area': area,
      'city': city,
      'district': effectiveDistrict,
      'state': state,
      'postal_code': postalCode,
      'is_default': isFirst,
      'federation_id': resolvedFed?.id,
      'latitude': latitude,
      'longitude': longitude,
    };
    _mockAddresses[userId] = [...(_mockAddresses[userId] ?? []), addr];

    // Automatically synchronize the customer's assigned cooperative federation
    final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
    _mockUsers[userId] = {
      ...user,
      'federation_id': resolvedFed?.id,
      'federation_name': resolvedFed?.name,
    };

    return CustomerAddress.fromMap(addr);
  }

  @override
  Future<CustomerAddress?> getDefaultAddress(String userId) async {
    final addrs = _mockAddresses[userId] ?? [];
    if (addrs.isEmpty) return null;
    final def = addrs.firstWhere(
      (a) => a['is_default'] == true,
      orElse: () => addrs.first,
    );
    return CustomerAddress.fromMap(def);
  }

  @override
  Future<List<CustomerAddress>> getUserAddresses(String userId) async {
    final addrs = _mockAddresses[userId] ?? [];
    return addrs.map((a) => CustomerAddress.fromMap(a)).toList();
  }

  @override
  Future<void> setDefaultAddress({required String userId, required String addressId}) async {
    final addrs = _mockAddresses[userId] ?? [];
    CustomerAddress? matchedDefault;
    _mockAddresses[userId] = addrs.map((a) {
      final copy = Map<String, dynamic>.from(a);
      final isDef = (copy['id'] == addressId);
      copy['is_default'] = isDef;
      if (isDef) matchedDefault = CustomerAddress.fromMap(copy);
      return copy;
    }).toList();

    if (matchedDefault != null) {
      final resolved = FederationModel.findFederationForLocation(
        federationId: matchedDefault!.federationId,
        district: matchedDefault!.district,
        city: matchedDefault!.city,
        state: matchedDefault!.state,
        location: matchedDefault!.area,
        address: matchedDefault!.addressLine,
        pincode: matchedDefault!.postalCode,
      );
      final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
      _mockUsers[userId] = {
        ...user,
        'federation_id': resolved?.id,
        'federation_name': resolved?.name,
      };
    }
  }

  @override
  Future<void> deleteAddress({required String userId, required String addressId}) async {
    final addrs = _mockAddresses[userId] ?? [];
    _mockAddresses[userId] = addrs.where((a) => a['id'] != addressId).toList();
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

    final addrs = _mockAddresses[userId] ?? [];
    bool isDefault = false;
    _mockAddresses[userId] = addrs.map((a) {
      if (a['id'] == addressId) {
        final copy = Map<String, dynamic>.from(a);
        copy['address_line'] = addressLine;
        copy['area'] = area;
        copy['city'] = city;
        copy['district'] = effectiveDistrict;
        copy['state'] = state;
        copy['postal_code'] = postalCode;
        copy['federation_id'] = resolvedFed?.id;
        if (latitude != null) copy['latitude'] = latitude;
        if (longitude != null) copy['longitude'] = longitude;
        if (copy['is_default'] == true) isDefault = true;
        return copy;
      }
      return a;
    }).toList();

    if (isDefault) {
      final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
      _mockUsers[userId] = {
        ...user,
        'federation_id': resolvedFed?.id,
        'federation_name': resolvedFed?.name,
      };
    }
  }

  @override
  Future<Map<String, dynamic>?> findUserByEmail(String email) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty || clean.endsWith('@shramsetu.internal')) return null;
    final matches = <Map<String, dynamic>>[];
    for (final entry in _mockUsers.entries) {
      final rowEmail = (entry.value['email'] as String? ?? '').trim().toLowerCase();
      if (rowEmail == clean) {
        matches.add(Map<String, dynamic>.from(entry.value));
      }
    }
    if (matches.isEmpty) return null;
    matches.sort((a, b) {
      int score(Map<String, dynamic> r) {
        final hasPhone = PhoneNumberUtil.cleanIndianPhone(r['phone']?.toString() ?? '').length == 10;
        final phoneVerified = r['phone_verified'] == true;
        final emailVerified = r['email_verified'] == true;
        int s = 0;
        if (hasPhone && phoneVerified) {
          s -= 100;
        } else if (hasPhone) {
          s -= 50;
        }
        if (emailVerified) s -= 20;
        return s;
      }

      return score(a).compareTo(score(b));
    });
    return matches.first;
  }

  @override
  Future<Map<String, dynamic>?> findUserByPhone(String phone) async {
    final clean = PhoneNumberUtil.cleanIndianPhone(phone);
    if (clean.isEmpty) return null;
    for (final entry in _mockUsers.entries) {
      final p = PhoneNumberUtil.cleanIndianPhone(entry.value['phone'] as String? ?? '');
      if (p.isNotEmpty && p == clean) {
        return Map<String, dynamic>.from(entry.value);
      }
    }
    return null;
  }

  @override
  Future<String?> getUserRoleByEmail(String email) async {
    final found = await findUserByEmail(email);
    return found?['role']?.toString().trim().toUpperCase();
  }

  @override
  Future<IdentityVerificationStatus> getIdentityVerificationStatus(String userId) async {
    final user = _mockUsers[userId] ?? {};
    final email = (user['email'] as String?)?.trim();
    final phone = (user['phone'] as String?)?.trim();
    final cleanPhone = phone != null ? PhoneNumberUtil.cleanIndianPhone(phone) : '';
    final cleanEmail = (email ?? '').trim().toLowerCase();

    final emailVerified = user['email_verified'] == true ||
        (cleanEmail.isNotEmpty &&
            LocalStorageService.getBool('verified_email_${userId}_$cleanEmail') == true);
    final phoneVerified = user['phone_verified'] == true ||
        (cleanPhone.length == 10 &&
            LocalStorageService.getBool('verified_phone_${userId}_$cleanPhone') == true);

    return IdentityVerificationStatus(
      userId: userId,
      role: user['role']?.toString(),
      fullName: user['full_name']?.toString(),
      email: email,
      phone: phone,
      emailVerified: emailVerified,
      phoneVerified: phoneVerified,
    );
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
    final stub = _mockUsers[stubUserId];
    if (stub == null) return;

    final stubPhone = PhoneNumberUtil.cleanIndianPhone(stub['phone'] as String? ?? '');
    final targetPhone = PhoneNumberUtil.cleanIndianPhone(
      _mockUsers[targetUserId]?['phone'] as String? ?? '',
    );
    if (stubPhone.length == 10 && stubPhone != targetPhone) {
      throw Exception('This email address is already linked to another account.');
    }

    if ((stub['email']?.toString().trim().toLowerCase() ?? '') == cleanEmail) {
      if (stubPhone.isEmpty) {
        _mockUsers.remove(stubUserId);
      } else {
        _mockUsers[stubUserId] = {
          ...stub,
          'email': null,
          'email_verified': false,
        };
      }
    }
  }

  @override
  Future<void> markEmailVerified({required String userId, required String email}) async {
    final cleanEmail = email.trim().toLowerCase();
    final existingOwner = await findUserByEmail(cleanEmail);
    if (existingOwner != null && existingOwner['id']?.toString() != userId) {
      final stubId = existingOwner['id']?.toString() ?? '';
      final stubPhone = PhoneNumberUtil.cleanIndianPhone(existingOwner['phone'] as String? ?? '');
      final targetPhone = PhoneNumberUtil.cleanIndianPhone(
        _mockUsers[userId]?['phone'] as String? ?? '',
      );
      if (stubPhone.length == 10 && stubPhone != targetPhone) {
        throw Exception('This email address is already linked to another account.');
      }
      await releaseUnclaimedEmailStub(
        stubUserId: stubId,
        targetUserId: userId,
        email: cleanEmail,
      );
    }
    final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
    _mockUsers[userId] = {
      ...user,
      'email': cleanEmail,
      'email_verified': true,
    };
    LocalStorageService.setBool('verified_email_${userId}_$cleanEmail', true);
  }

  @override
  Future<void> markPhoneVerified({required String userId, required String phone}) async {
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(phone);
    final effectivePhone = cleanPhone.length == 10 ? cleanPhone : phone.trim();
    final existingOwner = await findUserByPhone(effectivePhone);
    if (existingOwner != null && existingOwner['id']?.toString() != userId) {
      throw Exception('This mobile number is already linked to another account.');
    }
    final user = _mockUsers[userId] ?? {'id': userId, 'role': 'CUSTOMER'};
    _mockUsers[userId] = {
      ...user,
      'phone': effectivePhone,
      'phone_verified': true,
    };
    if (cleanPhone.length == 10) {
      LocalStorageService.setBool('verified_phone_${userId}_$cleanPhone', true);
    }
  }
}
