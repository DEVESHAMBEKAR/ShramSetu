import 'dart:math' as math;
import '../../features/customer/data/models/customer_models.dart';

class _CategoryTariffBand {
  final String normalizedId;
  final String label;
  final int minRate;
  final int benchmarkRate;
  final int maxCap;

  const _CategoryTariffBand({
    required this.normalizedId,
    required this.label,
    required this.minRate,
    required this.benchmarkRate,
    required this.maxCap,
  });
}

/// Result of explainable AI Skill + FairMatch pricing analysis for a service
/// and artisan. Guaranteed all-inclusive with zero hidden extras.
class AiPriceRecommendation {
  final int bestPrice;
  final int serviceBenchmarkPrice;
  final int coOpCeilingPrice;
  final int baseVisitComponent;
  final int skillLaborComponent;
  final int proximitySavings;
  final double aiSkillIndex;
  final String tierLabel;
  final String explanation;

  const AiPriceRecommendation({
    required this.bestPrice,
    required this.serviceBenchmarkPrice,
    required this.coOpCeilingPrice,
    required this.baseVisitComponent,
    required this.skillLaborComponent,
    required this.proximitySavings,
    required this.aiSkillIndex,
    required this.tierLabel,
    required this.explanation,
  });

  /// Strictly zero extra hidden charges on top of [bestPrice].
  int get extraCharges => 0;

  int get savingsVsCeiling => math.max(0, coOpCeilingPrice - bestPrice);
}

/// Dedicated AI Skill & FairMatch best-price advisor service.
///
/// Calculates explainable, all-inclusive service pricing from:
/// 1) Official service/sub-service Co-op tariff bands (never static flat ₹349)
/// 2) Artisan AI skill profile (verified trade experience, specialization depth,
///    audited job count, and real rating)
/// 3) FairMatch operational proximity & cooperative fairness balance
///
/// Total Payable == [AiPriceRecommendation.bestPrice]. Zero extra cess or
/// hidden labor allowance is added on top.
class AiSkillPricingService {
  const AiSkillPricingService._();
  static const AiSkillPricingService instance = AiSkillPricingService._();

  static const Map<String, _CategoryTariffBand> _bands = {
    'c1': _CategoryTariffBand(
      normalizedId: 'c1',
      label: 'Electrical & Wiring',
      minRate: 149,
      benchmarkRate: 199,
      maxCap: 299,
    ),
    'c2': _CategoryTariffBand(
      normalizedId: 'c2',
      label: 'Plumbing & Sanitary',
      minRate: 149,
      benchmarkRate: 249,
      maxCap: 349,
    ),
    'c3': _CategoryTariffBand(
      normalizedId: 'c3',
      label: 'Carpentry & Woodwork',
      minRate: 199,
      benchmarkRate: 299,
      maxCap: 399,
    ),
    'c4': _CategoryTariffBand(
      normalizedId: 'c4',
      label: 'Deep Cleaning & Hygiene',
      minRate: 249,
      benchmarkRate: 349,
      maxCap: 499,
    ),
    'c5': _CategoryTariffBand(
      normalizedId: 'c5',
      label: 'Wall & Interior Painting',
      minRate: 299,
      benchmarkRate: 449,
      maxCap: 599,
    ),
    'c6': _CategoryTariffBand(
      normalizedId: 'c6',
      label: 'Appliance Repair',
      minRate: 249,
      benchmarkRate: 299,
      maxCap: 449,
    ),
    'c7': _CategoryTariffBand(
      normalizedId: 'c7',
      label: 'Gardening & Landscaping',
      minRate: 199,
      benchmarkRate: 249,
      maxCap: 349,
    ),
    'c8': _CategoryTariffBand(
      normalizedId: 'c8',
      label: 'Driver & Moving Assistance',
      minRate: 249,
      benchmarkRate: 299,
      maxCap: 449,
    ),
  };

  static _CategoryTariffBand _resolveBand({
    String? categoryId,
    String? serviceName,
    List<String> specializations = const [],
  }) {
    final c = (categoryId ?? '').toLowerCase().trim();
    if (_bands.containsKey(c)) return _bands[c]!;
    if (c.contains('1111')) return _bands['c1']!;
    if (c.contains('2222')) return _bands['c2']!;
    if (c.contains('3333')) return _bands['c3']!;
    if (c.contains('5555')) return _bands['c4']!;
    if (c.contains('4444')) return _bands['c5']!;
    if (c.contains('9999')) return _bands['c6']!;
    if (c.contains('8888')) return _bands['c7']!;
    if (c.contains('7777')) return _bands['c8']!;

    final text = '${serviceName ?? ''} ${specializations.join(' ')}'.toLowerCase();
    if (text.contains('elect') || text.contains('wir') || text.contains('fan') || text.contains('mcb')) {
      return _bands['c1']!;
    }
    if (text.contains('plumb') || text.contains('pipe') || text.contains('tap') || text.contains('drain')) {
      return _bands['c2']!;
    }
    if (text.contains('carpent') || text.contains('wood') || text.contains('door')) {
      return _bands['c3']!;
    }
    if (text.contains('clean') || text.contains('sanit') || text.contains('bath')) {
      return _bands['c4']!;
    }
    if (text.contains('paint') || text.contains('polish')) {
      return _bands['c5']!;
    }
    if (text.contains('appliance') || text.contains('geyser') || text.contains('ac') || text.contains('fridge')) {
      return _bands['c6']!;
    }
    if (text.contains('garden') || text.contains('yard')) {
      return _bands['c7']!;
    }
    if (text.contains('driver') || text.contains('transport')) {
      return _bands['c8']!;
    }
    return _bands['c2']!;
  }

  /// Computes explainable AI Skill Index in [0.0, 1.0].
  double computeSkillIndex({
    String experience = '',
    List<String> specializations = const [],
    double rating = 0.0,
    int reviewCount = 0,
    int jobsCompleted = 0,
    bool isUnionGold = false,
    bool isCoopMaster = false,
  }) {
    final expMatch = RegExp(r'\d+').firstMatch(experience);
    final expYears = (int.tryParse(expMatch?.group(0) ?? '') ?? 2).clamp(0, 15);
    final expScore = (expYears / 10.0).clamp(0.0, 1.0);

    final specCount = specializations.where((s) => s.trim().isNotEmpty).length;
    final specScore = (specCount / 4.0).clamp(0.25, 1.0);

    final effectiveRating = (reviewCount > 0 && rating > 0) ? rating : (rating > 0 ? rating : 4.2);
    final ratingScore = ((effectiveRating - 2.5) / 2.5).clamp(0.2, 1.0);

    final jobScore = (jobsCompleted / 40.0).clamp(0.1, 1.0);
    final badgeBoost = (isCoopMaster ? 0.06 : 0.0) + (isUnionGold ? 0.04 : 0.0);

    final raw = (0.32 * expScore) +
        (0.24 * specScore) +
        (0.24 * ratingScore) +
        (0.20 * jobScore) +
        badgeBoost;
    return double.parse(raw.clamp(0.0, 1.0).toStringAsFixed(2));
  }

  /// Recommends the best all-inclusive price for a service + optional worker.
  AiPriceRecommendation recommend({
    String? categoryId,
    String? serviceName,
    double? explicitServiceRate,
    Worker? worker,
    double? fairMatchScore,
    int? fairMatchRank,
  }) {
    final band = _resolveBand(
      categoryId: categoryId ?? worker?.categoryId,
      serviceName: serviceName,
      specializations: worker?.specializations ?? const [],
    );

    final skillIndex = computeSkillIndex(
      experience: worker?.experience ?? '3 yrs exp',
      specializations: worker?.specializations ?? const [],
      rating: worker?.rating ?? 0.0,
      reviewCount: worker?.reviewCount ?? 0,
      jobsCompleted: worker?.jobsCompleted ?? 0,
      isUnionGold: worker?.isUnionGold ?? false,
      isCoopMaster: worker?.isCoopMaster ?? false,
    );

    final dist = worker?.distanceKm ?? 2.0;
    final int proximitySavings = dist <= 1.2
        ? 20
        : (dist <= 2.2 ? 12 : (dist <= 3.2 ? 5 : 0));

    // When the customer picked an explicit fixed service/sub-service rate
    // (e.g. ₹199 or ₹352), preserve it with ZERO hidden extra charges.
    if (explicitServiceRate != null && explicitServiceRate > 0) {
      final exact = explicitServiceRate.round();
      final baseComp = (exact * 0.65).round();
      final laborComp = exact - baseComp;
      return AiPriceRecommendation(
        bestPrice: exact,
        serviceBenchmarkPrice: exact,
        coOpCeilingPrice: math.max(exact, band.maxCap),
        baseVisitComponent: baseComp,
        skillLaborComponent: laborComp,
        proximitySavings: 0,
        aiSkillIndex: skillIndex,
        tierLabel: 'Fixed Service Price • ₹0 Extra',
        explanation:
            'Exact all-inclusive tariff for ${serviceName ?? band.label}. Diagnostic & skilled labor are included inside ₹$exact with zero extra surcharge.',
      );
    }

    // Service-level + AI skill + FairMatch balance within cooperative cap:
    final skillDelta = ((skillIndex - 0.50) * 50).round();
    final fairBonus = (fairMatchRank == 1 || (fairMatchScore != null && fairMatchScore >= 0.80))
        ? 8
        : 0;
    final rawBest = band.benchmarkRate + skillDelta - proximitySavings - fairBonus;
    final clampedBest = rawBest.clamp(band.minRate, band.maxCap);
    final baseComp = (clampedBest * 0.65).round();
    final laborComp = clampedBest - baseComp;

    final String tierLabel;
    if (clampedBest <= band.benchmarkRate) {
      tierLabel = proximitySavings >= 12
          ? 'FairMatch Best Price (Save ₹${band.maxCap - clampedBest})'
          : 'AI Skill Best Value';
    } else if (skillIndex >= 0.72) {
      tierLabel = 'Senior Skill Specialist (Capped)';
    } else {
      tierLabel = 'Standard Co-op Rate';
    }

    final distNote = proximitySavings > 0
        ? 'Nearby ${dist.toStringAsFixed(1)} km match trims ₹$proximitySavings dispatch travel cost.'
        : 'Within ${dist.toStringAsFixed(1)} km service ward.';
    final explanation =
        '${band.label} co-op band ₹${band.minRate}–₹${band.maxCap} • AI Skill ${(skillIndex * 100).round()}% • $distNote All-inclusive with ₹0 hidden charges.';

    return AiPriceRecommendation(
      bestPrice: clampedBest,
      serviceBenchmarkPrice: band.benchmarkRate,
      coOpCeilingPrice: band.maxCap,
      baseVisitComponent: baseComp,
      skillLaborComponent: laborComp,
      proximitySavings: proximitySavings,
      aiSkillIndex: skillIndex,
      tierLabel: tierLabel,
      explanation: explanation,
    );
  }
}
