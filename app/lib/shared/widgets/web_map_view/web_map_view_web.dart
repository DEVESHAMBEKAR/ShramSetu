// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import '../../../core/config/app_config.dart';
import 'web_map_platform.dart';

int _viewCounter = 0;
html.IFrameElement? _activeIframe;

Widget buildInteractiveWebMapView({
  required double initialLat,
  required double initialLng,
  required OnLocationSelectedCallback onLocationSelected,
  Key? key,
}) {
  return _WebMapWidget(
    key: key,
    initialLat: initialLat,
    initialLng: initialLng,
    onLocationSelected: onLocationSelected,
  );
}

void moveWebMapCamera(double lat, double lng, {int zoom = 16}) {
  try {
    final payload = jsonEncode({
      'source': 'SHRAMSETU_HOST',
      'action': 'set_location',
      'lat': lat,
      'lng': lng,
      'zoom': zoom,
    });
    _activeIframe?.contentWindow?.postMessage(payload, '*');
  } catch (e) {
    debugPrint('[WebMap] Error sending camera command: $e');
  }
}

class _WebMapWidget extends StatefulWidget {
  final double initialLat;
  final double initialLng;
  final OnLocationSelectedCallback onLocationSelected;

  const _WebMapWidget({
    super.key,
    required this.initialLat,
    required this.initialLng,
    required this.onLocationSelected,
  });

  @override
  State<_WebMapWidget> createState() => _WebMapWidgetState();
}

class _WebMapWidgetState extends State<_WebMapWidget> {
  late final String _viewType;
  html.IFrameElement? _iframe;
  StreamSubscription<html.MessageEvent>? _messageSubscription;
  double _lastLat = 0;
  double _lastLng = 0;

  @override
  void initState() {
    super.initState();
    _lastLat = widget.initialLat;
    _lastLng = widget.initialLng;
    _viewType = 'shramsetu-leaflet-map-view-${++_viewCounter}';

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) {
        final cartoKey = AppConfig.cartoApiKey;
        final keyParam = cartoKey.isNotEmpty
            ? '&cartoKey=${Uri.encodeQueryComponent(cartoKey)}'
            : '';
        final iframe = html.IFrameElement()
          ..id = 'shramsetu_map_iframe_$_viewCounter'
          ..src = 'leaflet_map_picker.html?lat=${widget.initialLat}&lng=${widget.initialLng}&zoom=15$keyParam'
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..setAttribute('allow', 'geolocation');

        _iframe = iframe;
        _activeIframe = iframe;
        return iframe;
      },
    );

    _messageSubscription = html.window.onMessage.listen((event) {
      try {
        final rawData = event.data;
        Map<String, dynamic>? data;

        if (rawData is String) {
          try {
            final decoded = jsonDecode(rawData);
            if (decoded is Map) {
              data = Map<String, dynamic>.from(decoded);
            }
          } catch (_) {}
        } else if (rawData is Map) {
          data = Map<String, dynamic>.from(rawData);
        }

        if (data != null && data['source'] == 'SHRAMSETU_MAP') {
          final eventName = data['event'] as String?;
          final lat = (data['lat'] as num?)?.toDouble();
          final lng = (data['lng'] as num?)?.toDouble();

          if (eventName == 'map_ready' && mounted) {
            _activeIframe = _iframe;
            moveWebMapCamera(widget.initialLat, widget.initialLng, zoom: 15);
          }

          if (lat != null && lng != null && mounted && eventName != 'map_ready') {
            if ((lat - _lastLat).abs() > 1e-6 || (lng - _lastLng).abs() > 1e-6) {
              _lastLat = lat;
              _lastLng = lng;
              widget.onLocationSelected(lat, lng);
            }
          }
        }
      } catch (e) {
        debugPrint('[WebMap] Message processing error: $e');
      }
    });
  }

  @override
  void dispose() {
    _messageSubscription?.cancel();
    if (_activeIframe == _iframe) {
      _activeIframe = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(
      viewType: _viewType,
    );
  }
}
