import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// "Coolant" — true black for OLED, one ice accent that means *cool*.
/// Readings shift to amber and red only as they near their limit, so the
/// accent quietly disappears exactly when something needs attention.
abstract final class Rig {
  static const void_ = Color(0xFF000000);
  static const plane = Color(0xFF0C0E11);
  static const line = Color(0xFF1B1F25);
  static const ink = Color(0xFFF1F3F5);
  static const mute = Color(0xFF858C96);
  static const faint = Color(0xFF454B54);
  static const accent = Color(0xFF8ED2FF);
  static const warm = Color(0xFFFFB547);
  static const hot = Color(0xFFFF5A4E);

  static const numerals = [FontFeature.tabularFigures()];

  /// Small quiet text: sentence case, no tracking.
  static TextStyle caption([Color color = mute, double size = 13]) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    height: 1.25,
    color: color,
  );

  static TextStyle figure(double size, {Color color = ink, FontWeight weight = FontWeight.w500}) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -size * (weight.value <= 300 ? 0.055 : 0.02),
    height: 1,
    color: color,
    fontFeatures: numerals,
  );

  /// Accent below the warning band, amber within 8 °C of the limit, red over it.
  static Color heat(double? value, double limit) {
    if (value == null) return faint;
    if (value >= limit) return hot;
    if (value >= limit - 8) return warm;
    return accent;
  }

  static ThemeData theme() {
    const scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: void_,
      secondary: accent,
      onSecondary: void_,
      surface: void_,
      onSurface: ink,
      surfaceContainerHighest: plane,
      outline: line,
      error: hot,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: void_,
      splashFactory: InkSparkle.splashFactory,
    );
    final radius = BorderRadius.circular(10);
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
      // No cross-fades: pages slide in opaque and cover what was there.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SlideTransitions(),
          TargetPlatform.windows: _SlideTransitions(),
        },
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: void_,
          disabledBackgroundColor: plane,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: const BorderSide(color: line, width: 1.2),
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        labelStyle: caption(),
        floatingLabelStyle: caption(accent),
        hintStyle: caption(faint, 15),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: const UnderlineInputBorder(borderSide: BorderSide(color: line)),
        enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: line, width: 1.2)),
        focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 1.6)),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: line,
        thumbColor: ink,
        overlayColor: Color(0x228ED2FF),
        trackHeight: 2,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 8, elevation: 0, pressedElevation: 0),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? void_ : mute,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : line,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent, linearTrackColor: line),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: plane,
        contentTextStyle: TextStyle(fontFamily: 'Inter', color: ink),
        behavior: SnackBarBehavior.floating,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: plane,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  static const overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: void_,
    systemNavigationBarIconBrightness: Brightness.light,
  );
}

class _SlideTransitions extends PageTransitionsBuilder {
  const _SlideTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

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
      position: Tween(begin: Offset.zero, end: const Offset(-0.2, 0)).animate(behind),
      child: SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(enter),
        child: DecoratedBox(
          // Opaque backing so nothing behind shows through mid-slide.
          decoration: const BoxDecoration(color: Rig.void_),
          child: child,
        ),
      ),
    );
  }
}
