import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Cool blue / white glassmorphism design tokens (light + dark).
class GlassPalette {
  const GlassPalette._(this.dark);

  final bool dark;

  static const GlassPalette lightMode = GlassPalette._(false);
  static const GlassPalette darkMode = GlassPalette._(true);

  static GlassPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkMode : lightMode;

  // ---- backdrop (aurora) ----
  Color get bgTop => dark ? const Color(0xFF07102A) : const Color(0xFFEAF3FF);
  Color get bgMid => dark ? const Color(0xFF0C1A3A) : const Color(0xFFDCE9FF);
  Color get bgBottom => dark ? const Color(0xFF091124) : const Color(0xFFF5F9FF);
  Color get blobA => dark ? const Color(0xFF2563EB) : const Color(0xFF7DB9FF);
  Color get blobB => dark ? const Color(0xFF0EA5E9) : const Color(0xFFA5B4FC);
  Color get blobC => dark ? const Color(0xFF4F46E5) : const Color(0xFFA5F3FC);
  Color get blobD => dark ? const Color(0xFF0891B2) : const Color(0xFFC7D2FE);
  double get blobOpacity => dark ? 0.36 : 0.55;
  double get streakOpacity => dark ? 0.05 : 0.22;

  // ---- frosted glass ----
  Color get glassTop => dark ? const Color(0x26FFFFFF) : const Color(0xE6FFFFFF);
  Color get glassBottom => dark ? const Color(0x0DFFFFFF) : const Color(0x99FFFFFF);
  Color get glassBorder => dark ? const Color(0x33FFFFFF) : const Color(0xD9FFFFFF);
  Color get field => dark ? const Color(0x14FFFFFF) : const Color(0x99FFFFFF);
  Color get sheetBarrier => dark ? const Color(0x99020A18) : const Color(0x5520386B);

  // ---- shadows ----
  Color get shadow => dark ? const Color(0x66000000) : const Color(0x2B2563EB);
  Color get shadowSoft => dark ? const Color(0x33000000) : const Color(0x140F172A);

  // ---- ink ----
  Color get text => dark ? const Color(0xFFEAF2FF) : const Color(0xFF0B1B3A);
  Color get muted => dark ? const Color(0xFF9DB1D4) : const Color(0xFF56688C);
  Color get accent => dark ? const Color(0xFF7CC4FF) : const Color(0xFF2563EB);
  Color get accent2 => dark ? const Color(0xFF38BDF8) : const Color(0xFF0EA5E9);
  Color get green => dark ? const Color(0xFF34D399) : const Color(0xFF059669);
  Color get amber => dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  Color get red => dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48);
  Color get blue => dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);

  // ---- glossy gradients ----
  List<Color> get primaryGradient =>
      const [Color(0xFF60A5FA), Color(0xFF3B82F6), Color(0xFF1D4ED8)];
  List<Color> get dangerGradient =>
      const [Color(0xFFFF8FA3), Color(0xFFE11D48), Color(0xFFBE123C)];
  List<Color> get successGradient =>
      const [Color(0xFF6EE7B7), Color(0xFF10B981), Color(0xFF047857)];
  List<Color> get violetGradient =>
      const [Color(0xFFA5B4FC), Color(0xFF6366F1), Color(0xFF4338CA)];
  List<Color> get cyanGradient =>
      const [Color(0xFF7DD3FC), Color(0xFF0EA5E9), Color(0xFF0369A1)];
}

/// App-wide light / dark theme tuned for the glass look.
ThemeData buildGlassTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? GlassPalette.darkMode : GlassPalette.lightMode;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF2563EB),
    brightness: brightness,
  ).copyWith(
    primary: p.accent,
    onPrimary: Colors.white,
    secondary: p.accent2,
    surface: p.dark ? const Color(0xFF0E1B38) : const Color(0xFFF7FAFF),
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    outline: p.muted,
    outlineVariant: p.glassBorder,
    error: p.red,
    surfaceContainerHighest: p.dark ? const Color(0xFF16264A) : const Color(0xFFE6EFFE),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: p.text,
      iconTheme: IconThemeData(color: p.text),
      titleTextStyle: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w800),
    ),
    dividerTheme: DividerThemeData(color: p.glassBorder, thickness: 1),
    popupMenuTheme: PopupMenuThemeData(
      color: p.dark ? const Color(0xFF13234A) : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      textStyle: TextStyle(color: p.text, fontSize: 13.5, fontWeight: FontWeight.w600),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.dark ? const Color(0xFF1A2B55) : const Color(0xFF0F1E3D),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      modalBackgroundColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accent,
      selectionColor: p.accent.withValues(alpha: 0.25),
      selectionHandleColor: p.accent,
    ),
  );
}

/// Soft aurora backdrop: cool gradient + blurred light blobs + gentle streaks.
class AuroraBackground extends StatelessWidget {
  final Widget child;

  const AuroraBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final w = size.width;
    final h = size.height;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [p.bgTop, p.bgMid, p.bgBottom],
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        ),
        _Blob(left: w * 0.40, top: -w * 0.42, size: w * 1.18, color: p.blobA, opacity: p.blobOpacity),
        _Blob(left: -w * 0.48, top: h * 0.10, size: w * 1.08, color: p.blobB, opacity: p.blobOpacity * 0.85),
        _Blob(left: w * 0.26, top: h * 0.50, size: w * 1.12, color: p.blobC, opacity: p.blobOpacity * 0.75),
        _Blob(left: -w * 0.38, top: h * 0.76, size: w * 1.02, color: p.blobD, opacity: p.blobOpacity * 0.8),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: p.streakOpacity),
                  Colors.white.withValues(alpha: 0.0),
                  Colors.white.withValues(alpha: p.streakOpacity * 0.5),
                ],
                stops: const [0.0, 0.42, 1.0],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  final double left;
  final double top;
  final double size;
  final Color color;
  final double opacity;

  const _Blob({
    required this.left,
    required this.top,
    required this.size,
    required this.color,
    required this.opacity,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      width: size,
      height: size,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                color.withValues(alpha: opacity),
                color.withValues(alpha: opacity * 0.45),
                color.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Frosted glass panel: backdrop blur + translucent gradient + light border + glossy sheen.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final Color? tint;
  final double tintStrength;
  final Gradient? gradient;
  final bool gloss;
  final bool shadow;
  final VoidCallback? onTap;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 26,
    this.blur = 18,
    this.tint,
    this.tintStrength = 0.16,
    this.gradient,
    this.gloss = true,
    this.shadow = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final r = BorderRadius.circular(radius);
    final top = tint == null
        ? p.glassTop
        : Color.alphaBlend(tint!.withValues(alpha: tintStrength), p.glassTop);
    final bottom = tint == null
        ? p.glassBottom
        : Color.alphaBlend(tint!.withValues(alpha: tintStrength * 0.55), p.glassBottom);
    final borderColor = tint == null
        ? p.glassBorder
        : Color.alphaBlend(tint!.withValues(alpha: 0.35), p.glassBorder);

    Widget content = Container(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [top, bottom],
            ),
        border: Border.all(color: borderColor, width: 1),
      ),
      foregroundDecoration: gloss
          ? BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: p.dark ? 0.10 : 0.30),
                  Colors.white.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.40],
              ),
            )
          : null,
      child: Padding(padding: padding, child: child),
    );

    if (onTap != null) {
      content = Stack(
        children: [
          content,
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(borderRadius: r, onTap: onTap),
            ),
          ),
        ],
      );
    }

    final clipped = ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: content,
      ),
    );

    if (!shadow) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [
          BoxShadow(color: p.shadow, blurRadius: 30, spreadRadius: -8, offset: const Offset(0, 14)),
          BoxShadow(color: p.shadowSoft, blurRadius: 8, offset: const Offset(0, 3)),
        ],
      ),
      child: clipped,
    );
  }
}

/// Glossy gradient icon tile (used for app badge, avatars, list leading icons).
class GlassIconBadge extends StatelessWidget {
  final IconData icon;
  final double size;
  final double radius;
  final List<Color>? gradient;
  final Color? iconColor;

  const GlassIconBadge({
    super.key,
    required this.icon,
    this.size = 46,
    this.radius = 15,
    this.gradient,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final colors = gradient ?? p.primaryGradient;
    final r = BorderRadius.circular(radius);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.35),
            blurRadius: 16,
            spreadRadius: -4,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.42), Colors.white.withValues(alpha: 0.0)],
          stops: const [0.0, 0.55],
        ),
      ),
      child: Icon(icon, color: iconColor ?? Colors.white, size: size * 0.5),
    );
  }
}

/// Circular glass / gradient icon button with ripple feedback.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final List<Color>? gradient;
  final double size;
  final String? tooltip;
  final Color? iconColor;

  const GlassIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.gradient,
    this.size = 42,
    this.tooltip,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final colors = gradient ?? [p.glassTop, p.glassBottom];
    final colored = gradient != null;
    Widget child = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        border: Border.all(
          color: colored ? Colors.white.withValues(alpha: 0.5) : p.glassBorder,
          width: 1,
        ),
        boxShadow: colored
            ? [
                BoxShadow(
                  color: colors.last.withValues(alpha: 0.4),
                  blurRadius: 14,
                  spreadRadius: -4,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: colored ? 0.34 : 0.26),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55],
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Icon(icon, size: size * 0.46, color: iconColor ?? (colored ? Colors.white : p.accent)),
        ),
      ),
    );
    if (tooltip != null) {
      child = Tooltip(message: tooltip!, child: child);
    }
    return child;
  }
}

/// Glossy pill button. Primary = blue gradient glass; secondary = frosted white glass.
class GlassButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final List<Color>? gradient;
  final double height;
  final double radius;
  final double fontSize;
  final bool expand;

  const GlassButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.primary = true,
    this.gradient,
    this.height = 52,
    this.radius = 18,
    this.fontSize = 14.5,
    this.expand = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = GlassPalette.of(context);
    final enabled = onPressed != null;
    final r = BorderRadius.circular(radius);
    final colors = gradient ?? (primary ? p.primaryGradient : [p.glassTop, p.glassBottom]);
    final fg = primary ? Colors.white : p.text;
    final borderColor = primary ? Colors.white.withValues(alpha: 0.5) : p.glassBorder;

    Widget btn = Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: primary && enabled
            ? [
                BoxShadow(
                  color: colors.last.withValues(alpha: 0.42),
                  blurRadius: 20,
                  spreadRadius: -6,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: primary ? 0.30 : 0.24),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.5],
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: r,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 19, color: fg),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    btn = Opacity(opacity: enabled ? 1.0 : 0.45, child: btn);
    if (expand) return SizedBox(width: double.infinity, child: btn);
    return btn;
  }
}

/// Translucent input decoration used by all text fields.
InputDecoration glassInput({
  required BuildContext context,
  String? hint,
  String? label,
  Widget? prefixIcon,
  Widget? suffixIcon,
  EdgeInsetsGeometry? contentPadding,
}) {
  final p = GlassPalette.of(context);
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    hintText: hint,
    labelText: label,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    isDense: true,
    filled: true,
    fillColor: p.field,
    hintStyle: TextStyle(color: p.muted, fontSize: 13.5),
    labelStyle: TextStyle(color: p.muted, fontSize: 13.5),
    floatingLabelStyle: TextStyle(color: p.accent, fontSize: 13),
    contentPadding: contentPadding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    enabledBorder: border(p.glassBorder),
    border: border(p.glassBorder),
    focusedBorder: border(p.accent.withValues(alpha: 0.85), 1.6),
  );
}
