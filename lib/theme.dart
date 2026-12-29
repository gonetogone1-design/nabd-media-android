import 'dart:ui';
import 'package:material_ui/material_ui.dart';

/// Material Design 3 Dark Glassmorphic palette — calm glacial teal & slate.
abstract final class AppColors {
  static const bgBase = Color(0xFF090F13);
  static const bgTop = Color(0xFF0E1A22);
  static const glassFill = Color(0xA6141F27); // ~65% alpha
  static const glassFillElevated = Color(0xC21A2731);
  static const glassInput = Color(0x94080E12);
  static const glassBorder = Color(0x18FFFFFF);
  static const glassBorderStrong = Color(0x26FFFFFF);

  static const primary = Color(0xFF7CD6DC);
  static const onPrimary = Color(0xFF062B2F);
  static const primaryContainer = Color(0x297CD6DC);
  static const onPrimaryContainer = Color(0xFFCBF3F5);

  static const secondary = Color(0xFF9ECBB9);
  static const secondaryContainer = Color(0x269ECBB9);
  static const onSecondaryContainer = Color(0xFFD8F0E6);

  static const tertiary = Color(0xFFE6C58E);
  static const tertiaryContainer = Color(0x26E6C58E);
  static const onTertiaryContainer = Color(0xFFF7E6C9);

  static const error = Color(0xFFF18D87);
  static const errorContainer = Color(0x26F18D87);
  static const onErrorContainer = Color(0xFFFBD4D1);

  static const onSurface = Color(0xFFE8F0F3);
  static const onSurfaceVariant = Color(0xFF9BADB7);
  static const outline = Color(0xFF5D727E);
}

ThemeData buildAppTheme() {
  const colorScheme = ColorScheme.dark(
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primaryContainer,
    onPrimaryContainer: AppColors.onPrimaryContainer,
    secondary: AppColors.secondary,
    onSecondary: Color(0xFF0C2A20),
    secondaryContainer: AppColors.secondaryContainer,
    onSecondaryContainer: AppColors.onSecondaryContainer,
    tertiary: AppColors.tertiary,
    tertiaryContainer: AppColors.tertiaryContainer,
    onTertiaryContainer: AppColors.onTertiaryContainer,
    error: AppColors.error,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: AppColors.onErrorContainer,
    surface: AppColors.bgBase,
    onSurface: AppColors.onSurface,
    onSurfaceVariant: AppColors.onSurfaceVariant,
    outline: AppColors.outline,
    outlineVariant: AppColors.glassBorder,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.bgBase,
    splashFactory: InkRipple.splashFactory,
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: AppColors.onSurface,
        height: 1.3,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: AppColors.onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: AppColors.onSurface,
        height: 1.4,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        color: AppColors.onSurface,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        color: AppColors.onSurfaceVariant,
        height: 1.45,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xEA18252F),
      contentTextStyle: const TextStyle(color: AppColors.onSurface, fontSize: 13.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.glassBorderStrong),
      ),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xF0101A22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppColors.glassBorderStrong),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppColors.onPrimary;
        return AppColors.onSurfaceVariant;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppColors.primary;
        return const Color(0x16FFFFFF);
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return AppColors.primary;
        return AppColors.outline;
      }),
    ),
  );
}

/// Ambient deep teal & slate light pools sitting behind translucent glass cards.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppColors.bgTop, AppColors.bgBase],
            ),
          ),
          child: SizedBox.expand(),
        ),
        Positioned(
          top: -110,
          right: -90,
          child: _GlowOrb(
            size: 340,
            color: const Color(0xFF4FB6C0).withValues(alpha: 0.24),
          ),
        ),
        Positioned(
          bottom: -120,
          left: -100,
          child: _GlowOrb(
            size: 380,
            color: const Color(0xFF28697B).withValues(alpha: 0.28),
          ),
        ),
        Positioned(
          top: 290,
          left: -40,
          child: _GlowOrb(
            size: 250,
            color: const Color(0xFF83B9A6).withValues(alpha: 0.13),
          ),
        ),
        child,
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;
  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

/// Reusable frosted glass Material Design 3 card container.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 24,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final inner = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: color ?? AppColors.glassFill,
            borderRadius: borderRadius,
            border: Border.all(color: AppColors.glassBorder, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Color(0x45000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );

    if (onTap == null) return inner;
    return Material(
      color: Colors.transparent,
      borderRadius: borderRadius,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: onTap,
        child: inner,
      ),
    );
  }
}

/// Floating frosted-glass Material Design 3 Bottom Navigation Bar with active pill.
class GlassBottomNav extends StatelessWidget {
  final int currentIndex;
  final int activeDownloadsCount;
  final ValueChanged<int> onTap;

  const GlassBottomNav({
    super.key,
    required this.currentIndex,
    required this.activeDownloadsCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (label: 'الرئيسية', icon: Icons.home_rounded, activeIcon: Icons.home_rounded),
      (label: 'التنزيلات', icon: Icons.download_rounded, activeIcon: Icons.download_rounded),
      (label: 'المكتبة', icon: Icons.folder_outlined, activeIcon: Icons.folder_rounded),
      (label: 'الإعدادات', icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded),
    ];

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              height: 70,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xD00E161D),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: AppColors.glassBorderStrong, width: 1),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x70000000),
                    blurRadius: 32,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Row(
                children: List.generate(items.length, (idx) {
                  final item = items[idx];
                  final selected = idx == currentIndex;
                  return Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => onTap(idx),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                width: 56,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: selected
                                      ? AppColors.primaryContainer
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Icon(
                                  selected ? item.activeIcon : item.icon,
                                  size: 22,
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.onSurfaceVariant,
                                ),
                              ),
                              if (idx == 1 && activeDownloadsCount > 0)
                                Positioned(
                                  top: -3,
                                  left: 2,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '$activeDownloadsCount',
                                      style: const TextStyle(
                                        color: AppColors.onPrimary,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected
                                  ? AppColors.onSurface
                                  : AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const StatusBadge({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}
