import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/demand_forecast_models.dart';
import '../services/demand_forecasting_engine.dart';
import 'i_demand_forecast_repository.dart';

class SupabaseDemandForecastRepository implements IDemandForecastRepository {
  final SupabaseClient _supabase;
  final DemandForecastingEngine _engine;

  SupabaseDemandForecastRepository(
    this._supabase, {
    DemandForecastingEngine? engine,
  }) : _engine = engine ?? DemandForecastingEngine.instance;

  @override
  Future<List<DailyDemandPoint>> getHistoricalDemand({
    String? serviceId,
    String? serviceName,
    String? locationKey,
    DateTime? startDate,
    DateTime? endDate,
    bool useSyntheticBenchmarkIfSparse = false,
  }) async {
    final cleanServiceName = serviceName?.trim();
    final isAllServices = cleanServiceName == null ||
        cleanServiceName.isEmpty ||
        cleanServiceName.toLowerCase() == 'all' ||
        cleanServiceName.toLowerCase() == 'all services' ||
        cleanServiceName.toLowerCase() == 'all trades';
    final cleanLocation = locationKey?.trim();
    final isAllLocations = cleanLocation == null ||
        cleanLocation.isEmpty ||
        cleanLocation.toLowerCase() == 'all' ||
        cleanLocation.toLowerCase() == 'all areas' ||
        cleanLocation.toLowerCase() == 'all locations' ||
        cleanLocation.toLowerCase() == 'all federations';

    try {
      final Map<String, dynamic> params = {};
      if (serviceId != null && serviceId.isNotEmpty) params['p_service_id'] = serviceId;
      if (!isAllServices) params['p_service_name'] = cleanServiceName;
      if (!isAllLocations) params['p_location_key'] = cleanLocation;
      if (startDate != null) {
        params['p_start_date'] = startDate.toIso8601String().split('T').first;
      }
      if (endDate != null) {
        params['p_end_date'] = endDate.toIso8601String().split('T').first;
      }

      final response = await _supabase.rpc('get_historical_booking_demand', params: params);

      final List<dynamic> rows = response is List ? response : [];
      final List<DailyDemandPoint> points = rows
          .map((row) => DailyDemandPoint.fromJson(Map<String, dynamic>.from(row as Map)))
          .toList();

      if (points.isNotEmpty) {
        return _engine.prepareContinuousSeries(
          points,
          fallbackServiceName: isAllServices ? 'All Services' : cleanServiceName,
          fallbackLocationKey: isAllLocations ? 'All' : cleanLocation,
        );
      }
    } catch (e) {
      debugPrint('[DemandForecastRepo] RPC get_historical_booking_demand note ($e), trying direct bookings query.');
    }

    // Direct real-database aggregation fallback from public.bookings (zero synthetic data)
    try {
      final rows = await _supabase
          .from('bookings')
          .select('''
            id, service_id, status, scheduled_date, created_at,
            services(name),
            addresses(area, city),
            workers(location_tag, city, district)
          ''')
          .order('created_at', ascending: true);

      final serviceStem = !isAllServices
          ? cleanServiceName.toLowerCase().split(RegExp(r'\s+')).first
          : '';
      final stemPrefix = serviceStem.length >= 5 ? serviceStem.substring(0, 5) : serviceStem;
      final locLower = !isAllLocations ? cleanLocation.toLowerCase() : '';

      final List<DailyDemandPoint> points = [];
      for (final r in (rows as List)) {
        final row = Map<String, dynamic>.from(r as Map);
        final status = (row['status']?.toString().toLowerCase() ?? '');
        if (status == 'cancelled' || status == 'rejected') continue;

        final bServiceId = row['service_id']?.toString();
        final sMap = row['services'] as Map<String, dynamic>?;
        final sName = (sMap?['name']?.toString() ?? 'Service').trim();
        if (serviceId != null && serviceId.isNotEmpty && bServiceId != serviceId) {
          if (isAllServices) continue;
        }
        if (!isAllServices && stemPrefix.isNotEmpty) {
          final lowerName = sName.toLowerCase();
          if (!lowerName.contains(cleanServiceName.toLowerCase()) && !lowerName.contains(stemPrefix)) {
            continue;
          }
        }

        final aMap = row['addresses'] as Map<String, dynamic>?;
        final wMap = row['workers'] as Map<String, dynamic>?;
        final locLabel = (aMap?['area']?.toString().trim().isNotEmpty == true)
            ? aMap!['area'].toString().trim()
            : (aMap?['city']?.toString().trim().isNotEmpty == true)
                ? aMap!['city'].toString().trim()
                : (wMap?['location_tag']?.toString().trim().isNotEmpty == true)
                    ? wMap!['location_tag'].toString().trim()
                    : (wMap?['city']?.toString().trim() ?? 'All');

        if (!isAllLocations) {
          final blob = '${aMap?['area'] ?? ''} ${aMap?['city'] ?? ''} ${wMap?['location_tag'] ?? ''} ${wMap?['city'] ?? ''} ${wMap?['district'] ?? ''}'.toLowerCase();
          if (!blob.contains(locLower)) continue;
        }

        final rawDate = (row['scheduled_date'] ?? row['created_at'])?.toString();
        final dt = rawDate != null ? DateTime.tryParse(rawDate) : null;
        if (dt == null) continue;
        final day = DateTime(dt.year, dt.month, dt.day);
        if (startDate != null && day.isBefore(DateTime(startDate.year, startDate.month, startDate.day))) continue;
        if (endDate != null && day.isAfter(DateTime(endDate.year, endDate.month, endDate.day))) continue;

        points.add(DailyDemandPoint(
          date: day,
          serviceId: bServiceId,
          serviceName: sName,
          locationKey: locLabel,
          count: 1.0,
          isSynthetic: false,
        ));
      }

      if (points.isNotEmpty) {
        return _engine.prepareContinuousSeries(
          points,
          fallbackServiceName: isAllServices ? 'All Services' : cleanServiceName,
          fallbackLocationKey: isAllLocations ? 'All' : cleanLocation,
        );
      }
    } catch (e) {
      debugPrint('[DemandForecastRepo] Direct bookings aggregation error: $e');
    }

    return [];
  }

  @override
  Future<DemandForecastResult> getOrGenerateForecast({
    String? serviceId,
    String serviceName = 'All Services',
    String locationKey = 'All',
    int horizonDays = DemandForecastConfig.defaultHorizonDays,
    String modelType = 'primary_holt_winters',
    bool forceRefresh = false,
  }) async {
    final history = await getHistoricalDemand(
      serviceId: serviceId,
      serviceName: serviceName,
      locationKey: locationKey,
      useSyntheticBenchmarkIfSparse: false,
    );

    // Retrieve exact real active verified worker count in DB matching trade & location
    int activeWorkers = 0;
    try {
      final rows = await _supabase
          .from('workers')
          .select('id, trade, primary_skill, location_tag, city, district, worker_status, is_available');
      final isAllSvc = serviceName.trim().isEmpty ||
          serviceName.toLowerCase().startsWith('all');
      final svcFirst = serviceName.trim().toLowerCase().split(RegExp(r'\s+')).first;
      final svcStem = svcFirst.length >= 5 ? svcFirst.substring(0, 5) : svcFirst;
      final isAllLoc = locationKey.trim().isEmpty ||
          locationKey.toLowerCase().startsWith('all');
      final locLower = locationKey.trim().toLowerCase();

      int count = 0;
      for (final r in (rows as List)) {
        final st = (r['worker_status']?.toString().toUpperCase() ?? '');
        if (st != 'ACTIVE' && st != 'APPROVED') continue;
        if (r['is_available'] == false) continue;

        if (!isAllSvc && svcStem.isNotEmpty) {
          final tr = '${r['trade'] ?? ''} ${r['primary_skill'] ?? ''}'.toLowerCase();
          if (!tr.contains(svcStem)) continue;
        }
        if (!isAllLoc) {
          final locBlob = '${r['location_tag'] ?? ''} ${r['city'] ?? ''} ${r['district'] ?? ''}'.toLowerCase();
          if (!locBlob.contains(locLower)) continue;
        }
        count++;
      }
      activeWorkers = count;
    } catch (_) {}

    if (history.isEmpty) {
      return DemandForecastResult(
        serviceId: serviceId,
        serviceName: serviceName,
        locationKey: locationKey,
        historicalPoints: const [],
        forecasts: const [],
        modelVersion: DemandForecastConfig.defaultModelVersion,
        generatedAt: DateTime.now(),
        isSynthetic: false,
        evaluationMetrics: null,
        supplyInsight: CooperativeSupplyInsight(
          forecastedDailyAverage: 0.0,
          activeWorkerSupply: activeWorkers,
          capacityRatio: 1.0,
          status: SupplyGapStatus.insufficientData,
          recommendationText: activeWorkers > 0
              ? 'No real bookings recorded yet for $serviceName ($locationKey). $activeWorkers verified artisan(s) are currently active.'
              : 'No real bookings or active artisans recorded yet for $serviceName ($locationKey).',
        ),
      );
    }

    // Compute forecasts strictly from realized DB demand
    final List<DemandForecastItem> forecasts;
    final String modelVersion;

    switch (modelType) {
      case 'naive':
        forecasts = _engine.forecastNaive(history, horizonDays);
        modelVersion = 'naive_v1';
        break;
      case 'moving_average':
        forecasts = _engine.forecastMovingAverage(history, horizonDays, windowSize: 7);
        modelVersion = 'moving_average_v1';
        break;
      case 'seasonal_naive':
        forecasts = _engine.forecastSeasonalNaive(history, horizonDays, seasonPeriod: 7);
        modelVersion = 'seasonal_naive_v1';
        break;
      case 'primary_holt_winters':
      default:
        forecasts = _engine.forecastHoltWinters(history, horizonDays);
        modelVersion = DemandForecastConfig.defaultModelVersion;
        break;
    }

    final supplyInsight = _engine.computeSupplyInsight(
      forecasts: forecasts,
      activeWorkerSupply: activeWorkers,
      historicalDaysCount: history.length,
    );

    ForecastEvaluationMetrics? metrics;
    if (history.length >= 4) {
      final testDays = history.length >= 14 ? 7 : 1;
      final comparisons = _engine.compareModelsChronologically(history, testDays: testDays);
      metrics = comparisons[modelType] ?? comparisons['primary_holt_winters'];
    }

    return DemandForecastResult(
      serviceId: serviceId,
      serviceName: serviceName,
      locationKey: locationKey,
      historicalPoints: history,
      forecasts: forecasts,
      modelVersion: modelVersion,
      generatedAt: DateTime.now(),
      isSynthetic: false,
      evaluationMetrics: metrics,
      supplyInsight: supplyInsight,
    );
  }

  @override
  Future<Map<String, ForecastEvaluationMetrics>> getModelComparison({
    String? serviceId,
    String? serviceName,
    String? locationKey,
  }) async {
    final history = await getHistoricalDemand(
      serviceId: serviceId,
      serviceName: serviceName,
      locationKey: locationKey,
      useSyntheticBenchmarkIfSparse: false,
    );
    if (history.length < 4) return {};
    final testDays = history.length >= 14 ? 7 : 1;
    return _engine.compareModelsChronologically(history, testDays: testDays);
  }
}
