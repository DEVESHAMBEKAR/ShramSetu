import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_typography.dart';

class AppButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool isPrimary;
  final bool isLoading;
  final IconData? icon;
  final bool isFullWidth;

  const AppButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.isPrimary = true,
    this.isLoading = false,
    this.icon,
    this.isFullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final childContent = AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      child: isLoading
          ? SizedBox(
              key: const ValueKey('loading'),
              height: 18,
              width: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: isPrimary ? AppColors.onPrimary : AppColors.primary,
              ),
            )
          : Row(
              key: const ValueKey('label'),
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.labelLg,
                  ),
                ),
              ],
            ),
    );

    final effectiveOnPressed = isLoading ? null : onPressed;

    final button = isPrimary
        ? ElevatedButton(
            onPressed: effectiveOnPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
              minimumSize: const Size(64, 46),
              elevation: 0,
            ),
            child: childContent,
          )
        : OutlinedButton(
            onPressed: effectiveOnPressed,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.outlineVariant, width: 1.0),
              shape: const RoundedRectangleBorder(borderRadius: AppRadius.radiusLg),
              minimumSize: const Size(64, 46),
            ),
            child: childContent,
          );

    return Semantics(
      button: true,
      enabled: effectiveOnPressed != null,
      label: text,
      child: isFullWidth ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}
