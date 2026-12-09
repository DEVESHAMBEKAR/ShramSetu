import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

class AppAvatar extends StatelessWidget {
  final String imageUrl;
  final double radius;
  final String? placeholderName;
  final Color? borderColor;
  final bool showOnlineDot;

  const AppAvatar({
    super.key,
    required this.imageUrl,
    this.radius = 24.0,
    this.placeholderName,
    this.borderColor,
    this.showOnlineDot = false,
  });

  String _initial() {
    final trimmed = placeholderName?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed[0].toUpperCase() : 'S';
  }

  @override
  Widget build(BuildContext context) {
    final hasUrl = imageUrl.trim().isNotEmpty && imageUrl.startsWith('http');
    final avatar = Container(
      padding: borderColor != null ? const EdgeInsets.all(2) : EdgeInsets.zero,
      decoration: borderColor != null
          ? BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: borderColor!, width: 1.5),
            )
          : null,
      child: CircleAvatar(
        radius: radius,
        backgroundColor: AppColors.primaryContainer,
        backgroundImage: hasUrl ? NetworkImage(imageUrl) : null,
        onBackgroundImageError: hasUrl ? (_, _) {} : null,
        child: !hasUrl
            ? Text(
                _initial(),
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: (radius * 0.72).clamp(11.0, 24.0),
                ),
              )
            : null,
      ),
    );

    if (!showOnlineDot) return avatar;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: (radius * 0.48).clamp(9.0, 14.0),
            height: (radius * 0.48).clamp(9.0, 14.0),
            decoration: BoxDecoration(
              color: AppColors.forestGreenLight,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
