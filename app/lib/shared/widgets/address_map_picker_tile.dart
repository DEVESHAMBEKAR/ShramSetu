import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/services/india_geography_service.dart';
import '../../core/services/location_service.dart';
import 'map_location_picker_screen.dart';

/// Compact, mobile-safe interactive card inside Add/Edit Address dialogs that
/// launches [MapLocationPickerScreen] and reports the pinned coordinates + GeoAddress.
class AddressMapPickerTile extends StatelessWidget {
  final double? latitude;
  final double? longitude;
  final ValueChanged<LocationPickerResult> onLocationPicked;

  const AddressMapPickerTile({
    super.key,
    this.latitude,
    this.longitude,
    required this.onLocationPicked,
  });

  bool get _hasPin => latitude != null && longitude != null;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: AppRadius.radiusMd,
      onTap: () async {
        final result = await Navigator.of(context).push<LocationPickerResult>(
          MaterialPageRoute(
            builder: (_) => MapLocationPickerScreen(
              initialLatitude: latitude,
              initialLongitude: longitude,
              title: 'Pin Address on Map',
            ),
          ),
        );
        if (result != null) {
          onLocationPicked(result);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _hasPin ? const Color(0xFFECFDF5) : const Color(0xFFF0F6FF),
          borderRadius: AppRadius.radiusMd,
          border: Border.all(
            color: _hasPin ? const Color(0xFF16A34A) : AppColors.primary.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: _hasPin ? const Color(0xFFDCFCE7) : AppColors.primary.withValues(alpha: 0.1),
                borderRadius: AppRadius.radiusSm,
              ),
              child: Icon(
                _hasPin ? Icons.where_to_vote : Icons.add_location_alt,
                size: 18,
                color: _hasPin ? const Color(0xFF15803D) : AppColors.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _hasPin ? 'Location Pinned on Map' : 'Pick Location on Map',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _hasPin ? const Color(0xFF166534) : AppColors.primary,
                    ),
                  ),
                  Text(
                    _hasPin
                        ? 'GPS ${latitude!.toStringAsFixed(4)}, ${longitude!.toStringAsFixed(4)}'
                        : 'Drop pin to set GPS & auto-fill address',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: _hasPin ? const Color(0xFF15803D) : AppColors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _hasPin ? Colors.white : AppColors.primary,
                borderRadius: AppRadius.radiusSm,
                border: _hasPin ? Border.all(color: const Color(0xFF16A34A)) : null,
              ),
              child: Text(
                _hasPin ? 'Change Pin' : 'Open Map',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: _hasPin ? const Color(0xFF15803D) : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Resolved Indian address dropdown values from a reverse-geocoded [GeoAddress].
class ResolvedGeoFormFields {
  final String state;
  final List<String> districts;
  final String district;
  final List<String> areas;
  final String area;
  final String? feedback;

  const ResolvedGeoFormFields({
    required this.state,
    required this.districts,
    required this.district,
    required this.areas,
    required this.area,
    this.feedback,
  });

  static ResolvedGeoFormFields resolve({
    required GeoAddress? geo,
    required String fallbackState,
    required String fallbackDistrict,
    required String fallbackArea,
    PincodeLookupResult? pinLookup,
  }) {
    final candidateState = (pinLookup != null && pinLookup.state.isNotEmpty)
        ? pinLookup.state
        : (geo != null && geo.state.isNotEmpty ? geo.state : fallbackState);
    final resolvedState = IndiaGeographyService.matchState(candidateState) ?? fallbackState;
    final districts = IndiaGeographyService.getDistricts(resolvedState);

    String pickValidDistrict() {
      if (pinLookup != null && pinLookup.district.isNotEmpty) {
        final matchedPin = IndiaGeographyService.matchDistrict(resolvedState, pinLookup.district);
        if (districts.contains(matchedPin)) return matchedPin;
      }
      if (geo != null && geo.district.isNotEmpty) {
        final matchedGeoDist = IndiaGeographyService.matchDistrict(resolvedState, geo.district);
        if (districts.contains(matchedGeoDist)) return matchedGeoDist;
      }
      if (geo != null && geo.city.isNotEmpty) {
        final matchedCity = IndiaGeographyService.matchDistrict(resolvedState, geo.city);
        if (districts.contains(matchedCity)) return matchedCity;
      }
      if (districts.contains(fallbackDistrict)) return fallbackDistrict;
      return districts.isNotEmpty ? districts.first : fallbackDistrict;
    }

    final resolvedDistrict = pickValidDistrict();
    final districtAreas = IndiaGeographyService.getAreasForDistrict(resolvedState, resolvedDistrict);
    final areaSet = <String>{
      if (geo != null && geo.area.trim().isNotEmpty) geo.area.trim(),
      if (pinLookup != null) ...pinLookup.areas.map((a) => a.trim()).where((a) => a.isNotEmpty),
      ...districtAreas,
    };
    final areas = areaSet.toList();
    final resolvedArea = (geo != null && geo.area.trim().isNotEmpty)
        ? geo.area.trim()
        : (areas.isNotEmpty ? areas.first : fallbackArea);

    return ResolvedGeoFormFields(
      state: resolvedState,
      districts: districts,
      district: resolvedDistrict,
      areas: areas,
      area: resolvedArea,
      feedback: 'Map pin: $resolvedArea, $resolvedDistrict ($resolvedState)',
    );
  }

  /// Resolves address dropdown fields while also looking up authoritative District &
  /// Locality options from the 6-digit PIN code (when returned by the map picker).
  static Future<ResolvedGeoFormFields> resolveWithPincode({
    required GeoAddress? geo,
    required String fallbackState,
    required String fallbackDistrict,
    required String fallbackArea,
  }) async {
    PincodeLookupResult? pinLookup;
    final cleanPin = geo?.postalCode.replaceAll(RegExp(r'\D'), '').trim() ?? '';
    if (cleanPin.length == 6) {
      try {
        pinLookup = await IndiaGeographyService.lookupPincode(cleanPin);
      } catch (_) {}
    }
    return resolve(
      geo: geo,
      fallbackState: fallbackState,
      fallbackDistrict: fallbackDistrict,
      fallbackArea: fallbackArea,
      pinLookup: pinLookup,
    );
  }
}
