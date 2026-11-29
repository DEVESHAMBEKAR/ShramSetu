import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/dependency_injection.dart';
import '../models/booking_status.dart';
import 'local_storage_service.dart';
import 'location_service.dart';

/// Real-time GPS coordinate payload shared point-to-point between Worker and Customer.
class LiveWorkerPosition {
  final String workerId;
  final String? bookingId;
  final double latitude;
  final double longitude;
  final double? originLatitude;
  final double? originLongitude;
  final double? heading;
  final double? speedMps;
  final double? accuracyMeters;
  final DateTime updatedAt;

  const LiveWorkerPosition({
    required this.workerId,
    this.bookingId,
    required this.latitude,
    required this.longitude,
    this.originLatitude,
    this.originLongitude,
    this.heading,
    this.speedMps,
    this.accuracyMeters,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'worker_id': workerId,
        if (bookingId != null && bookingId!.isNotEmpty) 'booking_id': bookingId,
        'latitude': latitude,
        'longitude': longitude,
        if (originLatitude != null) 'origin_latitude': originLatitude,
        if (originLongitude != null) 'origin_longitude': originLongitude,
        if (heading != null) 'heading': heading,
        if (speedMps != null) 'speed_mps': speedMps,
        if (accuracyMeters != null) 'accuracy': accuracyMeters,
        'updated_at': updatedAt.toUtc().toIso8601String(),
      };

  static LiveWorkerPosition? fromJson(Map<String, dynamic> raw) {
    final payload = raw['payload'] is Map
        ? Map<String, dynamic>.from(raw['payload'] as Map)
        : raw;

    final lat = (payload['latitude'] as num?)?.toDouble();
    final lng = (payload['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null || lat == 0.0 || lng == 0.0) return null;

    final workerId = payload['worker_id']?.toString() ?? '';
    if (workerId.isEmpty) return null;

    final origLat = (payload['origin_latitude'] as num?)?.toDouble();
    final origLng = (payload['origin_longitude'] as num?)?.toDouble();

    final updatedRaw = payload['updated_at']?.toString();
    final updatedAt = (updatedRaw != null ? DateTime.tryParse(updatedRaw) : null) ??
        DateTime.now().toUtc();

    return LiveWorkerPosition(
      workerId: workerId,
      bookingId: payload['booking_id']?.toString(),
      latitude: lat,
      longitude: lng,
      originLatitude: (origLat != null && origLat != 0.0) ? origLat : null,
      originLongitude: (origLng != null && origLng != 0.0) ? origLng : null,
      heading: (payload['heading'] as num?)?.toDouble(),
      speedMps: (payload['speed_mps'] as num?)?.toDouble(),
      accuracyMeters: (payload['accuracy'] as num?)?.toDouble(),
      updatedAt: updatedAt,
    );
  }
}

/// Manages real-time point-to-point worker GPS broadcasting, Supabase Realtime
/// Broadcast + Presence sync, and open-source OSRM street route geometry.
class LiveLocationTrackingService {
  LiveLocationTrackingService._();
  static final LiveLocationTrackingService instance = LiveLocationTrackingService._();

  final Map<String, LiveWorkerPosition> _latestByWorker = {};
  final Map<String, (double, double)> _acceptOriginsByBooking = {};
  final Map<String, Map<String, DateTime>> _stepTimestamps = {};
  final StreamController<LiveWorkerPosition> _localUpdates =
      StreamController<LiveWorkerPosition>.broadcast();
  final StreamController<Map<String, dynamic>> _localStatusUpdates =
      StreamController<Map<String, dynamic>>.broadcast();

  String? _activeWorkerId;
  String? _activeBookingId;
  (double, double)? _activeTripOrigin;
  RealtimeChannel? _publisherChannel;
  bool _publisherSubscribed = false;
  StreamSubscription<LocationCoordinates>? _gpsStreamSub;
  Timer? _heartbeatTimer;
  DateTime? _lastBroadcastAt;

  // Lightweight OSRM driving route cache keyed by quantized (~50m) endpoint pairs
  final Map<String, List<(double, double)>> _routeCache = {};

  SupabaseClient? _safeSupabase() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Synchronously returns the most recently observed live position for [workerId].
  LiveWorkerPosition? getLatestPosition(String workerId) => _latestByWorker[workerId];

  /// Stores the coordinate where the worker accepted a specific booking request.
  void setAcceptOrigin({
    required String bookingId,
    required double latitude,
    required double longitude,
  }) {
    if (bookingId.trim().isEmpty || latitude == 0.0 || longitude == 0.0) return;
    _acceptOriginsByBooking[bookingId] = (latitude, longitude);
    LocalStorageService.setString('booking_accept_lat_$bookingId', latitude.toString());
    LocalStorageService.setString('booking_accept_lng_$bookingId', longitude.toString());
  }

  /// Returns the saved coordinate where the worker accepted [bookingId], if available.
  (double, double)? getAcceptOrigin(String bookingId) {
    if (bookingId.trim().isEmpty) return null;
    final mem = _acceptOriginsByBooking[bookingId];
    if (mem != null) return mem;

    final latRaw = LocalStorageService.getString('booking_accept_lat_$bookingId');
    final lngRaw = LocalStorageService.getString('booking_accept_lng_$bookingId');
    final lat = double.tryParse(latRaw ?? '');
    final lng = double.tryParse(lngRaw ?? '');
    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      _acceptOriginsByBooking[bookingId] = (lat, lng);
      return (lat, lng);
    }
    return null;
  }

  /// Records the real-time timestamp when [bookingId] reaches [status].
  void recordStatusTimestamp(String bookingId, BookingStatus status, {DateTime? at}) {
    if (bookingId.trim().isEmpty) return;
    final now = at ?? DateTime.now();
    final key = status.toDbString();
    (_stepTimestamps[bookingId] ??= {})[key] = now;
    LocalStorageService.setString(
      'booking_step_ts_${bookingId}_$key',
      now.toIso8601String(),
    );
  }

  /// Retrieves the recorded timestamp for [bookingId] at [status], if available.
  DateTime? getStatusTimestamp(String bookingId, BookingStatus status) {
    if (bookingId.trim().isEmpty) return null;
    final key = status.toDbString();
    final mem = _stepTimestamps[bookingId]?[key];
    if (mem != null) return mem;

    final raw = LocalStorageService.getString('booking_step_ts_${bookingId}_$key');
    final parsed = raw != null ? DateTime.tryParse(raw) : null;
    if (parsed != null) {
      (_stepTimestamps[bookingId] ??= {})[key] = parsed;
    }
    return parsed;
  }

  /// Formats a recorded step timestamp as local `h:mm AM/PM`, or returns [fallback].
  String formatStepTime(
    String bookingId,
    BookingStatus status, {
    DateTime? explicitTime,
    String fallback = 'Pending',
  }) {
    final dt = explicitTime ?? getStatusTimestamp(bookingId, status);
    if (dt == null) return fallback;
    final local = dt.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  /// Broadcasts an immediate booking status change over Supabase Realtime Broadcast so
  /// connected Customer UIs update milestones sub-second without waiting for WAL/polling.
  Future<void> publishBookingStatus({
    required String bookingId,
    required BookingStatus status,
    String? workerId,
    DateTime? timestamp,
  }) async {
    final ts = timestamp ?? DateTime.now();
    recordStatusTimestamp(bookingId, status, at: ts);

    final payload = <String, dynamic>{
      'booking_id': bookingId,
      if (workerId != null && workerId.isNotEmpty) 'worker_id': workerId,
      'status': status.toDbString(),
      'updated_at': ts.toUtc().toIso8601String(),
    };

    if (!_localStatusUpdates.isClosed) {
      _localStatusUpdates.add(payload);
    }

    if (_publisherChannel != null && _publisherSubscribed) {
      try {
        await _publisherChannel!.sendBroadcastMessage(
          event: 'booking_status',
          payload: payload,
        );
      } catch (_) {}
    }

    final client = _safeSupabase();
    if (client != null && bookingId.trim().isNotEmpty) {
      try {
        final ch = client.channel('booking_status_$bookingId');
        ch.subscribe((subStatus, [error]) async {
          if (subStatus == RealtimeSubscribeStatus.subscribed) {
            try {
              await ch.sendBroadcastMessage(event: 'booking_status', payload: payload);
            } catch (_) {}
            Future.delayed(const Duration(seconds: 2), () {
              client.removeChannel(ch).catchError((_) => '');
            });
          }
        });
      } catch (_) {}
    }
  }

  /// Subscribes to instant status broadcasts for [bookingId] (and optional [workerId]).
  Stream<Map<String, dynamic>> watchBookingStatusUpdates({
    required String bookingId,
    String? workerId,
  }) {
    late StreamController<Map<String, dynamic>> controller;
    RealtimeChannel? bookingCh;
    RealtimeChannel? workerCh;
    StreamSubscription<Map<String, dynamic>>? localSub;

    void emitStatus(Map<String, dynamic> raw) {
      if (controller.isClosed) return;
      final payload = raw['payload'] is Map
          ? Map<String, dynamic>.from(raw['payload'] as Map)
          : raw;
      if (payload['booking_id']?.toString() != bookingId) return;
      final statusStr = payload['status']?.toString();
      if (statusStr == null || statusStr.isEmpty) return;
      final parsedAt = DateTime.tryParse(payload['updated_at']?.toString() ?? '');
      recordStatusTimestamp(
        bookingId,
        BookingStatus.fromDbString(statusStr),
        at: parsedAt ?? DateTime.now(),
      );
      controller.add(payload);
    }

    controller = StreamController<Map<String, dynamic>>.broadcast(
      onListen: () {
        localSub = _localStatusUpdates.stream
            .where((p) => p['booking_id']?.toString() == bookingId)
            .listen(emitStatus);

        final client = _safeSupabase();
        if (client != null && bookingId.trim().isNotEmpty) {
          try {
            bookingCh = client.channel('booking_status_$bookingId');
            bookingCh!
                .onBroadcast(event: 'booking_status', callback: emitStatus)
                .subscribe();
          } catch (_) {}

          if (workerId != null && workerId.trim().isNotEmpty) {
            try {
              workerCh = client.channel('live_tracking_worker_$workerId');
              workerCh!
                  .onBroadcast(event: 'booking_status', callback: emitStatus)
                  .subscribe();
            } catch (_) {}
          }
        }
      },
      onCancel: () async {
        await localSub?.cancel();
        if (bookingCh != null) {
          try {
            await _safeSupabase()?.removeChannel(bookingCh!);
          } catch (_) {}
        }
        if (workerCh != null) {
          try {
            await _safeSupabase()?.removeChannel(workerCh!);
          } catch (_) {}
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  /// Captures the worker's GPS when accepting an order request WITHOUT starting continuous travel streaming.
  /// Persists the anchor for [bookingId] so live travel tracing starts from this exact spot.
  Future<(double, double)?> captureAcceptOrigin({
    required String workerId,
    required String bookingId,
    bool persistToDb = true,
  }) async {
    if (workerId.trim().isEmpty || bookingId.trim().isEmpty) return null;
    try {
      final pos = await DI.locationService.getCurrentPosition(
        timeout: const Duration(seconds: 6),
      );
      if (pos.isSuccess && pos.coordinates != null) {
        final coords = pos.coordinates!;
        if (coords.latitude != 0.0 && coords.longitude != 0.0) {
          setAcceptOrigin(
            bookingId: bookingId,
            latitude: coords.latitude,
            longitude: coords.longitude,
          );
          await _ensurePublisherChannel(workerId);
          await publishPosition(
            LiveWorkerPosition(
              workerId: workerId,
              bookingId: bookingId,
              latitude: coords.latitude,
              longitude: coords.longitude,
              originLatitude: coords.latitude,
              originLongitude: coords.longitude,
              accuracyMeters: coords.accuracy,
              updatedAt: DateTime.now().toUtc(),
            ),
            persistToDb: persistToDb,
          );
          return (coords.latitude, coords.longitude);
        }
      }
    } catch (e) {
      debugPrint('[LiveTracking] Accept origin capture note: $e');
    }
    return getAcceptOrigin(bookingId);
  }

  /// Starts continuous real-time GPS tracking and broadcasting for [workerId].
  /// Anchors the initial travel point and route origin to the booking's accept location if captured.
  Future<void> startWorkerTracking({
    required String workerId,
    String? bookingId,
    double? originLat,
    double? originLng,
    bool persistToDb = true,
  }) async {
    if (workerId.trim().isEmpty) return;

    final resolvedOrigin = (originLat != null && originLng != null && originLat != 0.0 && originLng != 0.0)
        ? (originLat, originLng)
        : (bookingId != null && bookingId.isNotEmpty ? getAcceptOrigin(bookingId) : null);

    if (_activeWorkerId == workerId && _gpsStreamSub != null) {
      if (bookingId != null && bookingId.isNotEmpty) {
        _activeBookingId = bookingId;
      }
      if (resolvedOrigin != null) {
        _activeTripOrigin ??= resolvedOrigin;
      }
      return;
    }

    await stopWorkerTracking();
    _activeWorkerId = workerId;
    _activeBookingId = bookingId;
    _activeTripOrigin = resolvedOrigin;

    await _ensurePublisherChannel(workerId);

    // 1. Seed live tracing immediately from the exact accept location when starting travel
    if (_activeTripOrigin != null) {
      final (oLat, oLng) = _activeTripOrigin!;
      _lastBroadcastAt = DateTime.now();
      await publishPosition(
        LiveWorkerPosition(
          workerId: workerId,
          bookingId: bookingId,
          latitude: oLat,
          longitude: oLng,
          originLatitude: oLat,
          originLongitude: oLng,
          updatedAt: DateTime.now().toUtc(),
        ),
        persistToDb: persistToDb,
      );
    }

    // 2. Capture fresh live GPS movement after departure
    await captureAndPublishOnce(
      workerId: workerId,
      bookingId: bookingId,
      persistToDb: persistToDb,
    );

    // 3. Listen to OS/Browser continuous GPS stream
    try {
      final locService = LocationService();
      _gpsStreamSub = locService.watchPositionStream(distanceFilterMeters: 8).listen(
        (coords) {
          _activeTripOrigin ??= (coords.latitude, coords.longitude);
          _lastBroadcastAt = DateTime.now();
          publishPosition(
            LiveWorkerPosition(
              workerId: workerId,
              bookingId: _activeBookingId,
              latitude: coords.latitude,
              longitude: coords.longitude,
              originLatitude: _activeTripOrigin?.$1,
              originLongitude: _activeTripOrigin?.$2,
              accuracyMeters: coords.accuracy,
              updatedAt: DateTime.now().toUtc(),
            ),
            persistToDb: persistToDb,
          );
        },
        onError: (e) {
          debugPrint('[LiveTracking] GPS stream note: $e');
        },
      );
    } catch (e) {
      debugPrint('[LiveTracking] Could not start GPS stream: $e');
    }

    // 4. Periodic heartbeat fallback for platforms where continuous stream throttles
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      final last = _lastBroadcastAt;
      if (last != null && DateTime.now().difference(last) < const Duration(seconds: 5)) {
        return;
      }
      await captureAndPublishOnce(
        workerId: workerId,
        bookingId: _activeBookingId,
        persistToDb: persistToDb,
      );
    });
  }

  Future<void> _ensurePublisherChannel(String workerId) async {
    final client = _safeSupabase();
    if (client == null) return;

    try {
      _publisherChannel = client.channel('live_tracking_worker_$workerId');
      _publisherChannel!.subscribe((status, [error]) {
        _publisherSubscribed = status == RealtimeSubscribeStatus.subscribed;
        if (_publisherSubscribed && _latestByWorker[workerId] != null) {
          final pos = _latestByWorker[workerId]!;
          _publisherChannel?.track(pos.toJson());
          _publisherChannel?.sendBroadcastMessage(
            event: 'worker_location',
            payload: pos.toJson(),
          );
        }
      });
    } catch (e) {
      debugPrint('[LiveTracking] Publisher channel setup error: $e');
    }
  }

  /// Captures one GPS position and publishes it immediately.
  Future<void> captureAndPublishOnce({
    required String workerId,
    String? bookingId,
    bool persistToDb = true,
  }) async {
    if (workerId.trim().isEmpty) return;
    try {
      final pos = await DI.locationService.getCurrentPosition(
        timeout: const Duration(seconds: 6),
      );
      if (pos.isSuccess && pos.coordinates != null) {
        final effectiveBookingId = bookingId ?? _activeBookingId;
        final savedOrigin = _activeTripOrigin ??
            (effectiveBookingId != null ? getAcceptOrigin(effectiveBookingId) : null) ??
            (pos.coordinates!.latitude, pos.coordinates!.longitude);
        _activeTripOrigin ??= savedOrigin;
        _lastBroadcastAt = DateTime.now();
        await publishPosition(
          LiveWorkerPosition(
            workerId: workerId,
            bookingId: effectiveBookingId,
            latitude: pos.coordinates!.latitude,
            longitude: pos.coordinates!.longitude,
            originLatitude: savedOrigin.$1,
            originLongitude: savedOrigin.$2,
            accuracyMeters: pos.coordinates!.accuracy,
            updatedAt: DateTime.now().toUtc(),
          ),
          persistToDb: persistToDb,
        );
      }
    } catch (e) {
      debugPrint('[LiveTracking] Single capture note: $e');
    }
  }

  /// Publishes [pos] over local stream, Supabase Realtime Broadcast+Presence, and DB fallback.
  Future<void> publishPosition(
    LiveWorkerPosition pos, {
    bool persistToDb = true,
  }) async {
    _latestByWorker[pos.workerId] = pos;
    if (!_localUpdates.isClosed) {
      _localUpdates.add(pos);
    }

    if (_publisherChannel != null && _publisherSubscribed) {
      try {
        await Future.wait([
          _publisherChannel!.sendBroadcastMessage(
            event: 'worker_location',
            payload: pos.toJson(),
          ),
          _publisherChannel!.track(pos.toJson()),
        ]);
      } catch (e) {
        debugPrint('[LiveTracking] Broadcast/track error: $e');
      }
    } else if (_safeSupabase() != null && _activeWorkerId == pos.workerId && _publisherChannel == null) {
      await _ensurePublisherChannel(pos.workerId);
    }

    if (persistToDb) {
      try {
        await DI.workerRepo.updateWorkerLocation(
          pos.workerId,
          latitude: pos.latitude,
          longitude: pos.longitude,
        );
      } catch (_) {}
    }
  }

  /// Stops active worker GPS streaming and cleans up Realtime channels.
  Future<void> stopWorkerTracking() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _gpsStreamSub?.cancel();
    _gpsStreamSub = null;
    _activeWorkerId = null;
    _activeBookingId = null;
    _activeTripOrigin = null;
    _publisherSubscribed = false;

    final ch = _publisherChannel;
    _publisherChannel = null;
    if (ch != null) {
      try {
        await ch.untrack();
      } catch (_) {}
      try {
        await _safeSupabase()?.removeChannel(ch);
      } catch (_) {}
    }
  }

  /// Subscribes to real-time GPS updates for [workerId] via Presence Sync + Broadcast + local updates.
  Stream<LiveWorkerPosition> watchWorkerLocation(String workerId) {
    late StreamController<LiveWorkerPosition> controller;
    RealtimeChannel? channel;
    StreamSubscription<LiveWorkerPosition>? localSub;

    void emitPos(LiveWorkerPosition? pos) {
      if (pos == null || controller.isClosed) return;
      final existing = _latestByWorker[workerId];
      if (existing != null && existing.updatedAt.isAfter(pos.updatedAt)) {
        return;
      }
      _latestByWorker[workerId] = pos;
      controller.add(pos);
    }

    controller = StreamController<LiveWorkerPosition>.broadcast(
      onListen: () {
        final cached = _latestByWorker[workerId];
        if (cached != null) {
          controller.add(cached);
        }

        localSub = _localUpdates.stream
            .where((pos) => pos.workerId == workerId)
            .listen(emitPos);

        final client = _safeSupabase();
        if (client != null && workerId.trim().isNotEmpty) {
          try {
            channel = client.channel('live_tracking_worker_$workerId');
            channel!
                .onBroadcast(
                  event: 'worker_location',
                  callback: (payload) => emitPos(LiveWorkerPosition.fromJson(payload)),
                )
                .onPresenceSync((_) {
                  final states = channel?.presenceState() ?? const [];
                  LiveWorkerPosition? newest;
                  for (final s in states) {
                    for (final p in s.presences) {
                      final parsed = LiveWorkerPosition.fromJson(p.payload);
                      if (parsed != null &&
                          (newest == null || parsed.updatedAt.isAfter(newest.updatedAt))) {
                        newest = parsed;
                      }
                    }
                  }
                  emitPos(newest);
                })
                .subscribe();
          } catch (e) {
            debugPrint('[LiveTracking] Subscriber error: $e');
          }
        }
      },
      onCancel: () async {
        await localSub?.cancel();
        if (channel != null) {
          try {
            await _safeSupabase()?.removeChannel(channel!);
          } catch (_) {}
          channel = null;
        }
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  /// Fetches real point-to-point road polyline between worker and customer using free OSRM API.
  /// Returns null gracefully when offline or throttled so UI can fall back to straight vector.
  Future<List<(double, double)>?> fetchDrivingRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) async {
    final key =
        '${fromLat.toStringAsFixed(3)},${fromLng.toStringAsFixed(3)}->'
        '${toLat.toStringAsFixed(3)},${toLng.toStringAsFixed(3)}';
    final cached = _routeCache[key];
    if (cached != null) return cached;

    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '$fromLng,$fromLat;$toLng,$toLat?overview=simplified&geometries=geojson',
      );
      final resp = await http.get(url).timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body) as Map<String, dynamic>?;
      final routes = decoded?['routes'] as List?;
      if (routes == null || routes.isEmpty) return null;

      final coords = (routes.first as Map)['geometry']?['coordinates'] as List?;
      if (coords == null || coords.length < 2) return null;

      final pts = <(double, double)>[];
      for (final c in coords) {
        if (c is List && c.length >= 2) {
          final lng = (c[0] as num).toDouble();
          final lat = (c[1] as num).toDouble();
          pts.add((lat, lng));
        }
      }
      if (pts.length >= 2) {
        if (_routeCache.length > 40) _routeCache.clear();
        _routeCache[key] = pts;
        return pts;
      }
    } catch (_) {
      // Silent fallback to direct point-to-point corridor
    }
    return null;
  }
}
