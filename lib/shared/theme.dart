import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// "Bench" — an instrument-panel look. Carbon black, hairline rules, one volt
/// accent for normal readings. Amber and red appear only when a reading is
/// actually running hot, so colour always means something.
abstract final class Rig {
  static const carbon = Color(0xFF0A0B0D);
  static const panel = Color(0xFF121418);
  static const raised = Color(0xFF181B20);
  static const rule = Color(0xFF24272E);
  static const track = Color(0xFF1D2026);
  static const ink = Color(0xFFECEEF1);
  static const dim = Color(0xFF8A9099);
  static const faint = Color(0xFF555B64);
  static const volt = Color(0xFFD4FF3A);
  static const warm = Color(0xFFFFB020);
  static const hot = Color(0xFFFF4D3D);

  static const numerals = [FontFeature.tabularFigures()];

  static TextStyle label([Color color = dim]) => TextStyle(
    fontFamily: 'Inter',
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.6,
    height: 1.2,
    color: color,
  );

  static TextStyle figure(double size, {Color color = ink, FontWeight weight = FontWeight.w800}) =>
      TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        fontWeight: weight,
        letterSpacing: -size * 0.045,
        height: 1,
        color: color,
        fontFeatures: numerals,
      );

  /// Volt below the warning band, amber within 8 °C of the limit, red over it.
  static Color heat(double? value, double limit) {
    if (value == null) return faint;
    if (value >= limit) return hot;
    if (value >= limit - 8) return warm;
    return volt;
  }

  static ThemeData theme() {
    const scheme = ColorScheme.dark(
      primary: volt,
      onPrimary: carbon,
      secondary: volt,
      onSecondary: carbon,
      surface: carbon,
      onSurface: ink,
      surfaceContainerHighest: raised,
      outline: rule,
      error: hot,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: carbon,
      splashFactory: InkSparkle.splashFactory,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      dividerTheme: const DividerThemeData(color: rule, thickness: 1, space: 1),
      // No cross-fades: pages slide in opaque and cover what was there.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SlideTransitions(),
          TargetPlatform.windows: _SlideTransitions(),
        },
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: volt,
          foregroundColor: carbon,
          disabledBackgroundColor: raised,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w800,
            fontSize: 15,
            letterSpacing: 0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: const BorderSide(color: rule, width: 1.5),
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: volt,
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panel,
        labelStyle: label(),
        floatingLabelStyle: label(volt),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: rule),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: rule, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: volt, width: 2),
        ),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: volt,
        inactiveTrackColor: track,
        thumbColor: volt,
        overlayColor: Color(0x22D4FF3A),
        trackHeight: 4,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? carbon : dim,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? volt : track,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: volt,
        linearTrackColor: track,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: raised,
        contentTextStyle: TextStyle(fontFamily: 'Inter', color: ink),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  static const overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: carbon,
    systemNavigationBarIconBrightness: Brightness.light,
  );
}

class _SlideTransitions extends PageTransitionsBuilder {
  const _SlideTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInCubic,
    );
    final behind = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutQuart);
    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-0.22, 0)).animate(behind),
      child: SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(enter),
        child: DecoratedBox(
          // Opaque backing so nothing behind shows through mid-slide.
          decoration: const BoxDecoration(color: Rig.carbon),
          child: child,
        ),
      ),
    );
  }
}
