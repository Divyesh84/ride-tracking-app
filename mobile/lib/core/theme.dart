import 'package:flutter/painting.dart';
import 'package:material_ui/material_ui.dart';

/// Every digit the same width, so ticking timers and distances don't shift sideways.
const List<FontFeature> kTabularFigures = [FontFeature.tabularFigures()];

/// Colours taken from the road, each one meaning a ride state: road-sign blue
/// while waiting, signal amber while a ride is being detected, go green while
/// riding and stop red to end it.
@immutable
class RideColors extends ThemeExtension<RideColors> {
  const RideColors({
    required this.waiting,
    required this.detecting,
    required this.riding,
    required this.stop,
    required this.onSignal,
    required this.track,
    required this.muted,
  });

  final Color waiting;
  final Color detecting;
  final Color riding;
  final Color stop;

  /// Text and icons on a filled signal colour.
  final Color onSignal;

  /// The unfilled gauge, borders and route backgrounds.
  final Color track;

  /// Secondary text.
  final Color muted;

  static const light = RideColors(
    waiting: Color(0xFF1D4E89),
    detecting: Color(0xFFC77D00),
    riding: Color(0xFF17804F),
    stop: Color(0xFFC33B2E),
    onSignal: Colors.white,
    track: Color(0xFFDCE2E0),
    muted: Color(0xFF59666B),
  );

  static const dark = RideColors(
    waiting: Color(0xFF7FB0EA),
    detecting: Color(0xFFF2B33D),
    riding: Color(0xFF47C48B),
    stop: Color(0xFFEF6E5E),
    onSignal: Color(0xFF0E1714),
    track: Color(0xFF2B3438),
    muted: Color(0xFF98A5AA),
  );

  @override
  RideColors copyWith({
    Color? waiting,
    Color? detecting,
    Color? riding,
    Color? stop,
    Color? onSignal,
    Color? track,
    Color? muted,
  }) {
    return RideColors(
      waiting: waiting ?? this.waiting,
      detecting: detecting ?? this.detecting,
      riding: riding ?? this.riding,
      stop: stop ?? this.stop,
      onSignal: onSignal ?? this.onSignal,
      track: track ?? this.track,
      muted: muted ?? this.muted,
    );
  }

  @override
  RideColors lerp(ThemeExtension<RideColors>? other, double t) {
    if (other is! RideColors) return this;
    return RideColors(
      waiting: Color.lerp(waiting, other.waiting, t)!,
      detecting: Color.lerp(detecting, other.detecting, t)!,
      riding: Color.lerp(riding, other.riding, t)!,
      stop: Color.lerp(stop, other.stop, t)!,
      onSignal: Color.lerp(onSignal, other.onSignal, t)!,
      track: Color.lerp(track, other.track, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

extension RideColorsOf on BuildContext {
  RideColors get rideColors => Theme.of(this).extension<RideColors>()!;
}

abstract final class AppTheme {
  /// Barlow is modelled on highway signs; the condensed cut sets numbers and titles.
  static const String sans = 'Barlow';
  static const String condensed = 'Barlow Condensed';

  /// Information-sign blue, the same in light and dark mode, like a real sign.
  static const Color signBlue = Color(0xFF1D4E89);

  static ThemeData light() => _build(
        brightness: Brightness.light,
        colors: RideColors.light,
        background: const Color(0xFFEEF1F0),
        ink: const Color(0xFF1C2427),
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        colors: RideColors.dark,
        background: const Color(0xFF12171A),
        ink: const Color(0xFFE4E9E8),
      );

  static ThemeData _build({
    required Brightness brightness,
    required RideColors colors,
    required Color background,
    required Color ink,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: signBlue,
      brightness: brightness,
      primary: colors.waiting,
      onPrimary: colors.onSignal,
      error: colors.stop,
      surface: background,
      onSurface: ink,
      onSurfaceVariant: colors.muted,
      outlineVariant: colors.track,
    );
    final base = ThemeData(
      colorScheme: scheme,
      fontFamily: sans,
      scaffoldBackgroundColor: background,
      extensions: <ThemeExtension<dynamic>>[colors],
    );
    final text = base.textTheme;
    return base.copyWith(
      textTheme: text.copyWith(
        displayMedium: text.displayMedium?.copyWith(
          fontFamily: condensed,
          fontWeight: FontWeight.w700,
          fontFeatures: kTabularFigures,
          height: 1,
          color: ink,
        ),
        headlineSmall: text.headlineSmall?.copyWith(fontFamily: condensed, fontWeight: FontWeight.w700),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, fontFeatures: kTabularFigures),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontFeatures: kTabularFigures),
        bodyMedium: text.bodyMedium?.copyWith(fontFeatures: kTabularFigures),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: condensed, fontSize: 26, fontWeight: FontWeight.w700, color: ink),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(60),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontFamily: sans, fontSize: 18, fontWeight: FontWeight.w600),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.muted.withValues(alpha: 0.5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.waiting, width: 2),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
