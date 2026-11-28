import 'package:flutter/material.dart';
import '../models/booking_status.dart';

/// National Civic Infrastructure / Bharat DPI Sovereign Palette for ShramSetu.
/// 🎨 Color Palette & Brand Token Alignment:
/// - **Primary Civic Navy** (#0B2545): Top app bars, primary action triggers ("Book Now", "Accept", "Start Travel"), institutional headers.
/// - **Terracotta Saffron** (#E25822): High-priority alerts, countdown timers, EN_ROUTE & ACCEPTED lifecycle stages, Step 1 Start Job PIN highlight.
/// - **Forest Trust Green** (#10B981 / #059669): Aadhaar e-KYC verified badges, Duty Active beacons, Step 2 Completion & Escrow Release PIN, RBI-regulated Sovereign Escrow hold guarantees.
/// - **Civic Surface & Borders** (#F7F9FC & #FFFFFF, borders #E2E8F0 / #E5E7EB): Glare-free daylight canvas with subtle 1px borders.
class AppColors {
  AppColors._();

  // ──────────────── Brand Aligned Core Tokens ────────────────

  /// Primary Civic Navy (#0B2545)
  static const Color civicNavy = Color(0xFF0B2545);
  static const Color onCivicNavy = Color(0xFFFFFFFF);
  static const Color civicNavyContainer = Color(0xFFE8EEF5);
  static const Color onCivicNavyContainer = Color(0xFF0B2545);

  /// Terracotta Saffron (#E25822)
  static const Color terracottaSaffron = Color(0xFFE25822);
  static const Color onTerracottaSaffron = Color(0xFFFFFFFF);
  static const Color terracottaSaffronContainer = Color(0xFFFDE8E0);
  static const Color onTerracottaSaffronContainer = Color(0xFF7A2000);

  /// Forest Trust Green (#059669 / #10B981)
  static const Color forestGreen = Color(0xFF059669);
  static const Color forestGreenLight = Color(0xFF10B981);
  static const Color onForestGreen = Color(0xFFFFFFFF);
  static const Color forestGreenContainer = Color(0xFFD1FAE5);
  static const Color onForestGreenContainer = Color(0xFF065F46);

  // ──────────────── Semantic Standard Mappings ────────────────

  /// Deep Teal / Navy Aliases for backwards compatibility & consistency
  static const Color deepTeal = civicNavy;
  static const Color onDeepTeal = onCivicNavy;
  static const Color deepTealContainer = civicNavyContainer;
  static const Color onDeepTealContainer = onCivicNavyContainer;
  static const Color primaryAction = civicNavy;
  static const Color onPrimaryAction = onCivicNavy;
  static const Color primaryActionContainer = civicNavyContainer;
  static const Color onPrimaryActionContainer = onCivicNavyContainer;

  /// Soft white - Daylight canvas (#F7F9FC)
  static const Color softWhite = Color(0xFFF7F9FC);
  static const Color pageBackground = softWhite;

  /// Warm amber / Saffron highlights (#E25822)
  static const Color warmAmber = terracottaSaffron;
  static const Color onWarmAmber = onTerracottaSaffron;
  static const Color warmAmberContainer = terracottaSaffronContainer;
  static const Color onWarmAmberContainer = onTerracottaSaffronContainer;
  static const Color highlight = terracottaSaffron;
  static const Color highlightContainer = terracottaSaffronContainer;
  static const Color onHighlightContainer = onTerracottaSaffronContainer;

  /// Green - Trust & Success states (#059669 / #10B981)
  static const Color successGreen = forestGreen;
  static const Color onSuccessGreen = onForestGreen;
  static const Color successGreenContainer = forestGreenContainer;
  static const Color onSuccessGreenContainer = onForestGreenContainer;

  // Primary - Civic Navy (#0B2545)
  static const Color primary = civicNavy;
  static const Color onPrimary = onCivicNavy;
  static const Color primaryContainer = civicNavyContainer;
  static const Color onPrimaryContainer = onCivicNavyContainer;
  static const Color primaryFixed = Color(0xFFE8EEF5);
  static const Color primaryFixedDim = Color(0xFFC7D7E8);
  static const Color onPrimaryFixed = Color(0xFF0B2545);
  static const Color onPrimaryFixedVariant = Color(0xFF1E3A5F);

  // Secondary - Terracotta Saffron (#E25822)
  static const Color secondary = terracottaSaffron;
  static const Color onSecondary = onTerracottaSaffron;
  static const Color secondaryContainer = terracottaSaffronContainer;
  static const Color onSecondaryContainer = onTerracottaSaffronContainer;
  static const Color secondaryFixed = Color(0xFFFDE8E0);
  static const Color secondaryFixedDim = Color(0xFFF9C2B0);
  static const Color onSecondaryFixed = Color(0xFF7A2000);
  static const Color onSecondaryFixedVariant = Color(0xFFE25822);

  // Tertiary - Forest Trust Green (#059669 / #10B981)
  static const Color tertiary = forestGreen;
  static const Color onTertiary = onForestGreen;
  static const Color tertiaryContainer = forestGreenContainer;
  static const Color onTertiaryContainer = onForestGreenContainer;
  static const Color tertiaryFixed = Color(0xFFD1FAE5);
  static const Color tertiaryFixedDim = Color(0xFFA7F3D0);
  static const Color onTertiaryFixed = Color(0xFF065F46);
  static const Color onTertiaryFixedVariant = Color(0xFF059669);

  // Error - Clean Crimson (#DC2626)
  static const Color error = Color(0xFFDC2626);
  static const Color onError = Color(0xFFFFFFFF);
  static const Color errorContainer = Color(0xFFFEE2E2);
  static const Color onErrorContainer = Color(0xFF991B1B);

  // Surface & Background - Glare-free daylight canvas (#F7F9FC) & Pure White Cards (#FFFFFF)
  static const Color background = softWhite;
  static const Color onBackground = Color(0xFF0B2545);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF0B2545);
  static const Color surfaceVariant = Color(0xFFF1F5F9);
  static const Color onSurfaceVariant = Color(0xFF475569);

  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceContainerLow = Color(0xFFF7F9FC);
  static const Color surfaceContainer = Color(0xFFEFF3F8);
  static const Color surfaceContainerHigh = Color(0xFFE2E8F0);
  static const Color surfaceContainerHighest = Color(0xFFCBD5E1);

  static const Color surfaceBright = Color(0xFFFFFFFF);
  static const Color surfaceDim = Color(0xFFE2E8F0);
  static const Color surfaceTint = civicNavy;

  // Outline & Subtle Borders (#E2E8F0 & #E5E7EB)
  static const Color outline = Color(0xFF64748B);
  static const Color outlineVariant = Color(0xFFE2E8F0);
  static const Color subtleBorder = Color(0xFFE5E7EB);

  // Warning - Terracotta Saffron
  static const Color warning = terracottaSaffron;
  static const Color onWarning = onTerracottaSaffron;
  static const Color warningContainer = terracottaSaffronContainer;
  static const Color onWarningContainer = onTerracottaSaffronContainer;

  // Success - Forest Trust Green
  static const Color success = forestGreen;
  static const Color onSuccess = onForestGreen;
  static const Color successContainer = forestGreenContainer;
  static const Color onSuccessContainer = onForestGreenContainer;

  // Info - Deep Civic Blue / Sky (#0284C7)
  static const Color info = Color(0xFF0284C7);
  static const Color onInfo = Color(0xFFFFFFFF);
  static const Color infoContainer = Color(0xFFE0F2FE);
  static const Color onInfoContainer = Color(0xFF0369A1);

  // Semantic UI Aliases
  static const Color textPrimary = Color(0xFF0B2545);
  static const Color textSecondary = onSurfaceVariant;
  static const Color textTertiary = outline;
  static const Color border = outlineVariant;
  static const Color divider = outlineVariant;
  static const Color cardBackground = surfaceContainerLowest;
  static const Color starRating = Color(0xFFF59E0B);
  static const Color disabled = Color(0xFF94A3B8);
  static const Color disabledContainer = surfaceContainerLow;

  // National Identity & Civic Indicators
  static const Color flagSaffron = terracottaSaffron;
  static const Color flagNavy = civicNavy;
  static const Color flagGreen = forestGreenLight;
  static const Color civicVerifiedGreen = forestGreenLight;
  static const Color tertiaryFixedVariant = onTertiaryFixedVariant;

  // ──────────────── Status Visual Helpers ────────────────

  static Color bookingStatusColor(BookingStatus status) {
    switch (status) {
      case BookingStatus.pending:
        return terracottaSaffron;
      case BookingStatus.accepted:
      case BookingStatus.onTheWay:
        return terracottaSaffron;
      case BookingStatus.arrived:
      case BookingStatus.inProgress:
        return civicNavy;
      case BookingStatus.completed:
        return forestGreen;
      case BookingStatus.rejected:
      case BookingStatus.cancelled:
        return error;
    }
  }

  static Color bookingStatusContainer(BookingStatus status) {
    switch (status) {
      case BookingStatus.pending:
      case BookingStatus.accepted:
      case BookingStatus.onTheWay:
        return terracottaSaffronContainer;
      case BookingStatus.arrived:
      case BookingStatus.inProgress:
        return primaryContainer;
      case BookingStatus.completed:
        return successContainer;
      case BookingStatus.rejected:
      case BookingStatus.cancelled:
        return errorContainer;
    }
  }

  static Color bookingStatusTextColor(BookingStatus status) {
    switch (status) {
      case BookingStatus.pending:
      case BookingStatus.accepted:
      case BookingStatus.onTheWay:
        return onTerracottaSaffronContainer;
      case BookingStatus.arrived:
      case BookingStatus.inProgress:
        return onPrimaryContainer;
      case BookingStatus.completed:
        return onSuccessContainer;
      case BookingStatus.rejected:
      case BookingStatus.cancelled:
        return onErrorContainer;
    }
  }

  static Color statusColorFromString(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
      case 'open':
      case 'in_review':
      case 'inreview':
      case 'accepted':
      case 'ontheway':
      case 'on_the_way':
        return terracottaSaffron;
      case 'arrived':
      case 'inprogress':
      case 'in_progress':
        return civicNavy;
      case 'completed':
      case 'paid':
      case 'resolved':
      case 'active':
      case 'approved':
      case 'verified':
        return forestGreen;
      case 'rejected':
      case 'cancelled':
      case 'canceled':
      case 'failed':
      case 'inactive':
      case 'closed':
        return error;
      default:
        return civicNavy;
    }
  }

  static Color statusContainerFromString(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
      case 'open':
      case 'in_review':
      case 'inreview':
      case 'accepted':
      case 'ontheway':
      case 'on_the_way':
        return terracottaSaffronContainer;
      case 'arrived':
      case 'inprogress':
      case 'in_progress':
        return primaryContainer;
      case 'completed':
      case 'paid':
      case 'resolved':
      case 'active':
      case 'approved':
      case 'verified':
        return successContainer;
      case 'rejected':
      case 'cancelled':
      case 'canceled':
      case 'failed':
      case 'inactive':
      case 'closed':
        return errorContainer;
      default:
        return surfaceContainerLow;
    }
  }

  static Color statusTextColorFromString(String? status) {
    switch (status?.toLowerCase()) {
      case 'pending':
      case 'open':
      case 'in_review':
      case 'inreview':
      case 'accepted':
      case 'ontheway':
      case 'on_the_way':
        return onTerracottaSaffronContainer;
      case 'arrived':
      case 'inprogress':
      case 'in_progress':
        return onPrimaryContainer;
      case 'completed':
      case 'paid':
      case 'resolved':
      case 'active':
      case 'approved':
      case 'verified':
        return onSuccessContainer;
      case 'rejected':
      case 'cancelled':
      case 'canceled':
      case 'failed':
      case 'inactive':
      case 'closed':
        return onErrorContainer;
      default:
        return onSurface;
    }
  }
}
