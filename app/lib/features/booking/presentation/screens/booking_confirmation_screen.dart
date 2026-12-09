import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/order_id_formatter.dart';
import '../../../../shared/widgets/shramsetu_brand_mark.dart';
import '../../data/models/booking_models.dart';
import '../../../customer/presentation/screens/customer_live_tracking_screen.dart';
import '../../../../core/localization/locale_controller.dart';

class BookingConfirmationScreen extends StatelessWidget {
  final String? bookingId;

  const BookingConfirmationScreen({super.key, this.bookingId});

  @override
  Widget build(BuildContext context) {
    final worker = bookingFlowState.selectedWorker;
    final workerName = worker?.name ?? 'Rahul Patil';
    final serviceName = bookingFlowState.selectedCategory?.name ?? 'Plumbing Service';
    final date = bookingFlowState.selectedDate ?? 'Today';
    final time = bookingFlowState.selectedTime ?? '10:00 AM';

    return Scaffold(
      backgroundColor: AppColors.primary,
      body: SafeArea(
        child: Column(
          children: [
            const TricolorStripe(height: 3.5),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.marginMobile),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: AppRadius.radiusLg,
                            border: Border.all(color: AppColors.outlineVariant),
                          ),
                          child: const ShramSetuBrandMark(
                            compact: true,
                            showText: true,
                            subtitle: 'National Digital Public Infrastructure • Verified',
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spacing2xl),
                        Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            color: AppColors.tertiaryFixed,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.22),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 42,
                            color: AppColors.onTertiaryFixedVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spacingLg),
                        Text(
                          'Booking Confirmed!',
                          textAlign: TextAlign.center,
                          style: AppTypography.displayLgMobile.copyWith(
                            color: AppColors.onPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spacingXs),
                        Text(
                          'Your payment is safely reserved in Sovereign Escrow.',
                          style: AppTypography.bodyMd.copyWith(color: AppColors.primaryFixedDim),
                          textAlign: TextAlign.center,
                        ),
                        if (bookingId != null && bookingId!.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.spacingSm),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: AppRadius.radiusFull,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                            ),
                            child: Text(
                              'Order ${OrderIdFormatter.display(bookingId)}',
                              style: AppTypography.labelMd.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.spacingXl),
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surfaceContainerLowest,
                            borderRadius: AppRadius.radiusXl,
                            border: Border.all(color: AppColors.surfaceContainerHigh),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.16),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              Container(height: 4, color: AppColors.secondary),
                              Padding(
                                padding: const EdgeInsets.all(AppSpacing.spacingMd),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 48,
                                          height: 48,
                                          decoration: const BoxDecoration(
                                            color: AppColors.primaryContainer,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.person, color: AppColors.primary),
                                        ),
                                        const SizedBox(width: AppSpacing.spacingSm),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                workerName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTypography.titleMd.copyWith(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              Text(
                                                serviceName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTypography.bodySm.copyWith(
                                                  color: AppColors.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Divider(height: 28),
                                    Wrap(
                                      spacing: 12,
                                      runSpacing: 8,
                                      alignment: WrapAlignment.spaceBetween,
                                      children: [
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Date & Time',
                                              style: AppTypography.labelSm.copyWith(
                                                color: AppColors.onSurfaceVariant,
                                              ),
                                            ),
                                            Text(
                                              '$date • $time',
                                              style: AppTypography.labelMd.copyWith(
                                                color: AppColors.onSurface,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              'Status',
                                              style: AppTypography.labelSm.copyWith(
                                                color: AppColors.onSurfaceVariant,
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: AppColors.tertiaryContainer,
                                                borderRadius: AppRadius.radiusSm,
                                              ),
                                              child: Text(
                                                'Escrow Locked',
                                                style: AppTypography.labelSm.copyWith(
                                                  color: AppColors.onTertiaryContainer,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 10,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.spacingXl),
                        if (bookingId != null && bookingId!.isNotEmpty) ...[
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.surfaceContainerLowest,
                                foregroundColor: AppColors.primary,
                                shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                                elevation: 2,
                              ),
                              onPressed: () {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute(
                                    builder: (_) => CustomerLiveTrackingScreen(bookingId: bookingId!),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.near_me, size: 20),
                              label: Text(
                                LocaleController.instance.isMarathi
                                    ? 'थेट कामाचा मागोवा घ्या'
                                    : (LocaleController.instance.isHindi
                                        ? 'लाइव कार्य ट्रैक करें'
                                        : 'Track Live Job'),
                                style: AppTypography.labelLg.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.spacingSm),
                        ],
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.08),
                              foregroundColor: Colors.white,
                              side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                              shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
                            ),
                            onPressed: () {
                              Navigator.of(context).pushNamedAndRemoveUntil('/customer/home', (route) => false);
                            },
                            child: Text(
                              'Return to Home',
                              style: AppTypography.labelLg.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
