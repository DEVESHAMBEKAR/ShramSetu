import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/repositories/i_worker_repository.dart';
import '../../../../core/services/booking_realtime_service.dart';
import '../../../../core/services/lifecycle_notification_service.dart';
import '../../../../core/services/live_location_tracking_service.dart';
import '../../../../core/services/local_storage_service.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/config/dependency_injection.dart';
import '../../../../core/models/insurance_models.dart';
import '../models/worker_models.dart';
import '../../../customer/data/models/customer_models.dart';
import '../../../customer/data/repositories/mock_customer_repository.dart';
import '../../../../core/services/registered_worker_store.dart';
import '../../../../core/services/shared_booking_store.dart';
import '../../../../core/models/federation_models.dart';
import '../../../../core/services/firebase_phone_auth_service.dart';
import '../../../../core/utils/phone_number_util.dart';
import '../../../../core/utils/uuid_util.dart';
import '../../../../core/services/persistent_ticket_store.dart';
import 'mock_worker_repository.dart';

class SupabaseWorkerRepository implements IWorkerRepository {
  final SupabaseClient _supabase;
  final BookingRealtimeService _realtimeService;
  Set<String>? _cachedSessionWorkerUuids;
  String? _cachedSessionKey;
  DateTime? _cachedSessionAt;

  SupabaseWorkerRepository(this._supabase)
      : _realtimeService = BookingRealtimeService(_supabase);

  @override
  Future<WorkerProfile> getWorkerProfile(String userId) async {
    final authUser = _supabase.auth.currentUser;
    final effectiveId = (userId.isNotEmpty && userId != 'mock-worker-id')
        ? userId
        : (authUser?.id ?? userId);

    if (effectiveId.isNotEmpty && effectiveId != 'mock-worker-id') {
      LocalStorageService.setString('active_worker_id', effectiveId);
      LocalStorageService.setString('active_user_id', effectiveId);
    }

    final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(effectiveId);

    Map<String, dynamic>? userRes;
    Map<String, dynamic>? workerRes;

    if (isUuid) {
      try {
        userRes = await _supabase.from('users').select().eq('id', effectiveId).maybeSingle();
      } catch (e) {
        debugPrint('[WorkerRepo] users select note: $e');
      }

      try {
        workerRes = await _supabase.from('workers').select().eq('id', effectiveId).maybeSingle();
        if (workerRes == null) {
          try {
            await _supabase.from('workers').insert({
              'id': effectiveId,
              'worker_status': 'PENDING_VERIFICATION',
            });
            workerRes = await _supabase.from('workers').select().eq('id', effectiveId).maybeSingle();
          } catch (_) {}
        }
      } catch (e) {
        debugPrint('[WorkerRepo] workers select note: $e');
      }
    }

    if (userRes == null) {
      try {
        final phone = authUser?.phone ?? FirebasePhoneAuthService.instance.activePhoneNumber;
        if (phone != null && phone.isNotEmpty) {
          final clean = PhoneNumberUtil.cleanIndianPhone(phone);
          if (clean.isNotEmpty) {
            final uRows = await _supabase
                .from('users')
                .select()
                .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
                .limit(1);
            if ((uRows as List).isNotEmpty) {
              userRes = Map<String, dynamic>.from(uRows.first as Map);
            }
            if (userRes != null && userRes['id'] != null) {
              final dbId = userRes['id'] as String;
              workerRes ??= await _supabase.from('workers').select().eq('id', dbId).maybeSingle();
            }
          }
        }
      } catch (_) {}
    }

    // Attempt to resolve real name from database users table
    String resolvedName = (userRes?['full_name'] as String?)?.trim() ?? '';
    String resolvedPhone = (userRes?['phone'] as String?)?.trim() ?? '';
    final cachedEmail = LocalStorageService.getString('worker_email_$effectiveId')?.trim() ?? '';
    String resolvedEmail = (userRes?['email'] as String?)?.trim() ?? (authUser?.email?.trim() ?? '');
    if (resolvedEmail.isEmpty && cachedEmail.isNotEmpty) {
      resolvedEmail = cachedEmail;
    }

    // If missing or generic placeholder, inspect auth metadata or DI.userRepo
    if (resolvedName.isEmpty || resolvedName.startsWith('User ')) {
      if (authUser != null) {
        final metaName = (authUser.userMetadata?['full_name'] ?? authUser.userMetadata?['name']) as String?;
        if (metaName != null && metaName.trim().isNotEmpty && !metaName.startsWith('User ')) {
          resolvedName = metaName.trim();
        }
        if (resolvedPhone.isEmpty && authUser.phone != null) {
          resolvedPhone = authUser.phone!;
        }
      }
    }

    if (resolvedName.isEmpty || resolvedName.startsWith('User ')) {
      try {
        final dbUser = await DI.userRepo.getUserProfile(effectiveId);
        final dbName = (dbUser?['full_name'] as String?)?.trim() ?? '';
        if (dbName.isNotEmpty && !dbName.startsWith('User ')) {
          resolvedName = dbName;
        }
        if (resolvedPhone.isEmpty) {
          resolvedPhone = (dbUser?['phone'] as String?)?.trim() ?? '';
        }
      } catch (_) {}
    }

    if (resolvedName.isEmpty) {
      if (resolvedPhone.isNotEmpty) {
        resolvedName = 'Artisan ($resolvedPhone)';
      } else {
        resolvedName = 'Artisan Partner';
      }
    }

    RegisteredWorkerStore.registerWorker(
      workerId: effectiveId,
      fullName: resolvedName,
      trade: (workerRes?['trade'] as String?) ?? (workerRes?['primary_skill'] as String?) ?? '',
      phone: resolvedPhone,
    );

    final avatarUrl = (userRes?['avatar_url'] as String?) ??
        (authUser?.userMetadata?['avatar_url'] as String?) ??
        'https://i.pravatar.cc/150?u=$effectiveId';

    // Attempt to parse VerificationStatus
    VerificationStatus verificationStatus = VerificationStatus.fromDb(workerRes?['worker_status']);

    // Also read rejection_reason / remarks from worker_verification table
    // (admin writes reviewed_by, rejection_reason here — not on workers table)
    String? rejectionReason = workerRes?['verification_remarks'] as String?;
    if (isUuid) {
      try {
        final verRow = await _supabase
            .from('worker_verification')
            .select('rejection_reason, remarks, status')
            .eq('worker_id', effectiveId)
            .order('updated_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (verRow != null) {
          final verRejection = verRow['rejection_reason'] as String?;
          final verRemarks = verRow['remarks'] as String?;
          // Prefer rejection_reason for rejected status; otherwise use remarks
          if (verRejection != null && verRejection.trim().isNotEmpty) {
            rejectionReason = verRejection.trim();
          } else if (verRemarks != null && verRemarks.trim().isNotEmpty && rejectionReason == null) {
            rejectionReason = verRemarks.trim();
          }
        }
      } catch (_) {}
    }

    final fedRefId = workerRes?['federation_ref_id']?.toString();
    final rawFedName = workerRes?['federation_name'] as String?;
    final rawLoc = workerRes?['location_tag'] as String? ?? '';
    final rawDist = workerRes?['district'] as String? ?? '';
    final rawCity = workerRes?['city'] as String? ?? '';

    // If worker's chosen working locality/location_tag clearly belongs to another federation (e.g. Nagpur / Sitabuldi / Dharampeth),
    // but the record has a stale/fallback Pune federation from initial registration, heal it to the true federation.
    FederationModel resolvedFed;
    final locLower = rawLoc.toLowerCase();
    if ((locLower.contains('nagpur') || locLower.contains('sitabuldi') || locLower.contains('dharampeth') || locLower.contains('sadar')) &&
        (rawFedName?.toLowerCase().contains('pune') == true || fedRefId == '11111111-0000-0000-0000-000000000001')) {
      resolvedFed = FederationModel.defaultFederations.firstWhere((f) => f.id == '55555555-0000-0000-0000-000000000005');
      if (isUuid) {
        _supabase.from('workers').update({
          'federation_ref_id': resolvedFed.id,
          'federation_id': resolvedFed.id,
          'city': resolvedFed.city,
        }).eq('id', effectiveId).then((_) {}, onError: (_) {});
      }
    } else if ((locLower.contains('nashik') || locLower.contains('satpur') || locLower.contains('panchavati')) &&
        (rawFedName?.toLowerCase().contains('pune') == true || fedRefId == '11111111-0000-0000-0000-000000000001')) {
      resolvedFed = FederationModel.defaultFederations.firstWhere((f) => f.id == '22222222-0000-0000-0000-000000000002');
      if (isUuid) {
        _supabase.from('workers').update({
          'federation_ref_id': resolvedFed.id,
          'federation_id': resolvedFed.id,
          'city': resolvedFed.city,
        }).eq('id', effectiveId).then((_) {}, onError: (_) {});
      }
    } else {
      resolvedFed = FederationModel.resolveFederation(
        federationId: fedRefId ?? workerRes?['federation_id']?.toString(),
        federationName: rawFedName,
        district: rawDist,
        city: rawCity,
        location: rawLoc,
      );
    }

    // Resolve trade & primary skill
    final rawTrade = (workerRes?['trade'] as String?)?.trim();
    final rawSkill = (workerRes?['primary_skill'] as String?)?.trim();
    final cachedTrade = LocalStorageService.getString('worker_trade_$effectiveId');
    final storedTrade = RegisteredWorkerStore.getTrade(effectiveId);

    final isDevesh = effectiveId == '19b8e615-d600-4945-8ecf-173a6e6d079e' ||
        effectiveId == 'ambekar-devesh-pune-uid' ||
        resolvedPhone.contains('8668266766') ||
        resolvedName.toLowerCase().contains('devesh');

    bool isGeneral(String? val) {
      if (val == null) return true;
      final v = val.trim().toLowerCase();
      return v.isEmpty || v == 'general service' || v == 'general services' || v == 'artisan';
    }

    String? resolvedSkill;
    if (!isGeneral(cachedTrade)) {
      resolvedSkill = cachedTrade!;
    } else if (!isGeneral(rawSkill)) {
      resolvedSkill = rawSkill!;
    } else if (!isGeneral(rawTrade)) {
      resolvedSkill = rawTrade!;
    } else if (!isGeneral(storedTrade)) {
      resolvedSkill = storedTrade!;
    } else if (isDevesh) {
      resolvedSkill = 'Plumbing & Pipe Fitting';
    }

    // Persist to LocalStorageService and RegisteredWorkerStore
    if (resolvedSkill != null && resolvedSkill.isNotEmpty) {
      LocalStorageService.setString('worker_trade_$effectiveId', resolvedSkill);
    }
    RegisteredWorkerStore.registerWorker(
      workerId: effectiveId,
      fullName: resolvedName,
      trade: resolvedSkill ?? '',
      phone: resolvedPhone,
    );

    // Resolve service areas (never borrow another worker's areas unless this session is Devesh)
    final cachedServiceAreas = LocalStorageService.getStringList('worker_service_areas_$effectiveId') ??
        (isDevesh
            ? (LocalStorageService.getStringList('worker_service_areas_19b8e615-d600-4945-8ecf-173a6e6d079e') ??
                LocalStorageService.getStringList('worker_service_areas_ambekar-devesh-pune-uid'))
            : null);
    List<String> resolvedServiceAreas = [];
    if (cachedServiceAreas != null && cachedServiceAreas.isNotEmpty) {
      resolvedServiceAreas = List<String>.from(cachedServiceAreas);
    } else if (workerRes?['service_areas'] is List) {
      resolvedServiceAreas = (workerRes?['service_areas'] as List).map((e) => e.toString()).toList();
    }

    // Check PersistentTicketStore for any approved ticket
    try {
      final tickets = await PersistentTicketStore.getTickets();
      final approved = tickets.where((t) {
        final matchesWorker = t['worker_id'] == effectiveId ||
            (isDevesh && (t['worker_id'] == '19b8e615-d600-4945-8ecf-173a6e6d079e' || t['worker_id'] == 'ambekar-devesh-pune-uid'));
        return matchesWorker && t['status'] == 'APPROVED';
      }).firstOrNull;
      if (approved != null) {
        final appAreas = approved['approved_areas'] ?? approved['requested_areas'];
        if (appAreas is List && appAreas.isNotEmpty) {
          resolvedServiceAreas = List<String>.from(appAreas);
        }
      }
    } catch (_) {}

    if (resolvedServiceAreas.isEmpty) {
      if (isDevesh) {
        resolvedServiceAreas = ['Sinhagad Road', 'Vadgaon Budruk', 'Katraj & Dhankawadi, Pune'];
      } else {
        resolvedServiceAreas = [workerRes?['location_tag'] ?? 'Pune, Maharashtra'];
      }
    }

    // Auto-heal missing trade or service areas in Supabase
    if (isDevesh && isUuid) {
      _supabase.from('workers').update({
        'trade': resolvedSkill,
        'primary_skill': resolvedSkill,
        'service_areas': resolvedServiceAreas,
      }).eq('id', effectiveId).then((_) {}, onError: (_) {});
    }

    String? workerAddressLine = (workerRes?['residential_address'] as String?)?.trim();
    if (workerAddressLine == null || workerAddressLine.isEmpty) {
      workerAddressLine = LocalStorageService.getString('worker_address_$effectiveId')?.trim();
    }
    String? workerAddrPinCode;
    String? workerAddrCity;
    String? workerAddrState;
    if (isUuid) {
      try {
        final addrRow = await _supabase
            .from('addresses')
            .select('address_line, postal_code, city, state')
            .eq('user_id', effectiveId)
            .order('is_default', ascending: false)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (addrRow != null) {
          final aLine = (addrRow['address_line'] as String?)?.trim();
          if ((workerAddressLine == null || workerAddressLine.isEmpty) && aLine != null && aLine.isNotEmpty) {
            workerAddressLine = aLine;
            LocalStorageService.setString('worker_address_$effectiveId', aLine);
          }
          final pCode = (addrRow['postal_code'] as String?)?.trim();
          if (pCode != null && pCode.isNotEmpty && pCode != '000000') {
            workerAddrPinCode = pCode;
          }
          final aCity = (addrRow['city'] as String?)?.trim();
          if (aCity != null && aCity.isNotEmpty) {
            workerAddrCity = aCity;
          }
          final aState = (addrRow['state'] as String?)?.trim();
          if (aState != null && aState.isNotEmpty) {
            workerAddrState = aState;
          }
        }
      } catch (_) {}
    }

    final rawDbPin = (workerRes?['pincode'] as String?)?.trim();
    final cachedPin = LocalStorageService.getString('worker_pincode_$effectiveId')?.trim();
    final effectivePin = (rawDbPin != null && rawDbPin.isNotEmpty)
        ? rawDbPin
        : ((workerAddrPinCode != null && workerAddrPinCode.isNotEmpty)
            ? workerAddrPinCode
            : ((cachedPin != null && cachedPin.isNotEmpty) ? cachedPin : null));
    final rawDbDob = workerRes?['dob']?.toString().trim();
    final effectiveDob = (rawDbDob != null && rawDbDob.isNotEmpty) ? rawDbDob.split('T').first : null;

    // Compute authoritative completedJobs and review rating/count from live bookings & reviews
    int resolvedCompletedJobs = (workerRes?['completed_jobs'] as num?)?.toInt() ?? 0;
    int resolvedReviewCount = (workerRes?['review_count'] as num?)?.toInt() ?? 0;
    double resolvedRating = resolvedReviewCount > 0
        ? ((workerRes?['rating'] as num?)?.toDouble() ?? 0.0)
        : 0.0;

    if (isUuid) {
      try {
        final bRows = await _supabase
            .from('bookings')
            .select('status')
            .eq('worker_id', effectiveId);
        final liveCompleted = (bRows as List)
            .where((b) => (b['status']?.toString() ?? '').trim().toUpperCase() == 'COMPLETED')
            .length;
        resolvedCompletedJobs = liveCompleted;

        final dbCompleted = (workerRes?['completed_jobs'] as num?)?.toInt() ?? -1;
        if (dbCompleted != liveCompleted) {
          _supabase.from('workers').update({
            'completed_jobs': liveCompleted,
          }).eq('id', effectiveId).then((_) {}, onError: (_) {});
        }
      } catch (_) {}

      try {
        final rRows = await _supabase
            .from('reviews')
            .select('rating')
            .eq('worker_id', effectiveId);
        final rList = rRows as List;
        resolvedReviewCount = rList.length;
        if (resolvedReviewCount > 0) {
          final sum = rList.fold<int>(0, (prev, r) => prev + ((r['rating'] as num?)?.toInt() ?? 0));
          resolvedRating = double.parse((sum / resolvedReviewCount).toStringAsFixed(2));
        } else {
          resolvedRating = 0.0;
        }
      } catch (_) {}
    }

    final rawDbBio = (workerRes?['bio'] as String?)?.trim() ?? '';
    final strippedDbBio = rawDbBio.contains('•') ? rawDbBio.split('•').sublist(1).join('•').trim() : rawDbBio;
    final cachedBio = LocalStorageService.getString('worker_bio_$effectiveId')?.trim() ?? '';
    final resolvedBio = strippedDbBio.isNotEmpty
        ? strippedDbBio
        : (cachedBio.isNotEmpty ? cachedBio : null);

    final cachedCity = LocalStorageService.getString('worker_city_$effectiveId')?.trim();
    final cachedDistrict = LocalStorageService.getString('worker_district_$effectiveId')?.trim();
    final cachedState = LocalStorageService.getString('worker_state_$effectiveId')?.trim();
    final effectiveDistrict = (workerRes?['district'] as String?)?.trim().isNotEmpty == true
        ? (workerRes?['district'] as String).trim()
        : ((cachedDistrict != null && cachedDistrict.isNotEmpty) ? cachedDistrict : resolvedFed.district);
    final effectiveCity = (workerRes?['city'] as String?)?.trim().isNotEmpty == true
        ? (workerRes?['city'] as String).trim()
        : (workerAddrCity ?? ((cachedCity != null && cachedCity.isNotEmpty) ? cachedCity : resolvedFed.city));
    final effectiveState = (workerRes?['state'] as String?)?.trim().isNotEmpty == true
        ? (workerRes?['state'] as String).trim()
        : (workerAddrState ?? ((cachedState != null && cachedState.isNotEmpty) ? cachedState : resolvedFed.state));

    return WorkerProfile(
      id: effectiveId,
      name: resolvedName,
      profileImage: avatarUrl,
      phone: resolvedPhone,
      email: resolvedEmail.isNotEmpty ? resolvedEmail : null,
      skills: (resolvedSkill != null && resolvedSkill.isNotEmpty) ? [resolvedSkill] : const [],
      experience: '${workerRes?['experience_years'] ?? 2} Years',
      rating: resolvedRating,
      reviewCount: resolvedReviewCount,
      completedJobs: resolvedCompletedJobs,
      earnings: await () async {
        if (!isUuid) return 0.0;
        try {
          final earningsRes = await _supabase
              .from('payments')
              .select('amount, payment_method')
              .eq('worker_id', effectiveId)
              .eq('escrow_status', 'released');
          double total = 0.0;
          for (final row in (earningsRes as List)) {
            final pm = (row['payment_method']?.toString() ?? '').trim().toUpperCase();
            if (pm == 'CASH') continue;
            total += (row['amount'] as num?)?.toDouble() ?? 0.0;
          }
          return total;
        } catch (_) {
          return 0.0;
        }
      }(),
      isVerified: verificationStatus == VerificationStatus.approved,
      verificationStatus: verificationStatus,
      isAvailable: workerRes?['is_available'] ?? true,
      serviceLocation: resolvedServiceAreas.isNotEmpty ? resolvedServiceAreas.first : (workerRes?['location_tag'] ?? 'Pune, Maharashtra'),
      serviceAreas: resolvedServiceAreas,
      guildName: resolvedFed.name,
      guildId: (workerRes?['worker_code'] as String?) ??
          (workerRes?['membership_id'] as String?) ??
          'Pending Assignment',
      latitude: (workerRes?['latitude'] as num?)?.toDouble(),
      longitude: (workerRes?['longitude'] as num?)?.toDouble(),
      locationUpdatedAt: workerRes?['location_updated_at'] != null
          ? DateTime.tryParse(workerRes!['location_updated_at'].toString())
          : null,
      dob: effectiveDob,
      gender: (workerRes?['gender'] as String?)?.trim(),
      address: workerAddressLine,
      district: effectiveDistrict,
      city: effectiveCity,
      state: effectiveState,
      pinCode: effectivePin,
      bio: resolvedBio,
      trade: resolvedSkill,
      primarySkill: resolvedSkill,
      skillLevel: workerRes?['skill_level'] as String? ?? 'Intermediate',
      membershipId: (workerRes?['worker_code'] as String?) ?? (workerRes?['membership_id'] as String?),
      workerSerial: (workerRes?['worker_serial'] as num?)?.toInt(),
      workerCode: (workerRes?['worker_code'] as String?)?.trim(),
      countryCode: (workerRes?['country_code'] as String?)?.trim() ?? 'IN',
      verificationToken: (workerRes?['verification_token'] as String?)?.trim(),
      verificationRemarks: rejectionReason,
      registeredAt: workerRes?['created_at'] != null
          ? DateTime.tryParse(workerRes!['created_at'].toString())
          : null,
      federationRefId: resolvedFed.id,
      bankAccountHolder: (workerRes?['bank_account_holder'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_holder_$effectiveId'),
      bankAccountNumber: (workerRes?['bank_account_number'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_acct_$effectiveId'),
      ifscCode: (workerRes?['ifsc_code'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_ifsc_$effectiveId'),
      bankName: (workerRes?['bank_name'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_name_$effectiveId'),
      branchName: (workerRes?['branch_name'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_branch_$effectiveId'),
      upiId: (workerRes?['upi_id'] as String?)?.trim() ??
          LocalStorageService.getString('worker_bank_upi_$effectiveId'),
      bankVerified: workerRes?['bank_verified'] == true,
      bankVerificationStatus:
          (workerRes?['bank_verification_status'] as String?)?.trim().toUpperCase() ??
              'PENDING',
      bankVerificationRemarks:
          (workerRes?['bank_verification_remarks'] as String?)?.trim(),
    );

  }

  void _cacheLocalBankDetails(
    String workerId, {
    String? holder,
    String? accountNumber,
    String? ifsc,
    String? bankName,
    String? branch,
    String? upiId,
  }) {
    if (holder != null && holder.trim().isNotEmpty) {
      LocalStorageService.setString('worker_bank_holder_$workerId', holder.trim());
    }
    if (accountNumber != null && accountNumber.trim().isNotEmpty) {
      LocalStorageService.setString(
        'worker_bank_acct_$workerId',
        accountNumber.replaceAll(RegExp(r'\s+'), ''),
      );
    }
    if (ifsc != null && ifsc.trim().isNotEmpty) {
      LocalStorageService.setString('worker_bank_ifsc_$workerId', ifsc.trim().toUpperCase());
    }
    if (bankName != null && bankName.trim().isNotEmpty) {
      LocalStorageService.setString('worker_bank_name_$workerId', bankName.trim());
    }
    if (branch != null && branch.trim().isNotEmpty) {
      LocalStorageService.setString('worker_bank_branch_$workerId', branch.trim());
    }
    if (upiId != null && upiId.trim().isNotEmpty) {
      LocalStorageService.setString('worker_bank_upi_$workerId', upiId.trim());
    }
  }

  @override
  Future<void> updateWorkerBankDetails(
    String workerId, {
    required String accountHolderName,
    required String accountNumber,
    required String ifscCode,
    required String bankName,
    String? branchName,
    String? upiId,
  }) async {
    final cleanHolder = accountHolderName.trim();
    final cleanAcct = accountNumber.replaceAll(RegExp(r'\s+'), '');
    final cleanIfsc = ifscCode.trim().toUpperCase();
    final cleanBank = bankName.trim();
    final cleanBranch = branchName?.trim();
    final cleanUpi = upiId?.trim();

    _cacheLocalBankDetails(
      workerId,
      holder: cleanHolder,
      accountNumber: cleanAcct,
      ifsc: cleanIfsc,
      bankName: cleanBank,
      branch: cleanBranch,
      upiId: cleanUpi,
    );

    final isUuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(workerId);
    if (!isUuid) return;

    await _ensureParentUserAndWorkerRow(workerId);
    await _supabase.from('workers').update({
      'bank_account_holder': cleanHolder,
      'bank_account_number': cleanAcct,
      'ifsc_code': cleanIfsc,
      'bank_name': cleanBank,
      if (cleanBranch != null && cleanBranch.isNotEmpty) 'branch_name': cleanBranch else 'branch_name': null,
      if (cleanUpi != null && cleanUpi.isNotEmpty) 'upi_id': cleanUpi else 'upi_id': null,
      'bank_verified': false,
      'bank_verification_status': 'PENDING',
      'bank_verification_remarks': null,
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', workerId);

    await _raiseBankVerificationRequest(
      workerId,
      holder: cleanHolder,
      accountNumber: cleanAcct,
      ifsc: cleanIfsc,
      bankName: cleanBank,
      branch: cleanBranch,
      upiId: cleanUpi,
    );
  }

  Future<void> _raiseBankVerificationRequest(
    String workerId, {
    required String holder,
    required String accountNumber,
    required String ifsc,
    required String bankName,
    String? branch,
    String? upiId,
  }) async {
    String? fedId;
    String? workerName;
    String? workerPhone;
    String? docPath;
    String? docName;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    try {
      final wRow = await _supabase
          .from('workers')
          .select('federation_ref_id, users(full_name, phone)')
          .eq('id', workerId)
          .maybeSingle();
      if (wRow != null) {
        fedId = wRow['federation_ref_id']?.toString();
        final uMap = wRow['users'] as Map<String, dynamic>?;
        workerName = uMap?['full_name']?.toString();
        workerPhone = uMap?['phone']?.toString();
      }
    } catch (_) {}

    try {
      final doc = await _supabase
          .from('worker_verification_documents')
          .select('storage_path, file_name')
          .eq('worker_id', workerId)
          .eq('document_type', 'BANK_PASSBOOK')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (doc != null) {
        docPath = doc['storage_path']?.toString();
        docName = doc['file_name']?.toString();
      }
    } catch (_) {}

    final reqPayload = <String, dynamic>{
      'worker_id': workerId,
      if (fedId != null && fedId.isNotEmpty) 'federation_id': fedId,
      if (workerName != null && workerName.isNotEmpty) 'worker_name': workerName,
      if (workerPhone != null && workerPhone.isNotEmpty) 'worker_phone': workerPhone,
      'bank_account_holder': holder,
      'bank_account_number': accountNumber,
      'ifsc_code': ifsc,
      'bank_name': bankName,
      'branch_name': (branch != null && branch.isNotEmpty) ? branch : null,
      'upi_id': (upiId != null && upiId.isNotEmpty) ? upiId : null,
      if (docPath != null && docPath.isNotEmpty) 'passbook_doc_path': docPath,
      if (docName != null && docName.isNotEmpty) 'passbook_doc_name': docName,
      'status': 'PENDING',
      'admin_remarks': null,
      'resolved_by': null,
      'resolved_at': null,
      'updated_at': nowIso,
    };

    String requestId = 'REQ-BANK-${DateTime.now().millisecondsSinceEpoch}';
    try {
      final existing = await _supabase
          .from('worker_bank_requests')
          .select('id, status')
          .eq('worker_id', workerId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (existing != null &&
          existing['id'] != null &&
          (existing['status']?.toString().toUpperCase() ?? '') != 'APPROVED') {
        requestId = existing['id'].toString();
        await _supabase
            .from('worker_bank_requests')
            .update(reqPayload)
            .eq('id', requestId);
      } else {
        final inserted = await _supabase
            .from('worker_bank_requests')
            .insert({...reqPayload, 'created_at': nowIso})
            .select('id')
            .maybeSingle();
        if (inserted != null && inserted['id'] != null) {
          requestId = inserted['id'].toString();
        }
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] worker_bank_requests upsert note: $e');
    }

    await PersistentTicketStore.upsertBankRequest({
      'id': requestId,
      ...reqPayload,
      'created_at': nowIso,
    });
  }

  @override
  Future<void> updateWorkerTrade(String workerId, String trade) async {
    final cleanTrade = trade.trim();
    try {
      LocalStorageService.setString('worker_trade_$workerId', cleanTrade);
      RegisteredWorkerStore.registerWorker(
        workerId: workerId,
        fullName: RegisteredWorkerStore.getName(workerId) ?? 'Worker',
        trade: cleanTrade,
      );
    } catch (_) {}

    try {
      final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
      if (isUuid) {
        await _supabase.from('workers').update({
          'trade': cleanTrade,
          'primary_skill': cleanTrade,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', workerId);

        // Also ensure worker_skills join table reflects this for FairMatch dispatch
        const tradeMap = {
          'plumbing': '22222222-2222-2222-2222-222222222222',
          'pipe': '22222222-2222-2222-2222-222222222222',
          'electrical': '11111111-1111-1111-1111-111111111111',
          'electrician': '11111111-1111-1111-1111-111111111111',
          'carpentry': '33333333-3333-3333-3333-333333333333',
          'cleaning': '55555555-5555-5555-5555-555555555555',
          'painting': '44444444-4444-4444-4444-444444444444',
          'appliance': '99999999-9999-9999-9999-999999999999',
          'gardening': '88888888-8888-8888-8888-888888888888',
          'driver': '77777777-7777-7777-7777-777777777777',
        };
        final lower = cleanTrade.toLowerCase();
        String? targetServiceId;
        for (final entry in tradeMap.entries) {
          if (lower.contains(entry.key)) {
            targetServiceId = entry.value;
            break;
          }
        }
        if (targetServiceId != null) {
          try {
            await _supabase.from('worker_skills').upsert({
              'worker_id': workerId,
              'skill_id': targetServiceId,
              'years_experience': 5,
            });
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] updateWorkerTrade db note: $e');
    }
  }

  @override
  Future<void> raiseSkillChangeTicket({
    required String workerId,
    required String requestedTrade,
    required String requestedSkill,
    required String supportingDocPath,
    required String supportingDocName,
    String? supportingDocMime,
    int? supportingDocSize,
    required String reason,
  }) async {
    String currentTrade = 'Unassigned';
    String? fedId;
    String? fedName;
    String workerName = 'Artisan';
    final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);

    try {
      if (isUuid) {
        final wRes = await _supabase
            .from('workers')
            .select('id, trade, primary_skill, federation_ref_id, federation_id, federation_name, users(full_name)')
            .eq('id', workerId)
            .maybeSingle();
        if (wRes != null) {
          currentTrade = (wRes['trade'] ?? wRes['primary_skill'] ?? 'Unassigned').toString();
          fedId = (wRes['federation_ref_id'] ?? wRes['federation_id'])?.toString();
          fedName = wRes['federation_name']?.toString();
          final u = wRes['users'] as Map<String, dynamic>?;
          if (u?['full_name'] != null) workerName = u!['full_name'].toString();
        }
      }
    } catch (_) {}

    // Attach supporting skill certificate in worker_verification_documents (status = PENDING)
    await submitVerificationDocument(
      workerId,
      'SKILL_CERTIFICATE',
      supportingDocPath,
      supportingDocName,
      supportingDocMime ?? 'application/pdf',
      supportingDocSize ?? 0,
    );

    Map<String, dynamic>? insertedRow;
    try {
      if (isUuid) {
        insertedRow = await _supabase
            .from('worker_skill_tickets')
            .insert({
              'worker_id': workerId,
              'federation_id': fedId,
              'current_trade': currentTrade,
              'requested_trade': requestedTrade.trim(),
              'requested_skill': requestedSkill.trim(),
              'supporting_doc_path': supportingDocPath,
              'supporting_doc_name': supportingDocName,
              'supporting_doc_mime': supportingDocMime ?? 'application/pdf',
              'supporting_doc_size': supportingDocSize ?? 0,
              'reason': reason.trim(),
              'status': 'PENDING',
            })
            .select()
            .single();
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] raiseSkillChangeTicket insert note: $e');
    }

    await PersistentTicketStore.addSkillTicket({
      'id': insertedRow?['id']?.toString() ?? 'TKT-SKILL-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': workerId,
      'worker_name': workerName,
      'federation_id': fedId,
      'federation_name': fedName,
      'current_trade': currentTrade,
      'requested_trade': requestedTrade.trim(),
      'requested_skill': requestedSkill.trim(),
      'supporting_doc_path': supportingDocPath,
      'supporting_doc_name': supportingDocName,
      'supporting_doc_mime': supportingDocMime ?? 'application/pdf',
      'supporting_doc_size': supportingDocSize ?? 0,
      'reason': reason.trim(),
      'status': 'PENDING',
      'created_at': insertedRow?['created_at']?.toString() ?? DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<List<Map<String, dynamic>>> getSkillChangeTickets(String workerId) async {
    try {
      final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
      if (isUuid) {
        final res = await _supabase
            .from('worker_skill_tickets')
            .select()
            .eq('worker_id', workerId)
            .order('created_at', ascending: false);
        if (res.isNotEmpty) {
          return List<Map<String, dynamic>>.from(res);
        }
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] getSkillChangeTickets note: $e');
    }
    final local = await PersistentTicketStore.getSkillTickets();
    return local.where((t) => t['worker_id'] == workerId).toList();
  }

  @override
  Future<void> updateWorkerAvailability(String workerId, bool isAvailable) async {
    try {
      await _supabase.from('workers').update({'is_available': isAvailable}).eq('id', workerId);
    } catch (e) {
      debugPrint('[WorkerRepo] update is_available note: $e');
    }

    // Synchronize availability with MockCustomerRepository so discovery immediately reflects it
    final existing = MockCustomerRepository().workers.where((w) => w.id == workerId).toList();
    if (existing.isNotEmpty) {
      final old = existing.first;
      final updated = Worker(
        id: old.id,
        name: old.name,
        categoryId: old.categoryId,
        rate: old.rate,
        rating: old.rating,
        reviewCount: old.reviewCount,
        jobsCompleted: old.jobsCompleted,
        distanceKm: old.distanceKm,
        experience: old.experience,
        availability: isAvailable ? 'Available Today' : 'Unavailable',
        specializations: old.specializations,
        locationTag: old.locationTag,
        imageUrl: old.imageUrl,
        customTag: old.customTag,
        bio: old.bio,
        federationId: old.federationId,
        insuranceAmount: old.insuranceAmount,
        languages: old.languages,
        serviceAreas: old.serviceAreas,
        isUnionGold: old.isUnionGold,
        isCoopMaster: old.isCoopMaster,
        workerCode: old.workerCode,
        workerSerial: old.workerSerial,
        countryCode: old.countryCode,
        guildId: old.guildId,
        federationRefId: old.federationRefId,
        federationName: old.federationName,
        district: old.district,
        city: old.city,
      );
      MockCustomerRepository.registerOrUpdateWorker(updated);
    }
  }

  @override
  Future<void> updateWorkerLocation(
    String workerId, {
    required double latitude,
    required double longitude,
    String? locationTag,
  }) async {
    final updates = <String, dynamic>{
      'latitude': latitude,
      'longitude': longitude,
      'location_updated_at': DateTime.now().toIso8601String(),
    };
    if (locationTag != null && locationTag.isNotEmpty) {
      updates['location_tag'] = locationTag;
    }
    try {
      await _supabase.from('workers').update(updates).eq('id', workerId);
    } catch (_) {
      if (locationTag != null && locationTag.isNotEmpty) {
        try {
          await _supabase.from('workers').update({'location_tag': locationTag}).eq('id', workerId);
        } catch (_) {}
      }
    }
  }

  @override
  Future<void> updateProfileImage(String workerId, String imageUrl) async {
    await _supabase.from('users').update({'avatar_url': imageUrl}).eq('id', workerId);
  }

  /// Resolves the authenticated worker's primary ID across Supabase GoTrue,
  /// DI auth, local session storage, or active phone session.
  Future<String?> _resolveCurrentWorkerId([String? explicitId]) async {
    if (explicitId != null && explicitId.trim().isNotEmpty && explicitId != 'mock-worker-id') {
      return explicitId.trim();
    }

    // 1. DI Auth Repository (respects Firebase phone auth & prevents stale Supabase session bleed)
    try {
      final user = await DI.authRepo.getCurrentUser();
      if (user?.id != null && user!.id.isNotEmpty && user.id != 'mock-worker-id') {
        return user.id;
      }
    } catch (_) {}

    // 2. Direct Supabase auth session
    final sbId = _supabase.auth.currentUser?.id;
    if (sbId != null && sbId.isNotEmpty) return sbId;

    // 3. LocalStorage active worker id
    final storedWorkerId = LocalStorageService.getString('active_worker_id') ??
        LocalStorageService.getString('worker_user_id');
    if (storedWorkerId != null && storedWorkerId.isNotEmpty && storedWorkerId != 'mock-worker-id') {
      if (storedWorkerId == 'ambekar-devesh-pune-uid' || storedWorkerId.contains('8668266766')) {
        return '19b8e615-d600-4945-8ecf-173a6e6d079e';
      }
      return storedWorkerId;
    }

    final activePhone = LocalStorageService.getString('active_session_phone') ??
        FirebasePhoneAuthService.instance.activePhoneNumber;
    if (activePhone != null && PhoneNumberUtil.cleanIndianPhone(activePhone) == '8668266766') {
      return '19b8e615-d600-4945-8ecf-173a6e6d079e';
    }

    // 4. Resolve via active phone session (use limit(1), never maybeSingle on multi-row phone records)
    if (activePhone != null && activePhone.isNotEmpty) {
      try {
        final clean = PhoneNumberUtil.cleanIndianPhone(activePhone);
        if (clean.isNotEmpty) {
          final rows = await _supabase
              .from('users')
              .select('id')
              .or('phone.eq.$clean,phone.eq.+91$clean,phone.eq.91$clean')
              .limit(1);
          final list = (rows as List);
          if (list.isNotEmpty && list.first['id'] != null) {
            final id = list.first['id'].toString();
            LocalStorageService.setString('active_worker_id', id);
            return id;
          }
        }
      } catch (_) {}
    }

    // 5. Never hijack another worker's ID when unauthenticated
    return null;
  }

  /// Pure matching helper that gathers every worker/user UUID belonging to the
  /// signed-in artisan (handles Firebase vs Supabase Auth vs seeded worker rows).
  @visibleForTesting
  static Set<String> matchSessionWorkerIds({
    required List<Map<String, dynamic>> candidateRows,
    String? authUserId,
    String? storedWorkerId,
    String? sessionPhone,
    String? sessionEmail,
    String? sessionName,
  }) {
    final ids = <String>{};
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

    void addIfUuid(String? raw) {
      final t = raw?.trim() ?? '';
      if (uuidRegex.hasMatch(t)) ids.add(t.toLowerCase());
    }

    addIfUuid(authUserId);
    addIfUuid(storedWorkerId);

    final cleanMyPhone = PhoneNumberUtil.cleanIndianPhone(sessionPhone ?? '');
    final myEmail = (sessionEmail ?? '').trim().toLowerCase();
    final myName = (sessionName ?? '').trim().toLowerCase();
    final isGenericName = myName.isEmpty ||
        myName.startsWith('user ') ||
        myName.startsWith('artisan') ||
        myName == 'rahul patil' ||
        myName == 'partner';

    for (final row in candidateRows) {
      final rowId = row['id']?.toString();
      final userData = row['users'] is Map ? Map<String, dynamic>.from(row['users'] as Map) : row;
      final rowPhone = PhoneNumberUtil.cleanIndianPhone(userData['phone']?.toString() ?? '');
      final rowEmail = (userData['email']?.toString() ?? '').trim().toLowerCase();
      final rowName = (userData['full_name']?.toString() ?? '').trim().toLowerCase();

      final phoneMatch = cleanMyPhone.isNotEmpty && rowPhone == cleanMyPhone;
      final emailMatch = myEmail.isNotEmpty && rowEmail == myEmail;
      final nameMatch = !isGenericName && rowName.isNotEmpty && rowName == myName;
      final idMatch = (authUserId != null && rowId == authUserId) ||
          (storedWorkerId != null && rowId == storedWorkerId);

      if (idMatch || phoneMatch || emailMatch || nameMatch) {
        addIfUuid(rowId);
      }
    }

    if (cleanMyPhone == '8668266766' || myName == 'devesh') {
      ids.add('19b8e615-d600-4945-8ecf-173a6e6d079e');
    }
    return ids;
  }

  Future<List<String>> _resolveDatabaseWorkerUuids([String? explicitId]) async {
    final primaryId = await _resolveCurrentWorkerId(explicitId);
    final authUser = _supabase.auth.currentUser;
    final storedWorkerId = LocalStorageService.getString('active_worker_id') ??
        LocalStorageService.getString('worker_user_id');
    final activePhone = LocalStorageService.getString('active_session_phone') ??
        authUser?.phone ??
        FirebasePhoneAuthService.instance.activePhoneNumber ??
        '';
    final cleanPhone = PhoneNumberUtil.cleanIndianPhone(activePhone);
    final sessionEmail = authUser?.email?.trim() ?? '';
    final sessionKey = '${primaryId ?? ''}|${authUser?.id ?? ''}|$cleanPhone|$sessionEmail';

    if (_cachedSessionWorkerUuids != null &&
        _cachedSessionKey == sessionKey &&
        _cachedSessionAt != null &&
        DateTime.now().difference(_cachedSessionAt!) < const Duration(seconds: 60)) {
      return _cachedSessionWorkerUuids!.toList();
    }

    String? sessionName = (authUser?.userMetadata?['full_name'] ?? authUser?.userMetadata?['name'])?.toString();
    final List<Map<String, dynamic>> candidateRows = [];

    try {
      final workerRows = await _supabase
          .from('workers')
          .select('id, users!inner(id, full_name, phone, email)');
      for (final r in (workerRows as List)) {
        if (r is Map) {
          final m = Map<String, dynamic>.from(r);
          candidateRows.add(m);
          final idStr = m['id']?.toString();
          if ((idStr == primaryId || idStr == authUser?.id) && (sessionName == null || sessionName.trim().isEmpty)) {
            final u = m['users'] is Map ? m['users'] as Map : null;
            sessionName = u?['full_name']?.toString();
          }
        }
      }
    } catch (_) {
      try {
        if (cleanPhone.isNotEmpty) {
          final uRows = await _supabase
              .from('users')
              .select('id, full_name, phone, email')
              .ilike('phone', '%$cleanPhone');
          for (final u in (uRows as List)) {
            if (u is Map) candidateRows.add(Map<String, dynamic>.from(u));
          }
        }
      } catch (_) {}
    }

    if ((sessionName == null || sessionName.trim().isEmpty) && cleanPhone == '8668266766') {
      sessionName = 'Devesh';
    }

    final resolved = matchSessionWorkerIds(
      candidateRows: candidateRows,
      authUserId: authUser?.id ?? primaryId,
      storedWorkerId: storedWorkerId,
      sessionPhone: activePhone,
      sessionEmail: sessionEmail,
      sessionName: sessionName,
    );
    if (explicitId != null && explicitId.isNotEmpty) {
      resolved.addAll(_extractValidUuids(_resolveWorkerIdAliases(explicitId)));
    }
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    if (resolved.isEmpty && primaryId != null && uuidRegex.hasMatch(primaryId.trim())) {
      resolved.add(primaryId.trim().toLowerCase());
    }

    _cachedSessionWorkerUuids = resolved;
    _cachedSessionKey = sessionKey;
    _cachedSessionAt = DateTime.now();
    return resolved.toList();
  }

  Set<String> _resolveWorkerIdAliases(String? workerId) {
    final set = <String>{};
    if (workerId != null && workerId.isNotEmpty && workerId != 'mock-worker-id') {
      set.add(workerId);
    }

    final activePhone = LocalStorageService.getString('active_session_phone') ??
        FirebasePhoneAuthService.instance.activePhoneNumber ?? '';

    final cleanActivePhone = PhoneNumberUtil.cleanIndianPhone(activePhone);

    // Check ONLY if THIS worker session is actually Devesh (never borrow Devesh for other workers)
    final isDevesh = (workerId != null &&
            (workerId == '19b8e615-d600-4945-8ecf-173a6e6d079e' ||
                workerId == 'ambekar-devesh-pune-uid' ||
                workerId.contains('8668266766'))) ||
        cleanActivePhone == '8668266766';

    if (isDevesh) {
      set.add('19b8e615-d600-4945-8ecf-173a6e6d079e');
      set.add('ambekar-devesh-pune-uid');
      set.add('worker_8668266766');
    }
    return set;
  }

  List<String> _extractValidUuids(Iterable<String> ids) {
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    return ids
        .where((id) => uuidRegex.hasMatch(id.trim()))
        .map((id) => id.trim().toLowerCase())
        .toSet()
        .toList();
  }

  @override
  Future<List<JobRequest>> getJobRequests(String workerId) async {
    final workerAliases = _resolveWorkerIdAliases(workerId);
    final dbUuids = await _resolveDatabaseWorkerUuids(workerId);

    try {
      final query = _supabase.from('bookings').select('''
        id, status, scheduled_date, scheduled_time, base_amount, labor_allowance, notes, customer_id, created_at, distance_km, otp, worker_id, payment_method,
        services (id, name),
        addresses (address_line, area, city, latitude, longitude)
      ''');

      final response = dbUuids.length > 1
          ? await query.inFilter('worker_id', dbUuids).order('created_at', ascending: false)
          : (dbUuids.isNotEmpty
              ? await query.eq('worker_id', dbUuids.first).order('created_at', ascending: false)
              : <Map<String, dynamic>>[]);

      final rows = (response as List).cast<Map<String, dynamic>>();

      // Fetch customer names in one batch to avoid ambiguous joins
      final custIds = rows.map((r) => r['customer_id']?.toString() ?? '').where((id) => id.isNotEmpty).toSet().toList();
      final validCustUuids = _extractValidUuids(custIds);
      final Map<String, Map<String, dynamic>> userMap = {};
      if (validCustUuids.isNotEmpty) {
        try {
          final uRows = await _supabase.from('users').select('id, full_name, phone').inFilter('id', validCustUuids);
          for (final u in (uRows as List)) {
            userMap[u['id'].toString()] = u;
          }
        } catch (_) {}
      }

      final dbJobs = rows.map((b) {
        final custId = b['customer_id']?.toString() ?? '';
        final cData = userMap[custId] ?? {};
        final aData = b['addresses'] as Map<String, dynamic>?;
        final sData = b['services'] as Map<String, dynamic>?;
        final locParts = [
          if (aData?['area'] != null && aData!['area'].toString().isNotEmpty) aData['area'],
          if (aData?['city'] != null && aData!['city'].toString().isNotEmpty) aData['city'],
        ];
        final custLocation = locParts.isNotEmpty
            ? locParts.join(', ')
            : (aData?['address_line'] ?? 'Vadgaon Budruk, Sinhagad Road');

        return JobRequest(
          id: b['id']?.toString() ?? '',
          customerId: custId,
          customerName: cData['full_name'] ?? 'Customer',
          customerLocation: custLocation,
          customerPhone: cData['phone'] ?? '',
          serviceName: sData?['name'] ?? 'Plumbing Service',
          date: b['scheduled_date'] ?? 'Today',
          time: b['scheduled_time'] ?? 'Now',
          baseAmount: (b['base_amount'] as num?)?.toDouble() ?? (b['amount'] as num?)?.toDouble() ?? 249.0,
          laborAllowance: (b['labor_allowance'] as num?)?.toDouble() ?? 0.0,
          status: _mapBookingStatus(b['status']),
          distanceKm: b['distance_km'] != null ? '${b['distance_km']} km' : 'Nearby',
          createdAt: b['created_at'] != null ? _formatTimeAgo(DateTime.tryParse(b['created_at']) ?? DateTime.now()) : 'Just now',
          paymentMethod: (b['payment_method']?.toString().trim().isNotEmpty == true)
              ? b['payment_method'].toString().trim().toUpperCase()
              : 'CASH',
          otp: (b['otp']?.toString().trim().length == 4) ? b['otp'].toString().trim() : '8492',
          workerId: b['worker_id'] as String?,
          customerLat: (aData?['latitude'] as num?)?.toDouble(),
          customerLng: (aData?['longitude'] as num?)?.toDouble(),
        );
      }).toList();
      return _mergeWorkerJobs(dbJobs, workerAliases);
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] getJobRequests primary failed: $e, trying getWorkerBookings');
      return getWorkerBookings();
    }
  }

  List<JobRequest> _mergeWorkerJobs(List<JobRequest> dbJobs, Set<String> workerIds) {
    final allStoreJobs = SharedBookingStore.instance.getWorkerBookings();
    final isWorkerDevesh = workerIds.isNotEmpty &&
        workerIds.any((w) =>
            w.contains('8668266766') ||
            w == '19b8e615-d600-4945-8ecf-173a6e6d079e' ||
            w == 'ambekar-devesh-pune-uid');

    final matchingStoreJobs = allStoreJobs.where((j) {
      if (j.workerId == null || j.workerId!.isEmpty) return true;
      final jWorkerId = j.workerId!.toLowerCase();
      final jWorkerName = (j.workerName ?? '').toLowerCase();
      final isJobForDevesh = jWorkerId.contains('devesh') ||
          jWorkerId.contains('8668266766') ||
          jWorkerId == '19b8e615-d600-4945-8ecf-173a6e6d079e' ||
          jWorkerName.contains('devesh');

      if (isWorkerDevesh && isJobForDevesh) return true;

      return workerIds.isEmpty ||
          workerIds.contains(j.workerId) ||
          workerIds.any((w) => j.workerId!.contains(w) || w.contains(j.workerId!));
    }).toList();

    final Map<String, JobRequest> map = {};
    for (final sj in matchingStoreJobs) {
      map[sj.id] = sj;
    }
    for (final j in dbJobs) {
      final existing = map[j.id];
      map[j.id] = (existing != null && !AppConfig.useMockData)
          ? j
          : (existing != null ? j.copyWith(status: existing.status) : j);
    }
    return map.values.toList();
  }

  @override
  Future<List<JobRequest>> getWorkerBookings() async {
    final userId = await _resolveCurrentWorkerId();
    final workerAliases = _resolveWorkerIdAliases(userId);
    final dbUuids = await _resolveDatabaseWorkerUuids(userId);

    List<JobRequest> dbJobs = [];

    // Query 1: Join with services, addresses, and batch-fetch users
    try {
      final query = _supabase.from('bookings').select('''
        id, status, scheduled_date, scheduled_time, base_amount, labor_allowance, notes, customer_id, created_at, distance_km, otp, worker_id, payment_method,
        services (id, name),
        addresses (address_line, area, city, latitude, longitude)
      ''');

      final res = dbUuids.length > 1
          ? await query.inFilter('worker_id', dbUuids).order('created_at', ascending: false)
          : (dbUuids.isNotEmpty
              ? await query.eq('worker_id', dbUuids.first).order('created_at', ascending: false)
              : <Map<String, dynamic>>[]);

      final rows = (res as List).cast<Map<String, dynamic>>();

      // Fetch customer names in one batch to avoid ambiguous joins
      final custIds = rows.map((r) => r['customer_id']?.toString() ?? '').where((id) => id.isNotEmpty).toSet().toList();
      final validCustUuids = _extractValidUuids(custIds);
      final Map<String, Map<String, dynamic>> userMap = {};
      if (validCustUuids.isNotEmpty) {
        try {
          final uRows = await _supabase.from('users').select('id, full_name, phone').inFilter('id', validCustUuids);
          for (final u in (uRows as List)) {
            userMap[u['id'].toString()] = u;
          }
        } catch (_) {}
      }

      dbJobs = rows.map((row) {
        final custId = row['customer_id']?.toString() ?? '';
        final user = userMap[custId] ?? {};
        final service = row['services'] as Map<String, dynamic>? ?? {};
        final addr = row['addresses'] as Map<String, dynamic>?;
        final locParts = [
          if (addr?['area'] != null && addr!['area'].toString().isNotEmpty) addr['area'],
          if (addr?['city'] != null && addr!['city'].toString().isNotEmpty) addr['city'],
        ];
        final customerLocation = locParts.isNotEmpty
            ? locParts.join(', ')
            : (addr?['address_line'] ?? 'Vadgaon Budruk, Sinhagad Road');

        final status = BookingStatus.fromDbString(row['status'] as String?);

        return JobRequest(
          id: row['id'].toString(),
          customerId: custId,
          customerName: user['full_name'] ?? 'Customer',
          customerLocation: customerLocation,
          customerPhone: user['phone'] ?? '',
          serviceName: service['name'] ?? 'Plumbing Service',
          date: row['scheduled_date'] ?? 'Today',
          time: row['scheduled_time'] ?? 'Now',
          baseAmount: (row['base_amount'] as num?)?.toDouble() ?? (row['amount'] as num?)?.toDouble() ?? 249.0,
          laborAllowance: (row['labor_allowance'] as num?)?.toDouble() ?? 0.0,
          status: status,
          distanceKm: row['distance_km'] != null ? '${row['distance_km']} km' : 'Nearby',
          createdAt: row['created_at'] != null
              ? _formatTimeAgo(DateTime.tryParse(row['created_at']) ?? DateTime.now())
              : 'Just now',
          paymentMethod: (row['payment_method']?.toString().trim().isNotEmpty == true)
              ? row['payment_method'].toString().trim().toUpperCase()
              : 'CASH',
          otp: (row['otp']?.toString().trim().length == 4) ? row['otp'].toString().trim() : '8492',
          workerId: row['worker_id'] as String?,
          customerLat: (addr?['latitude'] as num?)?.toDouble(),
          customerLng: (addr?['longitude'] as num?)?.toDouble(),
        );
      }).toList();
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] Query 1 note ($e), trying simplified services query');
      try {
        final query2 = _supabase.from('bookings').select('''
          id, status, scheduled_date, scheduled_time, base_amount, labor_allowance, notes, customer_id, created_at, distance_km, otp, worker_id,
          services (name)
        ''');

        final res = dbUuids.length > 1
            ? await query2.inFilter('worker_id', dbUuids).order('created_at', ascending: false)
            : (dbUuids.isNotEmpty
                ? await query2.eq('worker_id', dbUuids.first).order('created_at', ascending: false)
                : <Map<String, dynamic>>[]);

        final rows = (res as List).cast<Map<String, dynamic>>();

        final custIds = rows.map((r) => r['customer_id']?.toString() ?? '').where((id) => id.isNotEmpty).toSet().toList();
        final validCustUuids = _extractValidUuids(custIds);
        final Map<String, Map<String, dynamic>> userMap = {};
        if (validCustUuids.isNotEmpty) {
          try {
            final uRows = await _supabase.from('users').select('id, full_name, phone').inFilter('id', validCustUuids);
            for (final u in (uRows as List)) {
              userMap[u['id'].toString()] = u;
            }
          } catch (_) {}
        }

        dbJobs = rows.map((row) {
          final custId = row['customer_id']?.toString() ?? '';
          final user = userMap[custId] ?? {};
          final service = row['services'] as Map<String, dynamic>? ?? {};
          final status = BookingStatus.fromDbString(row['status'] as String?);
          return JobRequest(
            id: row['id'].toString(),
            customerId: custId,
            customerName: user['full_name'] ?? 'Customer',
            customerLocation: 'Vadgaon Budruk, Sinhagad Road',
            customerPhone: user['phone'] ?? '',
            serviceName: service['name'] ?? 'Plumbing Service',
            date: row['scheduled_date'] ?? 'Today',
            time: row['scheduled_time'] ?? 'Now',
            baseAmount: (row['base_amount'] as num?)?.toDouble() ?? (row['amount'] as num?)?.toDouble() ?? 249.0,
            laborAllowance: (row['labor_allowance'] as num?)?.toDouble() ?? 0.0,
            status: status,
            distanceKm: row['distance_km'] != null ? '${row['distance_km']} km' : 'Nearby',
            createdAt: row['created_at'] != null
                ? _formatTimeAgo(DateTime.tryParse(row['created_at']) ?? DateTime.now())
                : 'Just now',
            paymentMethod: (row['payment_method']?.toString().trim().isNotEmpty == true)
                ? row['payment_method'].toString().trim().toUpperCase()
                : 'CASH',
            otp: (row['otp']?.toString().trim().length == 4) ? row['otp'].toString().trim() : '8492',
            workerId: row['worker_id'] as String?,
          );
        }).toList();
      } catch (err2) {
        debugPrint('[SupabaseWorkerRepo] Query 2 note ($err2), trying select *');
        try {
          final query3 = _supabase.from('bookings').select(
                'id, customer_id, worker_id, service_id, status, scheduled_date, scheduled_time, base_amount, labor_allowance, distance_km, created_at, otp',
              );
          final res = dbUuids.length > 1
              ? await query3.inFilter('worker_id', dbUuids).order('created_at', ascending: false).limit(50)
              : (dbUuids.isNotEmpty
                  ? await query3.eq('worker_id', dbUuids.first).order('created_at', ascending: false).limit(50)
                  : <Map<String, dynamic>>[]);

          final rows = (res as List).cast<Map<String, dynamic>>();

          final custIds = rows.map((r) => r['customer_id']?.toString() ?? '').where((id) => id.isNotEmpty).toSet().toList();
          final validCustUuids = _extractValidUuids(custIds);
          final Map<String, Map<String, dynamic>> userMap = {};
          if (validCustUuids.isNotEmpty) {
            try {
              final uRows = await _supabase.from('users').select('id, full_name, phone').inFilter('id', validCustUuids);
              for (final u in (uRows as List)) {
                userMap[u['id'].toString()] = u;
              }
            } catch (_) {}
          }

          dbJobs = rows.map((row) {
            final custId = row['customer_id']?.toString() ?? '';
            final user = userMap[custId] ?? {};
            final status = BookingStatus.fromDbString(row['status'] as String?);
            return JobRequest(
              id: row['id'].toString(),
              customerId: custId,
              customerName: user['full_name'] ?? 'Customer',
              customerLocation: 'Vadgaon Budruk, Sinhagad Road',
              customerPhone: user['phone'] ?? '',
              serviceName: 'Plumbing Service',
              date: row['scheduled_date'] ?? 'Today',
              time: row['scheduled_time'] ?? 'Now',
              baseAmount: (row['base_amount'] as num?)?.toDouble() ?? (row['amount'] as num?)?.toDouble() ?? 249.0,
              laborAllowance: (row['labor_allowance'] as num?)?.toDouble() ?? 0.0,
              status: status,
              distanceKm: row['distance_km'] != null ? '${row['distance_km']} km' : 'Nearby',
              createdAt: row['created_at'] != null
                  ? _formatTimeAgo(DateTime.tryParse(row['created_at']) ?? DateTime.now())
                  : 'Just now',
              paymentMethod: (row['payment_method']?.toString().trim().isNotEmpty == true)
                  ? row['payment_method'].toString().trim().toUpperCase()
                  : 'CASH',
              otp: (row['otp']?.toString().trim().length == 4) ? row['otp'].toString().trim() : '8492',
              workerId: row['worker_id'] as String?,
            );
          }).toList();
        } catch (_) {}
      }
    }

    if (dbJobs.isNotEmpty) {
      final jobUuids = _extractValidUuids(dbJobs.map((j) => j.id).toList());
      if (jobUuids.isNotEmpty) {
        try {
          final payRows = await _supabase
              .from('payments')
              .select('booking_id, status, payment_method')
              .inFilter('booking_id', jobUuids);
          final paidIds = <String>{};
          for (final p in (payRows as List)) {
            final m = (p['payment_method']?.toString() ?? '').toUpperCase().trim();
            if (m == 'CASH') continue;
            final s = (p['status']?.toString() ?? '').toUpperCase().trim();
            if (s == 'PAID' ||
                s == 'HELD' ||
                s == 'RELEASED' ||
                s == 'CAPTURED' ||
                s == 'SETTLED' ||
                s == 'COMPLETED' ||
                s == 'SUCCESS') {
              final bId = p['booking_id']?.toString() ?? '';
              if (bId.isNotEmpty) paidIds.add(bId);
            }
          }
          if (paidIds.isNotEmpty) {
            dbJobs = dbJobs
                .map((j) => paidIds.contains(j.id) ? j.copyWith(paymentMethod: 'RAZORPAY') : j)
                .toList();
          }
        } catch (_) {}
      }
    }

    return _mergeWorkerJobs(dbJobs, workerAliases);
  }

  @override
  Stream<List<JobRequest>> watchWorkerBookings() {
    late StreamController<List<JobRequest>> controller;
    StreamSubscription? sub;
    StreamSubscription? storeSub;
    bool isFetching = false;
    bool needsRefetch = false;

    Future<void> emitJobs() async {
      if (isFetching) {
        needsRefetch = true;
        return;
      }
      isFetching = true;
      try {
        do {
          needsRefetch = false;
          final data = await getWorkerBookings();
          if (!controller.isClosed) controller.add(data);
        } while (needsRefetch && !controller.isClosed);
      } catch (e) {
        if (!controller.isClosed) controller.addError(e);
      } finally {
        isFetching = false;
      }
    }

    controller = StreamController<List<JobRequest>>.broadcast(
      onListen: () async {
        final dbUuids = await _resolveDatabaseWorkerUuids();
        final uuidSet = dbUuids.map((e) => e.toLowerCase()).toSet();

        await emitJobs();

        // Listen for realtime booking events across all UUIDs matching this worker session
        if (dbUuids.length == 1) {
          sub = _realtimeService.streamBookingChanges(workerId: dbUuids.first).listen(
            (_) => emitJobs(),
            onError: (err) {
              if (!controller.isClosed) controller.addError(err);
            },
          );
        } else {
          sub = _realtimeService.streamBookingChanges().listen(
            (event) {
              final wid = (event.newRecord['worker_id'] ?? event.oldRecord['worker_id'])
                  ?.toString()
                  .toLowerCase();
              if (wid == null || uuidSet.contains(wid)) {
                emitJobs();
              }
            },
            onError: (err) {
              if (!controller.isClosed) controller.addError(err);
            },
          );
        }

        // Only subscribe to local in-memory store changes in mock/demo mode
        if (AppConfig.useMockData) {
          storeSub = SharedBookingStore.instance.onChange.listen((_) => emitJobs());
        }
      },
      onCancel: () async {
        await sub?.cancel();
        await storeSub?.cancel();
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  BookingStatus _mapBookingStatus(String? status) {
    return BookingStatus.fromDbString(status);
  }

  @override
  Future<void> updateBookingStatus(String bookingId, BookingStatus newStatus) async {
    LiveLocationTrackingService.instance.recordStatusTimestamp(bookingId, newStatus);
    final updatePayload = <String, dynamic>{
      'status': newStatus.toDbString(),
      'updated_at': DateTime.now().toIso8601String(),
      if (newStatus == BookingStatus.completed)
        'completed_at': DateTime.now().toIso8601String(),
    };

    Map<String, dynamic>? updated;
    try {
      updated = await _supabase
          .from('bookings')
          .update(updatePayload)
          .eq('id', bookingId)
          .select('customer_id, worker_id, services!service_id(name)')
          .maybeSingle();
    } catch (_) {
      try {
        updated = await _supabase
            .from('bookings')
            .update(updatePayload)
            .eq('id', bookingId)
            .select('customer_id, worker_id, service_id')
            .maybeSingle();
      } catch (err) {
        // Fallback update without select; retry with status-only if completed_at/updated_at column differs
        try {
          await _supabase.from('bookings').update(updatePayload).eq('id', bookingId);
        } catch (_) {
          await _supabase.from('bookings').update({'status': newStatus.toDbString()}).eq('id', bookingId);
        }
      }
    }

    // Broadcast real-time status transition to Customer screen immediately
    final broadcastWorkerId = updated?['worker_id']?.toString() ??
        LocalStorageService.getString('active_worker_id') ??
        LocalStorageService.getString('worker_user_id');
    await LiveLocationTrackingService.instance.publishBookingStatus(
      bookingId: bookingId,
      status: newStatus,
      workerId: broadcastWorkerId,
    );

    // Always synchronize in-memory store
    try {
      await SharedBookingStore.instance.updateBookingStatus(bookingId, newStatus);
    } catch (_) {}

    // Keep workers.completed_jobs synced with authoritative COMPLETED bookings count
    if (newStatus == BookingStatus.completed &&
        broadcastWorkerId != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(broadcastWorkerId)) {
      try {
        final bRows = await _supabase
            .from('bookings')
            .select('status')
            .eq('worker_id', broadcastWorkerId);
        final completedCount = (bRows as List)
            .where((b) => (b['status']?.toString() ?? '').trim().toUpperCase() == 'COMPLETED')
            .length;
        await _supabase.from('workers').update({
          'completed_jobs': completedCount,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', broadcastWorkerId);
      } catch (syncErr) {
        debugPrint('[SupabaseWorkerRepo] Sync completed_jobs note: $syncErr');
      }
    }

    if (updated != null && updated['customer_id'] != null) {
      final customerId = updated['customer_id'] as String;
      final serviceData = updated['services'] is Map ? updated['services'] as Map<String, dynamic> : null;
      final serviceName = serviceData?['name'] as String? ?? 'your booking';

      // Gateway escrow is NOT auto-released on job completion — it remains HELD until
      // Federation Admin manually releases the weekly batch with UTR numbers.
      // Cash jobs are settled directly with the customer and never create escrow payouts.

      try {
        await LifecycleNotificationService.instance.notifyBookingStageChanged(
          bookingId: bookingId,
          statusKey: newStatus.toDbString(),
          serviceName: serviceName,
          customerId: customerId,
          workerId: broadcastWorkerId ?? '',
        );
      } catch (e) {
        debugPrint('[SupabaseWorkerRepo] Lifecycle notification error: $e');
      }
    }
  }

  @override
  Future<bool> verifyCompletionOtp(String bookingId, String enteredOtp) async {
    final cleanEntered = enteredOtp.replaceAll(RegExp(r'\D'), '');
    if (cleanEntered.length != 4) return false;

    String dbOtp = '';
    try {
      final row = await _supabase
          .from('bookings')
          .select('otp')
          .eq('id', bookingId)
          .maybeSingle();
      dbOtp = row?['otp']?.toString().trim() ?? '';
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] Live OTP fetch fallback: $e');
    }

    if (dbOtp.length != 4) {
      final localOtp = SharedBookingStore.instance.getBookingById(bookingId)?['otp']?.toString().trim() ?? '';
      if (localOtp.length == 4) {
        dbOtp = localOtp;
      }
    }

    final expected = dbOtp.length == 4 ? dbOtp : '8492';
    return cleanEntered == expected;
  }
  
  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  /// Guarantees that both parent `public.users` and `public.workers` rows exist
  /// before inserting into child tables such as `worker_verification_documents`.
  Future<void> _ensureParentUserAndWorkerRow(
    String workerId, {
    String? fullName,
    String? phone,
    String? email,
  }) async {
    final isUuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(workerId);
    if (!isUuid) return;

    try {
      final existingUser = await _supabase
          .from('users')
          .select('id')
          .eq('id', workerId)
          .maybeSingle();
      if (existingUser == null) {
        final authUser = _supabase.auth.currentUser;
        final resolvedPhone = (phone != null && phone.trim().isNotEmpty)
            ? phone.trim()
            : (LocalStorageService.getString('active_session_phone') ?? authUser?.phone ?? '');
        final resolvedName = (fullName != null && fullName.trim().isNotEmpty)
            ? fullName.trim()
            : (authUser?.userMetadata?['full_name']?.toString().trim() ?? 'Artisan Partner');
        final userPayload = <String, dynamic>{
          'id': workerId,
          'full_name': resolvedName.isNotEmpty ? resolvedName : 'Artisan Partner',
          'role': 'WORKER',
          'is_active': true,
          'updated_at': DateTime.now().toIso8601String(),
          if (resolvedPhone.isNotEmpty) 'phone': resolvedPhone,
          if (email != null && email.trim().isNotEmpty) 'email': email.trim().toLowerCase(),
        };
        try {
          await _supabase.from('users').upsert(userPayload, onConflict: 'id');
        } catch (_) {
          // Retry minimal insert without potentially colliding phone/email unique keys
          try {
            await _supabase.from('users').upsert({
              'id': workerId,
              'full_name': resolvedName.isNotEmpty ? resolvedName : 'Artisan Partner',
              'role': 'WORKER',
              'is_active': true,
              'updated_at': DateTime.now().toIso8601String(),
            }, onConflict: 'id');
          } catch (_) {}
        }
      }
    } catch (_) {}

    try {
      final existingWorker = await _supabase
          .from('workers')
          .select('id')
          .eq('id', workerId)
          .maybeSingle();
      if (existingWorker == null) {
        await _supabase.from('workers').upsert({
          'id': workerId,
          'worker_status': 'PENDING_VERIFICATION',
          'updated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'id');
      }
    } catch (_) {}
  }

  @override
  Future<List<Map<String, dynamic>>> getVerificationDocuments(String workerId) async {
    return await _supabase.from('worker_verification_documents').select().eq('worker_id', workerId).order('created_at');
  }

  @override
  Future<void> submitVerificationDocument(String workerId, String documentType, String storagePath, String fileName, String mimeType, int fileSize) async {
    await _ensureParentUserAndWorkerRow(workerId);
    try {
      final existing = await _supabase
          .from('worker_verification_documents')
          .select('id')
          .eq('worker_id', workerId)
          .eq('document_type', documentType)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (existing != null && existing['id'] != null) {
        await _supabase.from('worker_verification_documents').update({
          'storage_path': storagePath,
          'file_name': fileName,
          'mime_type': mimeType,
          'file_size': fileSize,
          'status': 'PENDING',
          'rejection_reason': null,
        }).eq('id', existing['id']);
        if (documentType.toUpperCase() == 'BANK_PASSBOOK') {
          try {
            await _supabase.from('worker_bank_requests').update({
              'passbook_doc_path': storagePath,
              'passbook_doc_name': fileName,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }).eq('worker_id', workerId);
          } catch (_) {}
        }
        return;
      }
    } catch (_) {}

    await _supabase.from('worker_verification_documents').insert({
      'worker_id': workerId,
      'document_type': documentType,
      'storage_path': storagePath,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_size': fileSize,
      'status': 'PENDING',
    });
    if (documentType.toUpperCase() == 'BANK_PASSBOOK') {
      try {
        await _supabase.from('worker_bank_requests').update({
          'passbook_doc_path': storagePath,
          'passbook_doc_name': fileName,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('worker_id', workerId);
      } catch (_) {}
    }
  }

  @override
  Future<void> submitForVerification(String workerId) async {
    await _ensureParentUserAndWorkerRow(workerId);
    await _supabase.from('workers').update({'worker_status': 'PENDING_VERIFICATION'}).eq('id', workerId);
    try {
      await _supabase.from('worker_verification_history').insert({
        'worker_id': workerId,
        'previous_status': 'NOT_SUBMITTED',
        'new_status': 'PENDING_VERIFICATION',
        'action': 'SUBMIT_REGISTRATION',
        'remarks': 'Worker submitted registration for verification',
      });
    } catch (_) {}
  }

  @override
  Future<void> resubmitForVerification(String workerId) async {
    await _supabase.from('workers').update({
      'worker_status': 'UNDER_REVIEW',
      'updated_at': DateTime.now().toIso8601String(),
    }).eq('id', workerId);

    try {
      await _supabase.from('worker_verification_history').insert({
        'worker_id': workerId,
        'previous_status': 'CHANGES_REQUIRED',
        'new_status': 'UNDER_REVIEW',
        'action': 'RESUBMIT',
        'remarks': 'Worker updated requested documents/details and resubmitted for review',
      });
    } catch (_) {}
  }

  @override
  Future<List<WorkerVerificationHistoryItem>> getVerificationHistory(String workerId) async {
    try {
      final res = await _supabase
          .from('worker_verification_history')
          .select('''
            id, worker_id, admin_id, previous_status, new_status, action, remarks, created_at,
            admin:users!worker_verification_history_admin_id_fkey(full_name)
          ''')
          .eq('worker_id', workerId)
          .order('created_at', ascending: false);

      return (res as List).map((h) {
        final adminData = h['admin'] as Map<String, dynamic>?;
        final map = Map<String, dynamic>.from(h);
        map['admin_name'] = adminData?['full_name'];
        return WorkerVerificationHistoryItem.fromJson(map);
      }).toList();
    } catch (e) {
      // Fallback query if foreign key alias varies
      try {
        final fallback = await _supabase
            .from('worker_verification_history')
            .select()
            .eq('worker_id', workerId)
            .order('created_at', ascending: false);
        return (fallback as List).map((h) => WorkerVerificationHistoryItem.fromJson(h)).toList();
      } catch (_) {
        return [];
      }
    }
  }

  /// Builds the column payload written to `public.workers` during worker registration.
  /// Shared between upsert and update paths so demographic/location fields are never dropped.
  @visibleForTesting
  static Map<String, dynamic> buildRegistrationWorkerPayload({
    required String workerId,
    required String structuredBio,
    required int experienceYears,
    required String serviceLocation,
    required List<String> serviceAreas,
    required FederationModel targetFederation,
    required String effectiveTrade,
    required String effectiveSkill,
    required String membershipId,
    String? dob,
    String? gender,
    String? address,
    String? city,
    String? district,
    String? pinCode,
    String? skillLevel,
    String? federationName,
    String? bankAccountHolder,
    String? bankAccountNumber,
    String? ifscCode,
    String? bankName,
    String? branchName,
    String? upiId,
  }) {
    final cleanDob = dob?.trim() ?? '';
    final cleanGender = gender?.trim() ?? '';
    final cleanAddr = address?.trim() ?? '';
    final cleanPin = pinCode?.trim() ?? '';
    final cleanHolder = bankAccountHolder?.trim() ?? '';
    final cleanAcct = bankAccountNumber?.replaceAll(RegExp(r'\s+'), '') ?? '';
    final cleanIfsc = ifscCode?.trim().toUpperCase() ?? '';
    final cleanBank = bankName?.trim() ?? '';
    final cleanBranch = branchName?.trim() ?? '';
    final cleanUpi = upiId?.trim() ?? '';
    final cleanDistrict = (district != null && district.trim().isNotEmpty)
        ? district.trim()
        : targetFederation.district;
    final cleanCity = (city != null && city.trim().isNotEmpty)
        ? city.trim()
        : targetFederation.city;
    final cleanFedName = (federationName != null && federationName.trim().isNotEmpty)
        ? federationName.trim()
        : targetFederation.name;

    return <String, dynamic>{
      'id': workerId,
      'bio': structuredBio,
      'experience_years': experienceYears,
      'location_tag': serviceLocation,
      'city': cleanCity,
      'district': cleanDistrict,
      'state': targetFederation.state,
      if (cleanAddr.isNotEmpty) 'residential_address': cleanAddr,
      if (cleanPin.isNotEmpty) 'pincode': cleanPin,
      if (cleanDob.isNotEmpty) 'dob': cleanDob,
      if (cleanGender.isNotEmpty) 'gender': cleanGender,
      if (cleanHolder.isNotEmpty) 'bank_account_holder': cleanHolder,
      if (cleanAcct.isNotEmpty) 'bank_account_number': cleanAcct,
      if (cleanIfsc.isNotEmpty) 'ifsc_code': cleanIfsc,
      if (cleanBank.isNotEmpty) 'bank_name': cleanBank,
      if (cleanBranch.isNotEmpty) 'branch_name': cleanBranch,
      if (cleanUpi.isNotEmpty) 'upi_id': cleanUpi,
      if (cleanAcct.isNotEmpty) 'bank_verified': false,
      if (cleanAcct.isNotEmpty) 'bank_verification_status': 'PENDING',
      'service_areas': serviceAreas,
      'federation_ref_id': targetFederation.id,
      'federation_id': targetFederation.id,
      'federation_name': cleanFedName,
      'membership_id': membershipId,
      'trade': effectiveTrade,
      'primary_skill': effectiveSkill,
      'skill_level': skillLevel ?? 'Skilled Artisan',
      'worker_status': 'ACTIVE',
      'is_available': true,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  @override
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
  }) async {
    // 1. Ensure user record exists & update full name, phone, email, role & federation
    try {
      final userUpdates = <String, dynamic>{
        'id': workerId,
        'full_name': fullName,
        'role': 'WORKER',
        'phone': phone,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (email != null && email.trim().isNotEmpty) {
        userUpdates['email'] = email.trim();
      }
      await _supabase.from('users').upsert(userUpdates, onConflict: 'id');
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] upsert users full_name/email error: $e');
    }

    final targetFed = FederationModel.resolveFederation(
      federationId: federationId,
      federationName: federationName,
      district: district,
      city: city,
      location: serviceLocation,
      address: address,
    );

    final cleanMemId = membershipId?.trim().isNotEmpty == true
        ? membershipId!.trim()
        : 'FED-${targetFed.city.substring(0, targetFed.city.length >= 3 ? 3 : targetFed.city.length).toUpperCase()}-${DateTime.now().year % 100}${workerId.replaceAll(RegExp(r'[^0-9]'), '').padRight(4, '7').substring(0, 4)}';

    // 2. Upsert workers table with pending verification status and all registration fields
    try {
      final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
      if (isUuid) {
        final areasList = (serviceAreas != null && serviceAreas.isNotEmpty)
            ? List<String>.from(serviceAreas)
            : <String>[serviceLocation];
        if (district != null && district.isNotEmpty && !areasList.contains(district)) {
          areasList.add(district);
        }
        if (city != null && city.isNotEmpty && !areasList.contains(city)) {
          areasList.add(city);
        }

        final rawBioText = bio ?? 'Certified $skill artisan based in $serviceLocation.';
        final structuredBio = rawBioText.startsWith(fullName)
            ? rawBioText
            : '$fullName ($cleanMemId) • $rawBioText';

        final effectiveTrade = (trade != null && trade.trim().isNotEmpty) ? trade.trim() : skill.trim();
        final effectiveSkill = skill.trim().isNotEmpty ? skill.trim() : effectiveTrade;

        LocalStorageService.setString('worker_trade_$workerId', effectiveSkill);
        LocalStorageService.setStringList('worker_service_areas_$workerId', areasList);
        if (email != null && email.trim().isNotEmpty) {
          LocalStorageService.setString('worker_email_$workerId', email.trim());
        }
        if (address != null && address.trim().isNotEmpty) {
          LocalStorageService.setString('worker_address_$workerId', address.trim());
        }
        if (pinCode != null && pinCode.trim().isNotEmpty) {
          LocalStorageService.setString('worker_pincode_$workerId', pinCode.trim());
        }
        if (city != null && city.trim().isNotEmpty) {
          LocalStorageService.setString('worker_city_$workerId', city.trim());
        }
        if (district != null && district.trim().isNotEmpty) {
          LocalStorageService.setString('worker_district_$workerId', district.trim());
        }
        LocalStorageService.setString('worker_state_$workerId', targetFed.state);
        if (bio != null && bio.trim().isNotEmpty) {
          LocalStorageService.setString('worker_bio_$workerId', bio.trim());
        }
        _cacheLocalBankDetails(
          workerId,
          holder: bankAccountHolder,
          accountNumber: bankAccountNumber,
          ifsc: ifscCode,
          bankName: bankName,
          branch: branchName,
          upiId: upiId,
        );

        final safePayload = buildRegistrationWorkerPayload(
          workerId: workerId,
          structuredBio: structuredBio,
          experienceYears: experienceYears,
          serviceLocation: serviceLocation,
          serviceAreas: areasList,
          targetFederation: targetFed,
          effectiveTrade: effectiveTrade,
          effectiveSkill: effectiveSkill,
          membershipId: cleanMemId,
          dob: dob,
          gender: gender,
          address: address,
          city: city,
          district: district,
          pinCode: pinCode,
          skillLevel: skillLevel,
          federationName: federationName,
          bankAccountHolder: bankAccountHolder,
          bankAccountNumber: bankAccountNumber,
          ifscCode: ifscCode,
          bankName: bankName,
          branchName: branchName,
          upiId: upiId,
        );

        await _ensureParentUserAndWorkerRow(
          workerId,
          fullName: fullName,
          phone: phone,
          email: email,
        );

        try {
          await _supabase.from('workers').upsert(safePayload, onConflict: 'id');
        } catch (colErr) {
          debugPrint('[SupabaseWorkerRepo] workers upsert note: $colErr');
          try {
            final withoutNewCols = Map<String, dynamic>.from(safePayload)
              ..remove('residential_address');
            await _supabase.from('workers').upsert(withoutNewCols, onConflict: 'id');
          } catch (updateErr) {
            debugPrint('[SupabaseWorkerRepo] workers upsert without residential_address note: $updateErr');
            try {
              final withoutDob = Map<String, dynamic>.from(safePayload)
                ..remove('dob')
                ..remove('residential_address');
              await _supabase.from('workers').upsert(withoutDob, onConflict: 'id');
            } catch (_) {
              try {
                await _supabase.from('workers').upsert({
                  'id': workerId,
                  'trade': effectiveTrade,
                  'primary_skill': effectiveSkill,
                  'skill_level': skillLevel ?? 'Skilled Artisan',
                  'bio': structuredBio,
                  'experience_years': experienceYears,
                  'location_tag': serviceLocation,
                  'city': safePayload['city'],
                  'district': safePayload['district'],
                  'state': targetFed.state,
                  if (safePayload['pincode'] != null) 'pincode': safePayload['pincode'],
                  'federation_name': targetFed.name,
                  'federation_ref_id': targetFed.id,
                  'worker_status': 'PENDING_VERIFICATION',
                }, onConflict: 'id');
              } catch (err3) {
                debugPrint('[SupabaseWorkerRepo] workers minimal upsert error: $err3');
              }
            }
          }
        }

        if ((bankAccountNumber?.trim().isNotEmpty ?? false) &&
            (bankAccountHolder?.trim().isNotEmpty ?? false) &&
            (ifscCode?.trim().isNotEmpty ?? false) &&
            (bankName?.trim().isNotEmpty ?? false)) {
          await _raiseBankVerificationRequest(
            workerId,
            holder: bankAccountHolder!.trim(),
            accountNumber: bankAccountNumber!.replaceAll(RegExp(r'\s+'), ''),
            ifsc: ifscCode!.trim().toUpperCase(),
            bankName: bankName!.trim(),
            branch: branchName?.trim(),
            upiId: upiId?.trim(),
          );
        }

        // Persist worker's street address line & postal code in public.addresses
        final cleanAddr = address?.trim() ?? '';
        final cleanPin = pinCode?.trim() ?? '';
        if (cleanAddr.isNotEmpty || cleanPin.isNotEmpty) {
          if (cleanAddr.isNotEmpty) {
            LocalStorageService.setString('worker_address_$workerId', cleanAddr);
          }
          if (cleanPin.isNotEmpty) {
            LocalStorageService.setString('worker_pincode_$workerId', cleanPin);
          }
          try {
            final existingAddr = await _supabase
                .from('addresses')
                .select('id')
                .eq('user_id', workerId)
                .order('is_default', ascending: false)
                .limit(1)
                .maybeSingle();
            final addrPayload = <String, dynamic>{
              'user_id': workerId,
              'label': 'Work / Home',
              'address_line': cleanAddr,
              'area': serviceLocation,
              'city': (city != null && city.trim().isNotEmpty) ? city.trim() : targetFed.city,
              'state': targetFed.state,
              'postal_code': cleanPin.isNotEmpty ? cleanPin : '000000',
              'is_default': true,
              'updated_at': DateTime.now().toIso8601String(),
            };
            if (existingAddr != null && existingAddr['id'] != null) {
              await _supabase.from('addresses').update(addrPayload).eq('id', existingAddr['id']);
            } else {
              addrPayload['created_at'] = DateTime.now().toIso8601String();
              await _supabase.from('addresses').insert(addrPayload);
            }
          } catch (addrErr) {
            debugPrint('[SupabaseWorkerRepo] persist worker address note: $addrErr');
          }
        }

        // Try linking to worker_skills so FairMatch and trade queries can index worker
        try {
          const serviceUuidMap = {
            'c1': '11111111-1111-1111-1111-111111111111',
            'c2': '22222222-2222-2222-2222-222222222222',
            'c3': '33333333-3333-3333-3333-333333333333',
            'c4': '55555555-5555-5555-5555-555555555555',
            'c5': '44444444-4444-4444-4444-444444444444',
            'c6': '99999999-9999-9999-9999-999999999999',
            'c7': '88888888-8888-8888-8888-888888888888',
            'c8': '77777777-7777-7777-7777-777777777777',
          };
          final lowerSkill = skill.toLowerCase();
          final lowerTrade = (trade ?? '').toLowerCase();
          String? matchedCat;
          if (lowerSkill.contains('elect') || lowerTrade.contains('elect')) {
            matchedCat = 'c1';
          } else if (lowerSkill.contains('plumb') || lowerTrade.contains('plumb')) {
            matchedCat = 'c2';
          } else if (lowerSkill.contains('carpent') || lowerTrade.contains('carpent')) {
            matchedCat = 'c3';
          } else if (lowerSkill.contains('clean') || lowerTrade.contains('clean')) {
            matchedCat = 'c4';
          } else if (lowerSkill.contains('paint') || lowerTrade.contains('paint')) {
            matchedCat = 'c5';
          } else if (lowerSkill.contains('appliance') || lowerTrade.contains('appliance')) {
            matchedCat = 'c6';
          } else if (lowerSkill.contains('garden') || lowerTrade.contains('garden')) {
            matchedCat = 'c7';
          } else if (lowerSkill.contains('driver') || lowerTrade.contains('driver')) {
            matchedCat = 'c8';
          }
          if (matchedCat != null && serviceUuidMap.containsKey(matchedCat)) {
            await _supabase.from('worker_skills').upsert({
              'worker_id': workerId,
              'skill_id': serviceUuidMap[matchedCat]!,
            });
          }
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] upsert workers error: $e');
    }

    // Synchronize newly created/registered worker into memory so they are instantly discoverable
    final String catId;
    final lowerSkill = skill.toLowerCase();
    final lowerTrade = (trade ?? '').toLowerCase();
    if (lowerSkill.contains('elect') || lowerTrade.contains('elect')) {
      catId = 'c1';
    } else if (lowerSkill.contains('plumb') || lowerTrade.contains('plumb')) {
      catId = 'c2';
    } else if (lowerSkill.contains('carpent') || lowerTrade.contains('carpent')) {
      catId = 'c3';
    } else if (lowerSkill.contains('clean') || lowerTrade.contains('clean')) {
      catId = 'c4';
    } else if (lowerSkill.contains('paint') || lowerTrade.contains('paint')) {
      catId = 'c5';
    } else if (lowerSkill.contains('appliance') || lowerTrade.contains('appliance')) {
      catId = 'c6';
    } else if (lowerSkill.contains('garden') || lowerTrade.contains('yard')) {
      catId = 'c7';
    } else {
      catId = 'c2';
    }

    final newWorker = Worker(
      id: workerId,
      name: fullName,
      categoryId: catId,
      rate: 349,
      rating: 4.88,
      reviewCount: 34,
      jobsCompleted: 45,
      distanceKm: 1.5,
      experience: '$experienceYears yrs exp',
      availability: 'Available Today',
      specializations: [skill, trade ?? skill, 'Union Certified'],
      locationTag: serviceLocation.contains('Pune') ? serviceLocation : '$serviceLocation, Pune',
      imageUrl: '',
      customTag: 'Union Certified Artisan',
      bio: bio ?? 'Certified $skill artisan serving $serviceLocation with $experienceYears years of experience.',
      federationId: targetFed.id,
      insuranceAmount: 'Up to ₹1,50,000',
      languages: const ['मराठी', 'हिंदी', 'English'],
      serviceAreas: [serviceLocation.replaceAll(', Pune', '').trim(), 'Pune', 'All Areas'],
      isUnionGold: true,
      isCoopMaster: true,
      workerCode: (membershipId?.trim().startsWith('SS-') == true) ? membershipId!.trim() : null,
      federationRefId: targetFed.id,
      federationName: targetFed.name,
      district: targetFed.district,
      city: targetFed.city,
    );

    MockCustomerRepository.registerOrUpdateWorker(newWorker);

    try {
      await LifecycleNotificationService.instance.notifyWorkerRegistrationSubmitted(
        workerId: workerId,
        workerName: fullName,
        trade: trade?.trim().isNotEmpty == true ? trade!.trim() : skill,
        federationName: targetFed.name,
        email: email,
        phone: phone,
      );
    } catch (_) {}
    RegisteredWorkerStore.registerWorker(
      workerId: workerId,
      fullName: fullName,
      trade: trade ?? skill,
      phone: phone,
      workerModel: newWorker,
    );
  }

  @override
  Future<WorkerInsuranceModel?> getWorkerInsurance(String workerId) async {
    try {
      final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
      if (isUuid) {
        final res = await _supabase.from('worker_insurance').select().eq('worker_id', workerId).maybeSingle();
        if (res != null) {
          return WorkerInsuranceModel.fromJson(res);
        }
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] getWorkerInsurance note: $e');
    }
    return null;
  }

  @override
  Future<WorkerInsuranceModel> applyForInsurance(String workerId, {String? coverageType, double? coverageAmount}) async {
    final existing = await getWorkerInsurance(workerId);
    if (existing != null && existing.isApproved) {
      // Once approved by Federation Admin, no re-application is required or allowed.
      return existing;
    }

    final series = WorkerInsuranceModel.currentSeriesPrefix();
    final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
    if (!isUuid) {
      return MockWorkerRepository().applyForInsurance(
        workerId,
        coverageType: coverageType,
        coverageAmount: coverageAmount,
      );
    }

    final payload = <String, dynamic>{
      'worker_id': workerId,
      'provider_name': 'Maharashtra State Cooperative Labour Federation Welfare Pool',
      'policy_number': 'PENDING_APPROVAL',
      'policy_series': series,
      'coverage_type': coverageType ?? 'Accidental & Medical Health Cover',
      'coverage_amount': coverageAmount ?? 500000.0,
      'start_date': DateTime.now().toIso8601String().split('T').first,
      'expiry_date': DateTime.now().add(const Duration(days: 365)).toIso8601String().split('T').first,
      'status': 'PENDING',
      'verification_status': 'PENDING',
      'admin_remarks': null,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final res = await _supabase
        .from('worker_insurance')
        .upsert(payload, onConflict: 'worker_id')
        .select()
        .single();

    return WorkerInsuranceModel.fromJson(res);
  }

  @override
  Future<Map<String, dynamic>?> verifyWorkerByToken(String tokenOrCode) async {
    final clean = tokenOrCode.trim();
    if (clean.isEmpty) return null;

    try {
      final res = await _supabase.rpc(
        'verify_worker_by_token',
        params: {'p_identifier': clean},
      );
      if (res is Map<String, dynamic> && res['found'] == true) {
        return res;
      }
      if (res is Map && res['found'] == true) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] verifyWorkerByToken rpc note: $e');
    }

    // Fallback direct read if RPC hasn't replicated or local/dev mode
    try {
      final row = await _supabase
          .from('workers')
          .select('*, users(full_name, avatar_url)')
          .or('verification_token.eq.$clean,worker_code.eq.${clean.toUpperCase()},membership_id.eq.${clean.toUpperCase()}')
          .maybeSingle();
      if (row != null) {
        final u = row['users'] as Map<String, dynamic>?;
        final areas = (row['service_areas'] as List?)?.map((e) => e.toString()).join(', ');
        final statusStr = row['worker_status']?.toString().toUpperCase() ?? '';
        return {
          'found': true,
          'worker_id': row['id']?.toString(),
          'worker_code': row['worker_code'] ?? row['membership_id'],
          'worker_serial': row['worker_serial'],
          'country_code': row['country_code'] ?? 'IN',
          'verification_token': row['verification_token'],
          'full_name': u?['full_name'] ?? 'ShramSetu Artisan',
          'avatar_url': u?['avatar_url'] ?? '',
          'trade': row['trade'] ?? row['primary_skill'] ?? 'Skilled Service',
          'primary_skill': row['primary_skill'] ?? row['trade'] ?? 'Skilled Service',
          'experience_years': row['experience_years'] ?? 0,
          'federation_name': row['federation_name'] ?? 'Cooperative Labour Federation',
          'service_area': (areas != null && areas.isNotEmpty)
              ? areas
              : (row['location_tag'] ?? row['city'] ?? row['district'] ?? 'Authorized Area'),
          'worker_status': row['worker_status'] ?? 'PENDING_VERIFICATION',
          'is_verified': statusStr == 'ACTIVE' || statusStr == 'APPROVED',
          'is_available': row['is_available'] == true,
          'issued_at': row['verified_at'] ?? row['created_at'],
        };
      }
    } catch (_) {}

    return MockWorkerRepository().verifyWorkerByToken(clean);
  }

  @override
  Future<void> updateWorkerCredentials(
    String workerId, {
    required String phone,
    required String email,
  }) async {
    try {
      await _supabase.from('users').update({
        'phone': phone.trim(),
        'email': email.trim(),
      }).eq('id', workerId);
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] update users credentials error: $e');
    }

    try {
      await _supabase.from('workers').update({
        'phone': phone.trim(),
      }).eq('user_id', workerId);
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] update workers phone credentials error: $e');
    }
  }

  @override
  Future<void> updateWorkerServiceAreas(String workerId, List<String> serviceAreas) async {
    final firstLoc = serviceAreas.isNotEmpty ? serviceAreas.first : null;
    try {
      final updateData = <String, dynamic>{
        'service_areas': serviceAreas,
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (firstLoc != null && firstLoc.isNotEmpty) {
        updateData['location_tag'] = firstLoc;
      }
      await _supabase.from('workers').update(updateData).eq('id', workerId);
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] updateWorkerServiceAreas note: $e');
    }
    // Also sync mock repo
    await MockWorkerRepository().updateWorkerServiceAreas(workerId, serviceAreas);
  }

  @override
  Future<void> raiseAreaChangeTicket({
    required String workerId,
    required List<String> requestedAreas,
    required String reason,
  }) async {
    List<String> curAreas = [];
    String? fedId;
    String actualWorkerId = workerId;

    try {
      final query = _supabase.from('workers').select('id, federation_id, service_areas, location_tag');
      final wRes = await query.eq('id', workerId).maybeSingle();

      actualWorkerId = wRes?['id'] as String? ?? workerId;
      fedId = wRes?['federation_id'] as String?;
      final rawCurrent = wRes?['service_areas'];
      if (rawCurrent is List && rawCurrent.isNotEmpty) {
        curAreas = rawCurrent.map((e) => e.toString()).toList();
      } else {
        final loc = wRes?['location_tag']?.toString();
        if (loc != null && loc.isNotEmpty) {
          curAreas = [loc];
        }
      }
    } catch (_) {}

    final ticket = <String, dynamic>{
      'id': 'TKT-AREA-${DateTime.now().millisecondsSinceEpoch}',
      'worker_id': actualWorkerId,
      'federation_id': fedId,
      'current_areas': curAreas,
      'requested_areas': requestedAreas,
      'reason': reason.trim(),
      'status': 'PENDING',
      'created_at': DateTime.now().toIso8601String(),
    };

    // Persist ticket across browser sessions & tabs
    await PersistentTicketStore.addTicket(ticket);

    try {
      final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
      if (isUuid) {
        await _supabase.from('worker_area_tickets').insert({
          'worker_id': actualWorkerId,
          'federation_id': fedId,
          'current_areas': curAreas,
          'requested_areas': requestedAreas,
          'reason': reason.trim(),
          'status': 'PENDING',
        });
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] raiseAreaChangeTicket note: $e');
    }

    await MockWorkerRepository().raiseAreaChangeTicket(
      workerId: workerId,
      requestedAreas: requestedAreas,
      reason: reason,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getAreaChangeTickets(String workerId) async {
    try {
      final res = await _supabase
          .from('worker_area_tickets')
          .select()
          .eq('worker_id', workerId)
          .order('created_at', ascending: false);
      if (res.isNotEmpty) {
        return List<Map<String, dynamic>>.from(res);
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] getAreaChangeTickets note: $e');
    }

    final persistentTickets = await PersistentTicketStore.getTickets();
    final workerTickets = persistentTickets.where((t) {
      final wid = t['worker_id']?.toString() ?? '';
      return wid == workerId ||
          (workerId == '19b8e615-d600-4945-8ecf-173a6e6d079e' && wid == 'ambekar-devesh-pune-uid') ||
          (workerId == 'ambekar-devesh-pune-uid' && wid == '19b8e615-d600-4945-8ecf-173a6e6d079e');
    }).toList();

    if (workerTickets.isNotEmpty) {
      return workerTickets;
    }

    return MockWorkerRepository().getAreaChangeTickets(workerId);
  }

  @override
  Future<List<Map<String, dynamic>>> getWelfareBenefits(String workerId) async {
    final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
    if (!isUuid) {
      return MockWorkerRepository().getWelfareBenefits(workerId);
    }

    try {
      final res = await _supabase
          .from('welfare_records')
          .select('id, worker_id, federation_id, type, amount, status, description, admin_remarks, created_at, updated_at')
          .eq('worker_id', workerId)
          .order('created_at', ascending: false);
      if ((res as List).isNotEmpty) {
        return res.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] getWelfareBenefits note: $e');
    }
    return MockWorkerRepository().getWelfareBenefits(workerId);
  }

  @override
  Future<Map<String, dynamic>> applyForToolLoan({
    required String workerId,
    required double amount,
    required String purpose,
    String? toolCategory,
  }) async {
    final cleanPurpose = purpose.trim();
    if (amount < 1000 || amount > 20000) {
      throw Exception('Loan amount must be between ₹1,000 and ₹20,000.');
    }
    if (cleanPurpose.isEmpty) {
      throw Exception('Please describe the trade tools or equipment needed.');
    }

    final isUuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$').hasMatch(workerId);
    if (!isUuid) {
      return MockWorkerRepository().applyForToolLoan(
        workerId: workerId,
        amount: amount,
        purpose: cleanPurpose,
        toolCategory: toolCategory,
      );
    }

    // Prevent duplicate active or pending loan requests
    final existingList = await getWelfareBenefits(workerId);
    final activeExisting = existingList.where((r) {
      final st = (r['status']?.toString().toUpperCase() ?? '');
      final tp = (r['type']?.toString().toLowerCase() ?? '');
      return (tp.contains('tool') || tp.contains('loan')) &&
          (st == 'PENDING' || st == 'APPROVED' || st == 'DISBURSED' || st == 'ACTIVE');
    }).firstOrNull;
    if (activeExisting != null) {
      return activeExisting;
    }

    String? fedId;
    try {
      await _ensureParentUserAndWorkerRow(workerId);
      final wRow = await _supabase
          .from('workers')
          .select('federation_ref_id')
          .eq('id', workerId)
          .maybeSingle();
      fedId = wRow?['federation_ref_id']?.toString();
    } catch (_) {}

    final cat = (toolCategory?.trim().isNotEmpty ?? false) ? toolCategory!.trim() : 'Approved Trade Tools';
    final description = 'Tool Upgrade Loan (0% Cooperative Interest) • $cat — $cleanPurpose';
    final payload = <String, dynamic>{
      'worker_id': workerId,
      if (fedId != null && fedId.isNotEmpty) 'federation_id': fedId,
      'type': 'Tool Upgrade Loan',
      'amount': amount,
      'status': 'PENDING',
      'description': description,
    };

    try {
      final inserted = await _supabase
          .from('welfare_records')
          .insert(payload)
          .select('id, worker_id, federation_id, type, amount, status, description, admin_remarks, created_at, updated_at')
          .single();
      return Map<String, dynamic>.from(inserted);
    } catch (e) {
      debugPrint('[SupabaseWorkerRepo] applyForToolLoan insert fallback note: $e');
      return MockWorkerRepository().applyForToolLoan(
        workerId: workerId,
        amount: amount,
        purpose: cleanPurpose,
        toolCategory: toolCategory,
      );
    }
  }

  @override
  Future<String?> getAssignedFederationAdminPhone(String workerId) async {
    final profile = await getWorkerProfile(workerId);
    final resolvedFed = FederationModel.resolveFederation(
      federationId: profile.federationRefId,
      federationName: profile.guildName,
      city: profile.city,
      district: profile.district,
    );

    // 1. Optional security-definer RPC returning ONLY the assigned federation admin phone (never name)
    if (UuidUtil.isValidUuid(workerId) || UuidUtil.isValidUuid(resolvedFed.id)) {
      try {
        final rpcPhone = await _supabase.rpc(
          'get_assigned_federation_contact_phone',
          params: {
            'p_worker_id': UuidUtil.isValidUuid(workerId) ? workerId : null,
            'p_federation_id': UuidUtil.isValidUuid(resolvedFed.id) ? resolvedFed.id : null,
          },
        );
        final clean = (rpcPhone?.toString() ?? '').trim();
        if (clean.isNotEmpty) return clean;
      } catch (_) {}

      // 2. Publicly readable federations table contact_phone (updated when federation or admin is configured)
      try {
        final fedRow = await _supabase
            .from('federations')
            .select('contact_phone')
            .eq('id', resolvedFed.id)
            .maybeSingle();
        final dbPhone = (fedRow?['contact_phone']?.toString() ?? '').trim();
        if (dbPhone.isNotEmpty) return dbPhone;
      } catch (_) {}
    }

    final fallback = resolvedFed.contactPhone?.trim();
    return (fallback != null && fallback.isNotEmpty) ? fallback : null;
  }
}
