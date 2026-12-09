import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../core/config/app_config.dart';
import '../../core/models/booking_status.dart';
import '../../core/services/live_location_tracking_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/distance_calculator.dart';
import 'map_location_picker_screen.dart' show MapProjection;

/// Lightweight marker model for Federation Admin / Super Admin fleet tracking.
class FleetDeliveryMarker {
  final String bookingId;
  final String workerName;
  final String customerName;
  final String serviceName;
  final BookingStatus status;
  final double workerLat;
  final double workerLng;
  final double customerLat;
  final double customerLng;

  const FleetDeliveryMarker({
    required this.bookingId,
    required this.workerName,
    required this.customerName,
    required this.serviceName,
    required this.status,
    required this.workerLat,
    required this.workerLng,
    required this.customerLat,
    required this.customerLng,
  });
}

class FleetWorkerMarker {
  final String workerId;
  final String name;
  final String trade;
  final double latitude;
  final double longitude;
  final bool isAvailable;

  const FleetWorkerMarker({
    required this.workerId,
    required this.name,
    required this.trade,
    required this.latitude,
    required this.longitude,
    required this.isAvailable,
  });
}

/// Real street-tile map HUD for Zepto-style live worker-to-customer delivery tracking.
/// Renders OpenStreetMap / CartoDB Slippy tiles cleanly across Mobile & Web.
class LiveDeliveryMapWidget extends StatefulWidget {
  final double workerLat;
  final double workerLng;
  final double customerLat;
  final double customerLng;
  final double? originLat;
  final double? originLng;
  final String workerName;
  final String customerLabel;
  final BookingStatus status;
  final double height;
  final bool isLiveGps;
  final bool enableRoadRouting;
  final List<(double, double)>? routePoints;

  const LiveDeliveryMapWidget({
    super.key,
    required this.workerLat,
    required this.workerLng,
    required this.customerLat,
    required this.customerLng,
    this.originLat,
    this.originLng,
    required this.workerName,
    this.customerLabel = 'Customer',
    required this.status,
    this.height = 250,
    this.isLiveGps = false,
    this.enableRoadRouting = true,
    this.routePoints,
  });

  @override
  State<LiveDeliveryMapWidget> createState() => _LiveDeliveryMapWidgetState();
}

class _LiveDeliveryMapWidgetState extends State<LiveDeliveryMapWidget>
    with TickerProviderStateMixin {
  late double _centerLat;
  late double _centerLng;
  late int _zoom;
  late final AnimationController _pulseController;
  late final AnimationController _moveController;
  late double _fromWorkerLat;
  late double _fromWorkerLng;
  late double _toWorkerLat;
  late double _toWorkerLng;
  bool _userAdjustedViewport = false;
  List<(double, double)>? _fetchedRoutePts;
  String? _lastRouteKey;

  double get _currentWorkerLat {
    final t = Curves.easeOutCubic.transform(_moveController.value);
    return ui.lerpDouble(_fromWorkerLat, _toWorkerLat, t) ?? _toWorkerLat;
  }

  double get _currentWorkerLng {
    final t = Curves.easeOutCubic.transform(_moveController.value);
    return ui.lerpDouble(_fromWorkerLng, _toWorkerLng, t) ?? _toWorkerLng;
  }

  @override
  void initState() {
    super.initState();
    _fromWorkerLat = widget.workerLat;
    _fromWorkerLng = widget.workerLng;
    _toWorkerLat = widget.workerLat;
    _toWorkerLng = widget.workerLng;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
    _moveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
      value: 1.0,
    );
    _fitBounds();
    _maybeRefreshRoadRoute();
  }

  @override
  void didUpdateWidget(covariant LiveDeliveryMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final workerMoved = oldWidget.workerLat != widget.workerLat ||
        oldWidget.workerLng != widget.workerLng;
    final customerMoved = oldWidget.customerLat != widget.customerLat ||
        oldWidget.customerLng != widget.customerLng;

    if (workerMoved) {
      _fromWorkerLat = _currentWorkerLat;
      _fromWorkerLng = _currentWorkerLng;
      _toWorkerLat = widget.workerLat;
      _toWorkerLng = widget.workerLng;
      _moveController.forward(from: 0.0);
    }

    if ((workerMoved || customerMoved) && !_userAdjustedViewport) {
      _fitBounds();
    }
    if (workerMoved || customerMoved || oldWidget.routePoints != widget.routePoints) {
      _maybeRefreshRoadRoute();
    }
  }

  Future<void> _maybeRefreshRoadRoute() async {
    if (widget.routePoints != null || !widget.enableRoadRouting) return;
    final key =
        '${widget.workerLat.toStringAsFixed(3)},${widget.workerLng.toStringAsFixed(3)}->'
        '${widget.customerLat.toStringAsFixed(3)},${widget.customerLng.toStringAsFixed(3)}';
    if (_lastRouteKey == key) return;
    _lastRouteKey = key;

    final pts = await LiveLocationTrackingService.instance.fetchDrivingRoute(
      fromLat: widget.workerLat,
      fromLng: widget.workerLng,
      toLat: widget.customerLat,
      toLng: widget.customerLng,
    );
    if (mounted && pts != null && _lastRouteKey == key) {
      setState(() => _fetchedRoutePts = pts);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _moveController.dispose();
    super.dispose();
  }

  void _fitBounds() {
    _centerLat = (widget.workerLat + widget.customerLat) / 2.0;
    _centerLng = (widget.workerLng + widget.customerLng) / 2.0;
    final distKm = HaversineDistanceUtil.calculateDistance(
          widget.workerLat,
          widget.workerLng,
          widget.customerLat,
          widget.customerLng,
        ) ??
        1.5;
    if (distKm < 0.35) {
      _zoom = 16;
    } else if (distKm < 1.5) {
      _zoom = 15;
    } else if (distKm < 4.5) {
      _zoom = 14;
    } else if (distKm < 10.0) {
      _zoom = 13;
    } else {
      _zoom = 11;
    }
  }

  Offset _latLngToPixel(double lat, double lng, double width, double height) {
    final centerTileX = MapProjection.lngToTileX(_centerLng, _zoom);
    final centerTileY = MapProjection.latToTileY(_centerLat, _zoom);
    final ptTileX = MapProjection.lngToTileX(lng, _zoom);
    final ptTileY = MapProjection.latToTileY(lat, _zoom);
    return Offset(
      (ptTileX - centerTileX) * 256.0 + width / 2.0,
      (ptTileY - centerTileY) * 256.0 + height / 2.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final liveDistanceKm = HaversineDistanceUtil.calculateDistance(
          widget.workerLat,
          widget.workerLng,
          widget.customerLat,
          widget.customerLng,
        ) ??
        0.8;
    final etaMins = max(1, (liveDistanceKm * 4.5).round());

    final String statusPill;
    final Color statusColor;
    switch (widget.status) {
      case BookingStatus.onTheWay:
        statusPill = 'LIVE EN ROUTE • ${liveDistanceKm.toStringAsFixed(1)} km ($etaMins mins)';
        statusColor = AppColors.terracottaSaffron;
        break;
      case BookingStatus.arrived:
        statusPill = 'ARRIVED AT DOORSTEP';
        statusColor = AppColors.forestGreen;
        break;
      case BookingStatus.inProgress:
        statusPill = 'SERVICE UNDERWAY ON SITE';
        statusColor = AppColors.primary;
        break;
      case BookingStatus.completed:
        statusPill = 'COMPLETED & VERIFIED';
        statusColor = AppColors.forestGreen;
        break;
      case BookingStatus.cancelled:
      case BookingStatus.rejected:
        statusPill = 'ORDER CANCELLED';
        statusColor = AppColors.error;
        break;
      default:
        statusPill = 'ASSIGNED • ${liveDistanceKm.toStringAsFixed(1)} km AWAY';
        statusColor = AppColors.primary;
    }

    return Container(
      height: widget.height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFE2E8F0),
        borderRadius: AppRadius.radiusXl,
        border: Border.all(color: AppColors.outlineVariant),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8)],
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;

          final centerTileX = MapProjection.lngToTileX(_centerLng, _zoom);
          final centerTileY = MapProjection.latToTileY(_centerLat, _zoom);
          final numTilesX = (width / 256.0).ceil() + 2;
          final numTilesY = (height / 256.0).ceil() + 2;
          final minTileX = (centerTileX - numTilesX / 2).floor();
          final maxTileX = (centerTileX + numTilesX / 2).ceil();
          final minTileY = (centerTileY - numTilesY / 2).floor();
          final maxTileY = (centerTileY + numTilesY / 2).ceil();
          final maxTilesAtZoom = 1 << _zoom;

          final originLat = widget.originLat ?? widget.workerLat;
          final originLng = widget.originLng ?? widget.workerLng;
          final originPt = _latLngToPixel(originLat, originLng, width, height);
          final customerPt = _latLngToPixel(widget.customerLat, widget.customerLng, width, height);
          final activeGeoRoute = widget.routePoints ?? _fetchedRoutePts;

          final tileWidgets = <Widget>[];
          for (int tx = minTileX; tx <= maxTileX; tx++) {
            for (int ty = minTileY; ty <= maxTileY; ty++) {
              if (ty < 0 || ty >= maxTilesAtZoom) continue;
              final wrappedX = (tx % maxTilesAtZoom + maxTilesAtZoom) % maxTilesAtZoom;
              final pixelX = (tx - centerTileX) * 256.0 + width / 2.0;
              final pixelY = (ty - centerTileY) * 256.0 + height / 2.0;
              tileWidgets.add(
                Positioned(
                  left: pixelX,
                  top: pixelY,
                  width: 256,
                  height: 256,
                  child: _buildMapTile(_zoom, wrappedX, ty),
                ),
              );
            }
          }

          return GestureDetector(
            onPanUpdate: (details) {
              final newTileX = centerTileX - details.delta.dx / 256.0;
              final newTileY = centerTileY - details.delta.dy / 256.0;
              setState(() {
                _userAdjustedViewport = true;
                _centerLat = MapProjection.tileYToLat(newTileY, _zoom).clamp(-85.0, 85.0);
                _centerLng = ((MapProjection.tileXToLng(newTileX, _zoom) + 180.0) % 360.0) - 180.0;
              });
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                ...tileWidgets,

                // Point-to-point route polyline & animated live worker pin
                AnimatedBuilder(
                  animation: Listenable.merge([_pulseController, _moveController]),
                  builder: (_, _) {
                    final animWorkerPt = _latLngToPixel(
                      _currentWorkerLat,
                      _currentWorkerLng,
                      width,
                      height,
                    );
                    final routeOffsets = activeGeoRoute == null
                        ? const <Offset>[]
                        : activeGeoRoute
                            .map((pt) => _latLngToPixel(pt.$1, pt.$2, width, height))
                            .toList(growable: false);

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _LiveCorridorPainter(
                                originPt: originPt,
                                workerPt: animWorkerPt,
                                customerPt: customerPt,
                                routeOffsets: routeOffsets,
                                status: widget.status,
                                pulseValue: _pulseController.value,
                              ),
                            ),
                          ),
                        ),

                        // Customer Home Pin (circle centered pixel-exact on customerPt)
                        Positioned(
                          left: customerPt.dx - 90,
                          top: customerPt.dy - 46,
                          width: 180,
                          height: 60,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: AppRadius.radiusSm,
                                  border: Border.all(color: AppColors.primary, width: 1),
                                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                                ),
                                child: Text(
                                  widget.customerLabel,
                                  style: AppTypography.labelSm.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 9,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5)],
                                ),
                                child: const Icon(Icons.home, color: Colors.white, size: 15),
                              ),
                            ],
                          ),
                        ),

                        // Moving Live Worker Rider Pin (circle centered pixel-exact on animWorkerPt)
                        Positioned(
                          left: animWorkerPt.dx - 90,
                          top: animWorkerPt.dy - 51,
                          width: 180,
                          height: 68,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: statusColor,
                                  borderRadius: AppRadius.radiusSm,
                                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.status == BookingStatus.onTheWay || widget.isLiveGps) ...[
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        widget.status == BookingStatus.onTheWay
                                            ? '${widget.workerName} • $etaMins min'
                                            : widget.workerName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: statusColor, width: 2.5),
                                  boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                                ),
                                child: Icon(
                                  widget.status == BookingStatus.onTheWay
                                      ? Icons.two_wheeler
                                      : (widget.status == BookingStatus.inProgress
                                          ? Icons.handyman
                                          : Icons.engineering),
                                  size: 18,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),

                // Top-left Live Status HUD pill
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: AppRadius.radiusFull,
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: widget.isLiveGps ? AppColors.forestGreen : statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.isLiveGps ? 'LIVE GPS • $statusPill' : statusPill,
                          style: AppTypography.labelSm.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom-right Zoom & Fit Route Controls
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _mapControlBtn(Icons.center_focus_strong, 'Fit Route', () {
                        setState(() {
                          _userAdjustedViewport = false;
                          _fitBounds();
                        });
                      }),
                      const SizedBox(width: 4),
                      _mapControlBtn(
                        Icons.add,
                        'Zoom In',
                        _zoom < 18
                            ? () => setState(() {
                                  _userAdjustedViewport = true;
                                  _zoom++;
                                })
                            : null,
                      ),
                      const SizedBox(width: 4),
                      _mapControlBtn(
                        Icons.remove,
                        'Zoom Out',
                        _zoom > 5
                            ? () => setState(() {
                                  _userAdjustedViewport = true;
                                  _zoom--;
                                })
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _mapControlBtn(IconData icon, String tooltip, VoidCallback? onTap) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 16, color: onTap != null ? AppColors.primary : Colors.grey),
          ),
        ),
      ),
    );
  }
}

/// Interactive multi-marker Fleet Map for Federation Admin & Super Admin.
/// Displays ALL workers' live positions and ALL active worker -> customer deliveries.
class LiveFleetMapWidget extends StatefulWidget {
  final List<FleetDeliveryMarker> deliveries;
  final List<FleetWorkerMarker> workers;
  final double height;
  final void Function(FleetDeliveryMarker delivery)? onDeliveryTap;

  const LiveFleetMapWidget({
    super.key,
    required this.deliveries,
    this.workers = const [],
    this.height = 280,
    this.onDeliveryTap,
  });

  @override
  State<LiveFleetMapWidget> createState() => _LiveFleetMapWidgetState();
}

class _LiveFleetMapWidgetState extends State<LiveFleetMapWidget> {
  late double _centerLat;
  late double _centerLng;
  int _zoom = 12;

  @override
  void initState() {
    super.initState();
    _fitAll();
  }

  @override
  void didUpdateWidget(covariant LiveFleetMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDeliveryIds = oldWidget.deliveries.map((d) => d.bookingId).join(',');
    final newDeliveryIds = widget.deliveries.map((d) => d.bookingId).join(',');
    final oldWorkerIds = oldWidget.workers.map((w) => w.workerId).join(',');
    final newWorkerIds = widget.workers.map((w) => w.workerId).join(',');
    if (oldDeliveryIds != newDeliveryIds || oldWorkerIds != newWorkerIds) {
      _fitAll();
    }
  }

  void _fitAll() {
    final lats = <double>[];
    final lngs = <double>[];
    for (final d in widget.deliveries) {
      lats..add(d.workerLat)..add(d.customerLat);
      lngs..add(d.workerLng)..add(d.customerLng);
    }
    for (final w in widget.workers) {
      lats.add(w.latitude);
      lngs.add(w.longitude);
    }
    if (lats.isEmpty) {
      _centerLat = 18.5204;
      _centerLng = 73.8567;
      _zoom = 12;
      return;
    }
    final minLat = lats.reduce(min);
    final maxLat = lats.reduce(max);
    final minLng = lngs.reduce(min);
    final maxLng = lngs.reduce(max);
    _centerLat = (minLat + maxLat) / 2.0;
    _centerLng = (minLng + maxLng) / 2.0;
    final span = max((maxLat - minLat).abs(), (maxLng - minLng).abs());
    if (span < 0.02) {
      _zoom = 14;
    } else if (span < 0.08) {
      _zoom = 12;
    } else if (span < 0.4) {
      _zoom = 10;
    } else {
      _zoom = 7;
    }
  }

  Offset _latLngToPixel(double lat, double lng, double width, double height) {
    final centerTileX = MapProjection.lngToTileX(_centerLng, _zoom);
    final centerTileY = MapProjection.latToTileY(_centerLat, _zoom);
    final ptTileX = MapProjection.lngToTileX(lng, _zoom);
    final ptTileY = MapProjection.latToTileY(lat, _zoom);
    return Offset(
      (ptTileX - centerTileX) * 256.0 + width / 2.0,
      (ptTileY - centerTileY) * 256.0 + height / 2.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFE2E8F0),
        borderRadius: AppRadius.radiusXl,
        border: Border.all(color: AppColors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final centerTileX = MapProjection.lngToTileX(_centerLng, _zoom);
          final centerTileY = MapProjection.latToTileY(_centerLat, _zoom);
          final numTilesX = (width / 256.0).ceil() + 2;
          final numTilesY = (height / 256.0).ceil() + 2;
          final minTileX = (centerTileX - numTilesX / 2).floor();
          final maxTileX = (centerTileX + numTilesX / 2).ceil();
          final minTileY = (centerTileY - numTilesY / 2).floor();
          final maxTileY = (centerTileY + numTilesY / 2).ceil();
          final maxTilesAtZoom = 1 << _zoom;

          final tileWidgets = <Widget>[];
          for (int tx = minTileX; tx <= maxTileX; tx++) {
            for (int ty = minTileY; ty <= maxTileY; ty++) {
              if (ty < 0 || ty >= maxTilesAtZoom) continue;
              final wrappedX = (tx % maxTilesAtZoom + maxTilesAtZoom) % maxTilesAtZoom;
              tileWidgets.add(
                Positioned(
                  left: (tx - centerTileX) * 256.0 + width / 2.0,
                  top: (ty - centerTileY) * 256.0 + height / 2.0,
                  width: 256,
                  height: 256,
                  child: _buildMapTile(_zoom, wrappedX, ty),
                ),
              );
            }
          }

          return GestureDetector(
            onPanUpdate: (details) {
              final newTileX = centerTileX - details.delta.dx / 256.0;
              final newTileY = centerTileY - details.delta.dy / 256.0;
              setState(() {
                _centerLat = MapProjection.tileYToLat(newTileY, _zoom).clamp(-85.0, 85.0);
                _centerLng = ((MapProjection.tileXToLng(newTileX, _zoom) + 180.0) % 360.0) - 180.0;
              });
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                ...tileWidgets,
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _FleetLinesPainter(
                        lines: widget.deliveries
                            .map((d) => (
                                  _latLngToPixel(d.workerLat, d.workerLng, width, height),
                                  _latLngToPixel(d.customerLat, d.customerLng, width, height),
                                  d.status,
                                ))
                            .toList(),
                      ),
                    ),
                  ),
                ),

                // Registered / active workers
                ...widget.workers.map((w) {
                  final pt = _latLngToPixel(w.latitude, w.longitude, width, height);
                  return Positioned(
                    left: pt.dx - 12,
                    top: pt.dy - 12,
                    child: Tooltip(
                      message: '${w.name} (${w.trade})',
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: w.isAvailable ? AppColors.forestGreen : AppColors.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
                        ),
                        child: const Icon(Icons.engineering, size: 12, color: Colors.white),
                      ),
                    ),
                  );
                }),

                // Active deliveries (Worker -> Customer pairs)
                ...widget.deliveries.expand((d) {
                  final wPt = _latLngToPixel(d.workerLat, d.workerLng, width, height);
                  final cPt = _latLngToPixel(d.customerLat, d.customerLng, width, height);
                  return [
                    Positioned(
                      left: cPt.dx - 11,
                      top: cPt.dy - 11,
                      child: GestureDetector(
                        onTap: () => widget.onDeliveryTap?.call(d),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: const Icon(Icons.home, size: 12, color: Colors.white),
                        ),
                      ),
                    ),
                    Positioned(
                      left: wPt.dx - 14,
                      top: wPt.dy - 14,
                      child: GestureDetector(
                        onTap: () => widget.onDeliveryTap?.call(d),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.terracottaSaffron,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                          ),
                          child: const Icon(Icons.two_wheeler, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ];
                }),

                // Top-left Legend Pill
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.95),
                      borderRadius: AppRadius.radiusFull,
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                    ),
                    child: Text(
                      '${widget.workers.length} Workers • ${widget.deliveries.length} Active Deliveries',
                      style: AppTypography.labelSm.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),

                // Controls
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _smallBtn(Icons.center_focus_strong, () => setState(_fitAll)),
                      const SizedBox(width: 4),
                      _smallBtn(Icons.add, _zoom < 18 ? () => setState(() => _zoom++) : null),
                      const SizedBox(width: 4),
                      _smallBtn(Icons.remove, _zoom > 4 ? () => setState(() => _zoom--) : null),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _smallBtn(IconData icon, VoidCallback? onTap) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 28,
          height: 28,
          child: Icon(icon, size: 15, color: onTap != null ? AppColors.primary : Colors.grey),
        ),
      ),
    );
  }
}

Widget _buildMapTile(int zoom, int x, int y) {
  final primaryUrl = AppConfig.cartoVoyagerTileUrl(zoom, x, y);
  final osmUrl = 'https://tile.openstreetmap.org/$zoom/$x/$y.png';
  return Image.network(
    primaryUrl,
    fit: BoxFit.cover,
    headers: kIsWeb ? const {} : const {'User-Agent': 'ShramSetu/1.0 (Civic Service Platform)'},
    errorBuilder: (_, _, _) => Image.network(
      osmUrl,
      fit: BoxFit.cover,
      headers: kIsWeb ? const {} : const {'User-Agent': 'ShramSetu/1.0 (Civic Service Platform)'},
      errorBuilder: (_, _, _) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          border: Border.all(color: Colors.black12, width: 0.5),
        ),
      ),
    ),
  );
}

class _LiveCorridorPainter extends CustomPainter {
  final Offset originPt;
  final Offset workerPt;
  final Offset customerPt;
  final List<Offset> routeOffsets;
  final BookingStatus status;
  final double pulseValue;

  _LiveCorridorPainter({
    required this.originPt,
    required this.workerPt,
    required this.customerPt,
    required this.routeOffsets,
    required this.status,
    required this.pulseValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Traveled trail & starting anchor (Origin -> Worker) when actively traveling or moved from accept point
    if ((originPt - workerPt).distance > 8) {
      canvas.drawCircle(
        originPt,
        6.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        originPt,
        4.2,
        Paint()..color = AppColors.forestGreen,
      );
      final trailPaint = Paint()
        ..color = AppColors.forestGreen.withValues(alpha: 0.78)
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(originPt, workerPt, trailPaint);
    }

    // 2. Active Point-to-Point Corridor Path (snaps exact Worker center -> street route -> exact Customer center)
    final remainingPath = ui.Path()..moveTo(workerPt.dx, workerPt.dy);
    if (routeOffsets.length >= 2) {
      for (final pt in routeOffsets.skip(1)) {
        remainingPath.lineTo(pt.dx, pt.dy);
      }
    }
    remainingPath.lineTo(customerPt.dx, customerPt.dy);

    final bgRoutePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.88)
      ..strokeWidth = 6.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(remainingPath, bgRoutePaint);

    final routeColor = status == BookingStatus.completed
        ? AppColors.forestGreen
        : AppColors.terracottaSaffron;
    final fgRoutePaint = Paint()
      ..color = routeColor
      ..strokeWidth = 3.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(remainingPath, fgRoutePaint);

    // 3. Moving directional traveler dot + Zepto-style radar pulse only while actively travelling (onTheWay)
    if (status == BookingStatus.onTheWay) {
      final metrics = remainingPath.computeMetrics().toList();
      if (metrics.isNotEmpty && metrics.first.length > 18) {
        final tangent = metrics.first.getTangentForOffset(metrics.first.length * pulseValue);
        if (tangent != null) {
          canvas.drawCircle(
            tangent.position,
            5.0,
            Paint()..color = Colors.white,
          );
          canvas.drawCircle(
            tangent.position,
            3.2,
            Paint()..color = routeColor,
          );
        }
      }

      final radius = 17.0 + (pulseValue * 22.0);
      final alpha = (1.0 - pulseValue).clamp(0.0, 1.0) * 0.42;
      final pulsePaint = Paint()
        ..color = AppColors.terracottaSaffron.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(workerPt, radius, pulsePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveCorridorPainter oldDelegate) =>
      oldDelegate.workerPt != workerPt ||
      oldDelegate.customerPt != customerPt ||
      oldDelegate.originPt != originPt ||
      oldDelegate.status != status ||
      oldDelegate.pulseValue != pulseValue ||
      oldDelegate.routeOffsets.length != routeOffsets.length;
}

class _FleetLinesPainter extends CustomPainter {
  final List<(Offset, Offset, BookingStatus)> lines;

  _FleetLinesPainter({required this.lines});

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in lines) {
      final paint = Paint()
        ..color = item.$3 == BookingStatus.completed
            ? AppColors.forestGreen.withValues(alpha: 0.65)
            : AppColors.terracottaSaffron.withValues(alpha: 0.85)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(item.$1, item.$2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FleetLinesPainter oldDelegate) => true;
}
