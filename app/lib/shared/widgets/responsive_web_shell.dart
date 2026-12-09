import 'package:flutter/material.dart';
import '../../core/localization/locale_controller.dart';
import '../../core/theme/app_colors.dart';

/// Crisp top portal strip rendered inside wide Web/Desktop Customer & Worker layouts.
class WebPortalTopBar extends StatelessWidget {
  final String portalLabel;
  final String statusText;
  final IconData statusIcon;
  final String userName;
  final VoidCallback? onProfileTap;

  const WebPortalTopBar({
    super.key,
    required this.portalLabel,
    required this.statusText,
    this.statusIcon = Icons.verified_user_outlined,
    required this.userName,
    this.onProfileTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeLang = LocaleController.instance.languageCode;
    return LayoutBuilder(
      builder: (context, constraints) {
        final showStatus = constraints.maxWidth >= 680;
        final isCompact = constraints.maxWidth < 560;
        return Container(
          height: 58,
          padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(color: AppColors.outlineVariant, width: 1),
            ),
          ),
          child: Row(
            children: [
              Flexible(
                fit: FlexFit.loose,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    portalLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
              if (showStatus) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    children: [
                      Icon(statusIcon, size: 15, color: AppColors.onTertiaryContainer),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          statusText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else
                const Spacer(),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.outlineVariant),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _LangPill(
                      label: 'EN',
                      selected: activeLang == 'en',
                      onTap: () => LocaleController.instance.setLanguage('en'),
                    ),
                    _LangPill(
                      label: 'हिं',
                      selected: activeLang == 'hi',
                      onTap: () => LocaleController.instance.setLanguage('hi'),
                    ),
                    _LangPill(
                      label: 'मर',
                      selected: activeLang == 'mr',
                      onTap: () => LocaleController.instance.setLanguage('mr'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onProfileTap,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          userName.trim().isNotEmpty ? userName.trim()[0].toUpperCase() : 'S',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (!isCompact) ...[
                        const SizedBox(width: 7),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(
                            userName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LangPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LangPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Switch language $label',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: selected ? AppColors.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 160),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.onSurfaceVariant,
              ),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps ultra-wide desktop browser views comfortably readable (`<= 1240px`)
/// while staying edge-to-edge on tablets and mobile phones.
class WebResponsiveContentFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const WebResponsiveContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 1240,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF3F6FA),
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Centers mobile Stitch layouts inside a clean tablet card frame (`600 <= width < 880`)
/// while remaining 100% edge-to-edge on phones (`< 600px`).
class ResponsiveTabletCardWrapper extends StatelessWidget {
  final Widget child;

  const ResponsiveTabletCardWrapper({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < 600) {
      return child;
    }
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFEAF1F8),
            Color(0xFFF6F9FC),
            Color(0xFFFDF8F2),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
