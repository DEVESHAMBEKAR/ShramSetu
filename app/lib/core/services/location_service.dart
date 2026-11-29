import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
// geocoding has no web support — imported only on non-web platforms
import 'package:geocoding/geocoding.dart' if (dart.library.html) 'package:app/core/services/geocoding_web_stub.dart';

/// Status of location permission & hardware state.
enum LocationPermissionStatus {
  granted,
  denied,
  deniedForever,
  servicesDisabled,
  error,
}

/// Simple immutable coordinates model.
class LocationCoordinates {
  final double latitude;
  final double longitude;
  final double? accuracy;

  const LocationCoordinates({
    required this.latitude,
    required this.longitude,
    this.accuracy,
  });

  Map<String, dynamic> toMap() => {
    'latitude': latitude,
    'longitude': longitude,
    if (accuracy != null) 'accuracy': accuracy,
  };

  factory LocationCoordinates.fromMap(Map<String, dynamic> map) {
    return LocationCoordinates(
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
    );
  }

  @override
  String toString() => 'LocationCoordinates($latitude, $longitude)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocationCoordinates &&
          runtimeType == other.runtimeType &&
          latitude == other.latitude &&
          longitude == other.longitude;

  @override
  int get hashCode => latitude.hashCode ^ longitude.hashCode;
}

/// Structured reverse-geocoded address.
class GeoAddress {
  final String addressLine;
  final String area;
  final String city;
  final String district;
  final String state;
  final String postalCode;

  const GeoAddress({
    required this.addressLine,
    required this.area,
    required this.city,
    this.district = '',
    required this.state,
    required this.postalCode,
  });

  String get formattedAddress {
    final parts = [
      if (addressLine.isNotEmpty) addressLine,
      if (area.isNotEmpty) area,
      if (city.isNotEmpty) city,
      if (state.isNotEmpty) state,
      if (postalCode.isNotEmpty) postalCode,
    ];
    return parts.join(', ');
  }

  Map<String, dynamic> toMap() => {
    'address_line': addressLine,
    'area': area,
    'city': city,
    if (district.isNotEmpty) 'district': district,
    'state': state,
    'postal_code': postalCode,
  };

  factory GeoAddress.fromMap(Map<String, dynamic> map) {
    return GeoAddress(
      addressLine: map['address_line'] as String? ?? '',
      area: map['area'] as String? ?? '',
      city: map['city'] as String? ?? '',
      district: map['district'] as String? ?? '',
      state: map['state'] as String? ?? '',
      postalCode: map['postal_code'] as String? ?? '',
    );
  }
}

/// Result returned from LocationService.getCurrentPosition
class LocationResult {
  final LocationPermissionStatus status;
  final LocationCoordinates? coordinates;
  final String? errorMessage;

  const LocationResult({
    required this.status,
    this.coordinates,
    this.errorMessage,
  });

  bool get isSuccess => status == LocationPermissionStatus.granted && coordinates != null;
}

/// Abstract contract for device location services to enable unit testing and mocking.
abstract class ILocationService {
  Future<LocationPermissionStatus> checkAndRequestPermission();
  Future<LocationResult> getCurrentPosition({Duration timeout});
  Future<GeoAddress?> reverseGeocode(double latitude, double longitude);
  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
}

/// Production implementation of ILocationService using Geolocator and Geocoding.
class LocationService implements ILocationService {
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  @override
  Future<LocationPermissionStatus> checkAndRequestPermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return LocationPermissionStatus.servicesDisabled;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return LocationPermissionStatus.denied;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return LocationPermissionStatus.deniedForever;
      }

      if (permission == LocationPermission.whileInUse || permission == LocationPermission.always) {
        return LocationPermissionStatus.granted;
      }

      return LocationPermissionStatus.denied;
    } catch (e) {
      debugPrint('LocationService checkAndRequestPermission error: $e');
      return LocationPermissionStatus.error;
    }
  }

  @override
  Future<LocationResult> getCurrentPosition({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      final permStatus = await checkAndRequestPermission();
      if (permStatus != LocationPermissionStatus.granted) {
        return LocationResult(
          status: permStatus,
          errorMessage: _getPermissionErrorMessage(permStatus),
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: timeout,
        ),
      );

      return LocationResult(
        status: LocationPermissionStatus.granted,
        coordinates: LocationCoordinates(
          latitude: position.latitude,
          longitude: position.longitude,
          accuracy: position.accuracy,
        ),
      );
    } on TimeoutException {
      // Fallback: try last known position if timeout occurs
      try {
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null) {
          return LocationResult(
            status: LocationPermissionStatus.granted,
            coordinates: LocationCoordinates(
              latitude: lastKnown.latitude,
              longitude: lastKnown.longitude,
              accuracy: lastKnown.accuracy,
            ),
          );
        }
      } catch (_) {}

      return const LocationResult(
        status: LocationPermissionStatus.error,
        errorMessage: 'GPS request timed out. You can enter your address manually.',
      );
    } catch (e) {
      debugPrint('LocationService getCurrentPosition error: $e');
      return LocationResult(
        status: LocationPermissionStatus.error,
        errorMessage: 'Unable to retrieve current location: $e',
      );
    }
  }

  /// Continuous live GPS stream for point-to-point artisan tracking.
  Stream<LocationCoordinates> watchPositionStream({int distanceFilterMeters = 8}) async* {
    final permStatus = await checkAndRequestPermission();
    if (permStatus != LocationPermissionStatus.granted) return;

    final settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilterMeters,
    );
    yield* Geolocator.getPositionStream(locationSettings: settings).map(
      (position) => LocationCoordinates(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
      ),
    );
  }

  @override
  Future<GeoAddress?> reverseGeocode(double latitude, double longitude) async {
    try {
      final placemarks = await placemarkFromCoordinates(latitude, longitude);
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        
        // Compose clean addressLine from street, name, or subThoroughfare + thoroughfare
        final streetParts = [
          if (p.subThoroughfare != null && p.subThoroughfare!.isNotEmpty) p.subThoroughfare,
          if (p.thoroughfare != null && p.thoroughfare!.isNotEmpty) p.thoroughfare,
        ];
        final addressLine = streetParts.isNotEmpty
            ? streetParts.join(' ')
            : (p.street?.isNotEmpty == true ? p.street! : (p.name ?? ''));

        final area = p.subLocality?.isNotEmpty == true
            ? p.subLocality!
            : (p.subAdministrativeArea ?? '');

        final rawDistrict = p.subAdministrativeArea?.trim() ?? '';
        final city = p.locality?.isNotEmpty == true
            ? p.locality!
            : (rawDistrict.isNotEmpty ? rawDistrict : 'Pune');

        final state = p.administrativeArea?.isNotEmpty == true
            ? p.administrativeArea!
            : 'Maharashtra';

        final postalCode = p.postalCode?.isNotEmpty == true
            ? p.postalCode!
            : '';

        return GeoAddress(
          addressLine: addressLine,
          area: area,
          city: city,
          district: rawDistrict,
          state: state,
          postalCode: postalCode,
        );
      }

      // Web & fallback 1: Query OpenStreetMap Nominatim (free, zero API key)
      try {
        final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$latitude&lon=$longitude&zoom=18&addressdetails=1',
        );
        final response = await http.get(
          uri,
          headers: kIsWeb ? const {} : const {'User-Agent': 'ShramSetu-App/1.0'},
        ).timeout(const Duration(seconds: 4));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final addr = data['address'] as Map<String, dynamic>? ?? {};
          final road = (addr['road'] ?? addr['residential'] ?? '').toString().trim();
          final area = (addr['suburb'] ??
                  addr['neighbourhood'] ??
                  addr['village'] ??
                  addr['town'] ??
                  addr['residential'] ??
                  '')
              .toString()
              .trim();
          final rawDistrict = (addr['state_district'] ?? addr['city_district'] ?? addr['county'] ?? '')
              .toString()
              .replaceAll(RegExp(r'\s+(Sub-?district|District|Taluka|Tahsil)$', caseSensitive: false), '')
              .trim();
          final city = (addr['city'] ??
                  addr['town'] ??
                  (rawDistrict.isNotEmpty ? rawDistrict : null) ??
                  addr['village'] ??
                  'Pune')
              .toString()
              .trim();
          final state = (addr['state'] ?? 'Maharashtra').toString().trim();
          final rawPostcode = (addr['postcode'] as String?)?.replaceAll(RegExp(r'\D'), '') ?? '';
          final displayParts = (data['display_name'] as String? ?? '')
              .split(',')
              .map((s) => s.trim())
              .where((s) =>
                  s.isNotEmpty &&
                  !s.toLowerCase().contains('subdistrict') &&
                  !s.toLowerCase().contains('taluka') &&
                  s.toLowerCase() != 'india')
              .toList();

          return GeoAddress(
            addressLine: road.isNotEmpty
                ? road
                : (area.isNotEmpty ? area : displayParts.take(2).join(', ')),
            area: area.isNotEmpty ? area : city,
            city: city,
            district: rawDistrict,
            state: state,
            postalCode: rawPostcode.length >= 6 ? rawPostcode.substring(0, 6) : rawPostcode,
          );
        }
      } catch (netErr) {
        debugPrint('LocationService Nominatim reverseGeocode note: $netErr');
      }

      // Fallback 2: BigDataCloud client-side reverse geocode (100% free, zero API key, CORS-friendly)
      try {
        final bdcUri = Uri.parse(
          'https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$latitude&longitude=$longitude&localityLanguage=en',
        );
        final bdcResp = await http.get(bdcUri).timeout(const Duration(seconds: 4));
        if (bdcResp.statusCode == 200) {
          final data = jsonDecode(bdcResp.body) as Map<String, dynamic>;
          final locality = (data['locality'] ?? '').toString().trim();
          final city = (data['city'] ?? locality).toString().trim();
          final state = (data['principalSubdivision'] ?? 'Maharashtra').toString().trim();
          final postcode = (data['postcode'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
          String bdcDistrict = '';
          final adminList = (data['localityInfo'] is Map && data['localityInfo']['administrative'] is List)
              ? data['localityInfo']['administrative'] as List
              : const [];
          for (final item in adminList) {
            if (item is Map && (item['adminLevel'] == 5 || (item['description']?.toString().toLowerCase().contains('district') ?? false))) {
              bdcDistrict = (item['name'] ?? '')
                  .toString()
                  .replaceAll(RegExp(r'\s+District$', caseSensitive: false), '')
                  .trim();
              if (bdcDistrict.isNotEmpty) break;
            }
          }
          if (city.isNotEmpty || locality.isNotEmpty) {
            return GeoAddress(
              addressLine: locality.isNotEmpty ? locality : city,
              area: locality.isNotEmpty ? locality : city,
              city: city.isNotEmpty ? city : 'Pune',
              district: bdcDistrict.isNotEmpty ? bdcDistrict : city,
              state: state,
              postalCode: postcode.length >= 6 ? postcode.substring(0, 6) : postcode,
            );
          }
        }
      } catch (bdcErr) {
        debugPrint('LocationService BigDataCloud reverseGeocode note: $bdcErr');
      }

      // Fallback 3: Komoot Photon OSM reverse geocode (free, zero API key)
      try {
        final photonUri = Uri.parse(
          'https://photon.komoot.io/reverse?lat=$latitude&lon=$longitude',
        );
        final photonResp = await http.get(photonUri).timeout(const Duration(seconds: 4));
        if (photonResp.statusCode == 200) {
          final data = jsonDecode(photonResp.body) as Map<String, dynamic>;
          final features = data['features'] as List?;
          if (features != null && features.isNotEmpty && features.first is Map) {
            final props = (features.first as Map)['properties'] as Map<String, dynamic>? ?? {};
            final street = (props['street'] ?? props['name'] ?? '').toString().trim();
            final area = (props['district'] ?? props['locality'] ?? props['name'] ?? '').toString().trim();
            final city = (props['city'] ?? props['county'] ?? 'Pune').toString().trim();
            final state = (props['state'] ?? 'Maharashtra').toString().trim();
            final postcode = (props['postcode'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
            return GeoAddress(
              addressLine: street.isNotEmpty ? street : (area.isNotEmpty ? area : city),
              area: area.isNotEmpty ? area : city,
              city: city,
              district: (props['county'] ?? city).toString().replaceAll(RegExp(r'\s+District$', caseSensitive: false), '').trim(),
              state: state,
              postalCode: postcode.length >= 6 ? postcode.substring(0, 6) : postcode,
            );
          }
        }
      } catch (photonErr) {
        debugPrint('LocationService Photon reverseGeocode note: $photonErr');
      }

      return null;
    } catch (e) {
      debugPrint('LocationService reverseGeocode error: $e');
      // Graceful fallback — reverse geocoding failure must never crash the app
      return null;
    }
  }

  @override
  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }

  String _getPermissionErrorMessage(LocationPermissionStatus status) {
    switch (status) {
      case LocationPermissionStatus.servicesDisabled:
        return 'Location services are disabled on your device. Please enable GPS in your device settings or enter your address manually.';
      case LocationPermissionStatus.denied:
        return 'Location permission was denied. You can still enter your address manually.';
      case LocationPermissionStatus.deniedForever:
        return 'Location permission is permanently denied. You can enable it in Settings or enter your address manually.';
      case LocationPermissionStatus.error:
        return 'Failed to determine location. Please enter your address manually.';
      case LocationPermissionStatus.granted:
        return '';
    }
  }
}
