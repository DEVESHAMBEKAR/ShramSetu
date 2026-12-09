import '../../../worker/data/models/worker_models.dart';

class ServiceCategory {
  final String id;
  final String name;
  final String iconData; // Storing the material symbol name

  const ServiceCategory({
    required this.id,
    required this.name,
    required this.iconData,
  });

  String localizedName(bool isMarathi, bool isHindi) {
    if (!isMarathi && !isHindi) return name;
    final lower = name.toLowerCase();
    if (lower.contains('plumb')) return isMarathi ? 'प्लंबिंग' : 'प्लंबिंग';
    if (lower.contains('electr')) return isMarathi ? 'विद्युत' : 'इलेक्ट्रिकल';
    if (lower.contains('carpen')) return isMarathi ? 'सुतारकाम' : 'बढ़ईकाम';
    if (lower.contains('clean')) return isMarathi ? 'स्वच्छता' : 'सफाई';
    if (lower.contains('paint')) return isMarathi ? 'रंगकाम' : 'पेंटिंग';
    if (lower.contains('appliance')) return isMarathi ? 'घरगुती उपकरणे' : 'उपकरण';
    if (lower.contains('garden')) return isMarathi ? 'बागकाम' : 'बागवानी';
    if (lower.contains('mason')) return isMarathi ? 'गवंडीकाम' : 'राजमिस्त्री';
    return name;
  }
}

class Worker {
  final String id;
  final String name;
  final String categoryId;
  final int rate;
  final double rating;
  final int reviewCount;
  final int jobsCompleted;
  final double distanceKm;
  final String experience;
  final String availability;
  final List<String> specializations;
  final String locationTag;
  final String imageUrl;
  final bool isUnionGold;
  final bool isCoopMaster;
  final String? customTag;
  
  // Profile specific fields
  final String? bio;
  final String? federationId;
  final String? insuranceAmount;
  final List<String> languages;
  final List<String> serviceAreas;

  // Canonical DB-generated Worker ID fields (never raw UUID / random hash)
  final String? workerCode;
  final int? workerSerial;
  final String countryCode;
  final String? guildId;
  final String? federationRefId;
  final String? federationName;
  final String? district;
  final String? city;

  const Worker({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.rate,
    required this.rating,
    required this.reviewCount,
    required this.jobsCompleted,
    required this.distanceKm,
    required this.experience,
    required this.availability,
    required this.specializations,
    required this.locationTag,
    required this.imageUrl,
    this.isUnionGold = false,
    this.isCoopMaster = false,
    this.customTag,
    this.bio,
    this.federationId,
    this.insuranceAmount,
    this.languages = const [],
    this.serviceAreas = const [],
    this.workerCode,
    this.workerSerial,
    this.countryCode = 'IN',
    this.guildId,
    this.federationRefId,
    this.federationName,
    this.district,
    this.city,
  });

  /// Returns only the canonical generated Worker ID (e.g. `SS-IN-PUN-000002`),
  /// or `null` if not yet assigned — never falls back to raw UUID or random hash.
  String? get generatedWorkerId {
    final wc = workerCode?.trim();
    if (wc != null && wc.startsWith('SS-')) return wc;
    final gid = guildId?.trim();
    if (gid != null && gid.startsWith('SS-')) return gid;
    if (workerSerial != null && workerSerial! > 0) {
      return WorkerProfile.formatStructuredWorkerCode(
        countryCode: countryCode,
        federationRefId: federationRefId ?? federationId,
        guildName: federationName,
        district: district,
        city: city,
        serial: workerSerial!,
      );
    }
    return null;
  }

  String get formattedWorkerId => generatedWorkerId ?? '';

  /// Compatibility getter for screens expecting worker.area (maps to locationTag)
  String? get area => locationTag.isNotEmpty ? locationTag : null;

  /// Compatibility getter for screens expecting worker.profilePhotoUrl (maps to imageUrl)
  String? get profilePhotoUrl => imageUrl.isNotEmpty ? imageUrl : null;
}
