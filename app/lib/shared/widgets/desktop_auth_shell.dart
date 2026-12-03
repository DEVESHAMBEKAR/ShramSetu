import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

class DesktopShowcaseFeature {
  final IconData icon;
  final String title;
  final String subtitle;

  const DesktopShowcaseFeature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
}

/// Shared desktop/computer split-panel portal container (`width >= 880`).
/// Mobile screens keep their Stitch-native single-column layout untouched.
class DesktopAuthPortalShell extends StatelessWidget {
  final Widget? topBar;
  final String portalTitle;
  final String badgeText;
  final String headline;
  final String subtitle;
  final List<DesktopShowcaseFeature> features;
  final List<Color> gradientColors;
  final Widget? showcaseFooter;
  final Widget formContent;

  const DesktopAuthPortalShell({
    super.key,
    this.topBar,
    required this.portalTitle,
    required this.badgeText,
    required this.headline,
    required this.subtitle,
    required this.features,
    required this.formContent,
    this.gradientColors = const [
      Color(0xFF0A2240),
      AppColors.primary,
      Color(0xFF153D6E),
    ],
    this.showcaseFooter,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    final isCompactHeight = media.height < 740;
    final outerHPad = media.width < 1024 ? 20.0 : 32.0;
    final outerVPad = isCompactHeight ? 14.0 : 24.0;
    final cardPad = isCompactHeight ? 24.0 : 32.0;
    final panelMinHeight = isCompactHeight ? 400.0 : 480.0;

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
      child: SafeArea(
        child: Column(
          children: [
            if (topBar != null)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: topBar!,
                ),
              ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: outerHPad, vertical: outerVPad),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 5,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: panelMinHeight),
                            child: Container(
                              padding: EdgeInsets.all(cardPad),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: gradientColors,
                                ),
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(alpha: 0.22),
                                    blurRadius: 28,
                                    offset: const Offset(0, 12),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              borderRadius: BorderRadius.circular(14),
                                            ),
                                            padding: const EdgeInsets.all(5),
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(9),
                                              child: Image.asset(
                                                'assets/images/logo.jpg',
                                                fit: BoxFit.contain,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  portalTitle,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.w900,
                                                    letterSpacing: -0.4,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white.withValues(alpha: 0.16),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    badgeText,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w800,
                                                      letterSpacing: 0.7,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 28),
                                      Text(
                                        headline,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 27,
                                          fontWeight: FontWeight.w900,
                                          height: 1.18,
                                          letterSpacing: -0.6,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        subtitle,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.84),
                                          fontSize: 14,
                                          height: 1.45,
                                        ),
                                      ),
                                      const SizedBox(height: 26),
                                      ...features.map(
                                        (f) => Padding(
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(
                                                color: Colors.white.withValues(alpha: 0.16),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.all(8),
                                                  decoration: BoxDecoration(
                                                    color: Colors.white.withValues(alpha: 0.16),
                                                    borderRadius: BorderRadius.circular(10),
                                                  ),
                                                  child: Icon(f.icon, size: 18, color: Colors.white),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        f.title,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 13,
                                                          fontWeight: FontWeight.w700,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        f.subtitle,
                                                        style: TextStyle(
                                                          color: Colors.white.withValues(alpha: 0.8),
                                                          fontSize: 12,
                                                          height: 1.3,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (showcaseFooter != null) ...[
                                    const SizedBox(height: 12),
                                    showcaseFooter!,
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 32),
                        Expanded(
                          flex: 6,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: panelMinHeight),
                            child: Container(
                              padding: EdgeInsets.all(cardPad),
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
                              child: formContent,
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
