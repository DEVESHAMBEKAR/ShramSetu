import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/fairmatch_models.dart';
import '../services/fairmatch_engine.dart';
import '../services/ai_skill_pricing_service.dart';
import '../../features/customer/data/models/customer_models.dart';
import 'i_fairmatch_repository.dart';

class SupabaseFairMatchRepository implements IFairMatchRepository {
  final SupabaseClient _supabase;

  SupabaseFairMatchRepository(this._supabase);

  double? _haversineKm(double? lat1, double? lon1, double? lat2, double? lon2) {
    if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) return null;
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.pow(math.sin(dLon / 2), 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1 - a)));
    return (r * c * 100).round() / 100.0;
  }

  @override
  Future<List<FairMatchResult>> recommendWorkers({
    required String serviceId,
    double? customerLat,
    double? customerLng,
    FairMatchWeights? weights,
    int limit = FairMatchConfig.defaultTopN,
    String algorithm = FairMatchConfig.version,
  }) async {
    try {
      final Map<String, dynamic> params = {
        'p_service_id': serviceId,
        'p_customer_lat': ?customerLat,
        'p_customer_lng': ?customerLng,
        if (weights != null) 'p_weights': weights.toJson(),
        'p_limit': limit,
        'p_algorithm': algorithm,
      };

      final response = await _supabase.rpc('fairmatch_recommend_workers', params: params);

      final Map<String, dynamic> data;
      if (response is Map<String, dynamic>) {
        data = response;
      } else if (response is Map) {
        data = Map<String, dynamic>.from(response);
      } else if (response is String) {
        data = jsonDecode(response) as Map<String, dynamic>;
      } else {
        data = {};
      }

      final workersRaw = data['workers'] as List? ?? [];
      final List<Map<String, dynamic>> rawItems = [];
      for (final rawItem in workersRaw) {
        if (rawItem is Map) {
          final item = Map<String, dynamic>.from(rawItem);
          item.putIfAbsent('requested_service_id', () => serviceId);
          rawItems.add(item);
        }
      }

      // Enrich with generated Worker IDs (worker_code / worker_serial) so UI never shows raw UUIDs
      if (rawItems.isNotEmpty) {
        try {
          final wIds = rawItems
              .map((m) => (m['id'] ?? m['worker_id'])?.toString() ?? '')
              .where((id) => id.isNotEmpty)
              .toList();
          if (wIds.isNotEmpty) {
            final metaRows = await _supabase
                .from('workers')
                .select('id, worker_code, worker_serial, membership_id, country_code, federation_ref_id, federation_name, district, city')
                .inFilter('id', wIds);
            final metaById = <String, Map<String, dynamic>>{};
            for (final mr in (metaRows as List)) {
              final id = mr['id']?.toString();
              if (id != null && id.isNotEmpty) {
                metaById[id] = Map<String, dynamic>.from(mr as Map);
              }
            }
            for (final item in rawItems) {
              final id = (item['id'] ?? item['worker_id'])?.toString() ?? '';
              final meta = metaById[id];
              if (meta != null) {
                item.putIfAbsent('worker_code', () => meta['worker_code']);
                item.putIfAbsent('worker_serial', () => meta['worker_serial']);
                item.putIfAbsent('membership_id', () => meta['membership_id']);
                item.putIfAbsent('country_code', () => meta['country_code']);
                item.putIfAbsent('federation_ref_id', () => meta['federation_ref_id']);
                item.putIfAbsent('federation_name', () => meta['federation_name']);
                item.putIfAbsent('district', () => meta['district']);
                item.putIfAbsent('city', () => meta['city']);
              }
            }
          }
        } catch (metaErr) {
          debugPrint('[FairMatchRepo] Worker code enrichment note: $metaErr');
        }
      }

      final List<FairMatchResult> results = [];
      for (int i = 0; i < rawItems.length; i++) {
        results.add(FairMatchResult.fromJson(rawItems[i], i + 1));
      }

      debugPrint('[FairMatchRepo] Successfully fetched ${results.length} FairMatch ranked workers from DB.');
      if (results.isNotEmpty) {
        return results;
      }
    } catch (e) {
      debugPrint('[FairMatchRepo] RPC fallback to direct DB ranking: $e');
    }

    // Real-database Dart FairMatchEngine fallback (no fake workers or hardcoded values)
    try {
      String serviceName = '';
      try {
        final svcRow = await _supabase.from('services').select('name').eq('id', serviceId).maybeSingle();
        serviceName = (svcRow?['name']?.toString() ?? '').trim();
      } catch (_) {}

      final firstWord = serviceName.toLowerCase().split(RegExp(r'\s+')).first;
      final stem = firstWord.length >= 5 ? firstWord.substring(0, 5) : firstWord;

      final workerRows = await _supabase.from('workers').select('''
        id, bio, experience_years, rating, review_count, completed_jobs, is_available,
        worker_status, location_tag, service_areas, city, district, federation_ref_id,
        federation_name, worker_code, worker_serial, membership_id, country_code,
        trade, primary_skill, latitude, longitude, is_union_gold, is_coop_master,
        users!inner(full_name, avatar_url)
      ''');

      final bookingRows = await _supabase
          .from('bookings')
          .select('worker_id, status, created_at');

      final activeMap = <String, int>{};
      final recent7dMap = <String, int>{};
      final weekAgo = DateTime.now().subtract(const Duration(days: 7));
      for (final b in (bookingRows as List)) {
        final wid = b['worker_id']?.toString() ?? '';
        if (wid.isEmpty) continue;
        final st = (b['status']?.toString().toLowerCase() ?? '');
        if (st == 'pending' || st == 'accepted' || st == 'confirmed' || st == 'ontheway' || st == 'on_the_way' || st == 'arrived' || st == 'inprogress' || st == 'in_progress') {
          activeMap[wid] = (activeMap[wid] ?? 0) + 1;
        } else if (st == 'completed') {
          final created = DateTime.tryParse(b['created_at']?.toString() ?? '');
          if (created != null && created.isAfter(weekAgo)) {
            recent7dMap[wid] = (recent7dMap[wid] ?? 0) + 1;
          }
        }
      }

      final candidates = <FairMatchCandidate>[];
      for (final r in (workerRows as List)) {
        final st = (r['worker_status']?.toString().toUpperCase() ?? '');
        if (st != 'ACTIVE' && st != 'APPROVED') continue;
        if (r['is_available'] == false) continue;

        final trade = (r['trade']?.toString() ?? '').toLowerCase();
        final pSkill = (r['primary_skill']?.toString() ?? '').toLowerCase();
        final skillMatches = stem.isEmpty || trade.contains(stem) || pSkill.contains(stem);
        if (!skillMatches) continue;

        final u = r['users'] as Map<String, dynamic>? ?? {};
        final wId = r['id'].toString();
        final wLat = (r['latitude'] as num?)?.toDouble();
        final wLng = (r['longitude'] as num?)?.toDouble();
        final dist = _haversineKm(customerLat, customerLng, wLat, wLng);
        final areas = (r['service_areas'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];

        final baseWorker = Worker(
          id: wId,
          name: (u['full_name']?.toString() ?? 'Verified Artisan'),
          categoryId: serviceId,
          rate: 249,
          rating: (r['rating'] as num?)?.toDouble() ?? 0.0,
          reviewCount: (r['review_count'] as num?)?.toInt() ?? 0,
          jobsCompleted: (r['completed_jobs'] as num?)?.toInt() ?? 0,
          distanceKm: dist ?? 0.0,
          experience: '${r['experience_years'] ?? 0} Yrs Exp',
          availability: 'Available Now',
          specializations: [
            if ((r['trade']?.toString().isNotEmpty ?? false)) r['trade'].toString(),
          ],
          locationTag: (r['location_tag']?.toString().isNotEmpty == true)
              ? r['location_tag'].toString()
              : (r['city']?.toString() ?? r['district']?.toString() ?? ''),
          imageUrl: u['avatar_url']?.toString() ?? '',
          bio: r['bio']?.toString() ?? '',
          federationId: r['federation_ref_id']?.toString(),
          serviceAreas: areas,
          isUnionGold: r['is_union_gold'] == true,
          isCoopMaster: r['is_coop_master'] == true,
          workerCode: (r['worker_code'] as String?)?.trim() ?? (r['membership_id'] as String?)?.trim(),
          workerSerial: (r['worker_serial'] as num?)?.toInt(),
          countryCode: (r['country_code'] as String?)?.trim().isNotEmpty == true ? r['country_code'].toString().trim() : 'IN',
          guildId: (r['worker_code'] ?? r['membership_id'])?.toString(),
          federationRefId: r['federation_ref_id']?.toString(),
          federationName: r['federation_name']?.toString(),
          district: r['district']?.toString(),
          city: r['city']?.toString(),
        );
        final bestPrice = AiSkillPricingService.instance
            .recommend(
              categoryId: serviceId,
              serviceName: r['trade']?.toString() ?? serviceName,
              worker: baseWorker,
            )
            .bestPrice;
        final worker = Worker(
          id: baseWorker.id,
          name: baseWorker.name,
          categoryId: baseWorker.categoryId,
          rate: bestPrice,
          rating: baseWorker.rating,
          reviewCount: baseWorker.reviewCount,
          jobsCompleted: baseWorker.jobsCompleted,
          distanceKm: baseWorker.distanceKm,
          experience: baseWorker.experience,
          availability: baseWorker.availability,
          specializations: baseWorker.specializations,
          locationTag: baseWorker.locationTag,
          imageUrl: baseWorker.imageUrl,
          bio: baseWorker.bio,
          federationId: baseWorker.federationId,
          serviceAreas: baseWorker.serviceAreas,
          isUnionGold: baseWorker.isUnionGold,
          isCoopMaster: baseWorker.isCoopMaster,
          workerCode: baseWorker.workerCode,
          workerSerial: baseWorker.workerSerial,
          countryCode: baseWorker.countryCode,
          guildId: baseWorker.guildId,
          federationRefId: baseWorker.federationRefId,
          federationName: baseWorker.federationName,
          district: baseWorker.district,
          city: baseWorker.city,
        );

        candidates.add(FairMatchCandidate(
          worker: worker,
          hasVerifiedSkill: true,
          isAvailable: true,
          distanceKm: dist,
          hasCoordinates: dist != null,
          rating: worker.rating,
          reviewCount: worker.reviewCount,
          experienceYears: (r['experience_years'] as num?)?.toInt() ?? 0,
          activeBookings: activeMap[wId] ?? 0,
          recent7dBookings: recent7dMap[wId] ?? 0,
        ));
      }

      return FairMatchEngine.instance.rankCandidates(
        candidates,
        weights: weights,
        limit: limit,
        algorithm: algorithm,
        enforceDispatchRadius: customerLat != null && customerLng != null,
      );
    } catch (e) {
      debugPrint('[FairMatchRepo] Direct DB fallback error: $e');
      return [];
    }
  }

  @override
  Future<Map<String, dynamic>> getFairMatchAnalyticsSummary() async {
    int verifiedActiveWorkers = 0;
    try {
      final wRows = await _supabase
          .from('workers')
          .select('id, worker_status, is_available');
      for (final w in (wRows as List)) {
        final st = (w['worker_status']?.toString().toUpperCase() ?? '');
        if ((st == 'ACTIVE' || st == 'APPROVED') && w['is_available'] != false) {
          verifiedActiveWorkers++;
        }
      }
    } catch (_) {}

    List<Map<String, dynamic>> logs = [];
    int totalLogs = 0;
    double avgCandidates = 0.0;
    int avgLatencyMs = 0;
    try {
      final res = await _supabase
          .from('fairmatch_logs')
          .select('id, requested_service_id, algorithm_version, candidate_count, execution_time_ms, top_worker_ids, created_at')
          .order('created_at', ascending: false)
          .limit(50);
      logs = (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      totalLogs = logs.length;
      if (logs.isNotEmpty) {
        final totalCand = logs.fold<int>(0, (s, l) => s + ((l['candidate_count'] as num?)?.toInt() ?? 0));
        final totalMs = logs.fold<int>(0, (s, l) => s + ((l['execution_time_ms'] as num?)?.toInt() ?? 0));
        avgCandidates = totalCand / logs.length;
        avgLatencyMs = (totalMs / logs.length).round();
      }
    } catch (e) {
      debugPrint('[FairMatchRepo] getFairMatchAnalyticsSummary logs note: $e');
    }

    return {
      'totalEvaluations': totalLogs,
      'avgCandidates': avgCandidates,
      'avgLatencyMs': avgLatencyMs,
      'verifiedActiveWorkers': verifiedActiveWorkers,
      'recentLogs': logs.take(10).toList(),
    };
  }
}