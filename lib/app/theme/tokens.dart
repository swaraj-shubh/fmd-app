import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// The website's ease for things that rise or slide (cubic-bezier .22,1,.36,1).
const fmdEase = Cubic(0.22, 1, 0.36, 1);

/// "Obsidian Royal", with the values of the website's phone view (fmd-website/web/src/app/globals.css). Dark only in v1 (owner decision, 29 Nov 2026).
abstract final class T {
  static const bg = Color(0xFF04050A);
  static const surface = Color(0xFF0B0E18);
  static const surface2 = Color(0xFF10141F);
  static const fg = Color(0xFFF3F5FA);
  static const muted = Color(0xFF9EA7B9);
  static const border = Color(0x16C8D7FF); // rgba(200,215,255,.085)
  static const accent = Color(0xFF5B8CFF);

  /// The website's primary button: near-white with dark text.
  static const primary = Color(0xFFF3F5FA);
  static const onPrimary = Color(0xFF070912);
  static const onAccent = Color(0xFFFFFFFF);
  static const soft = Color(0x1A5B8CFF); // rgba(61,123,255,.16)

  static const ok = Color(0xFF2FBF71);
  static const error = Color(0xFFF0616D);
  static const warning = Color(0xFFF5B14A);
  static const info = Color(0xFF59A8FF);

  /// Status colours are used as text on a ~15% tint of themselves.
  static Color tint(Color c) => c.withValues(alpha: .15);

  /// The dock keeps the draft's own blue (phone_prototype/themes.js, draft 1).
  static const dockAccent = Color(0xFF3D7BFF);
  static const dockSoft = Color(0x293D7BFF);

  static const radius = 22.0;
  static const radiusSm = 12.0;
  static const radiusInput = 14.0;
  static const pad = 18.0;

  static const font = 'PlusJakartaSans';

  static TextStyle title = const TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: fg,
    height: 1.2,
  );
  static TextStyle cardTitle = const TextStyle(
    fontSize: 19,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: fg,
    height: 1.25,
  );
  static TextStyle h3 = const TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.15,
    color: fg,
    height: 1.3,
  );
  static TextStyle body = const TextStyle(fontSize: 14, color: fg, height: 1.45);
  static TextStyle bodyMuted = const TextStyle(fontSize: 13.5, color: muted, height: 1.45);
  static TextStyle small = const TextStyle(fontSize: 12, color: muted, height: 1.4);
  static TextStyle label = const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg, height: 1.3);
  static TextStyle eyebrow = const TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
    color: muted,
    height: 1.3,
  );
}

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    splashFactory: NoSplash.splashFactory, // iPhone: no ripple; cards and buttons shrink when pressed instead
    fontFamily: T.font,
    scaffoldBackgroundColor: T.bg,
    colorScheme: const ColorScheme.dark(
      primary: T.accent,
      onPrimary: T.onAccent,
      surface: T.surface,
      onSurface: T.fg,
      error: T.error,
      secondary: T.accent,
    ),
  );
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(T.radiusInput),
    borderSide: BorderSide(color: c, width: w),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: T.fg, displayColor: T.fg, fontFamily: T.font),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: T.surface,
      hintStyle: const TextStyle(color: Color(0xFF6E7890), fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: border(T.border),
      enabledBorder: border(T.border),
      focusedBorder: border(T.accent, 1.5),
      errorBorder: border(T.error),
      focusedErrorBorder: border(T.error, 1.5),
      errorStyle: const TextStyle(color: T.error, fontSize: 12),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: T.accent,
      selectionColor: T.soft,
      selectionHandleColor: T.accent,
    ),
    dividerTheme: const DividerThemeData(color: T.border, thickness: 1, space: 1),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: T.surface2,
      contentTextStyle: TextStyle(color: T.fg, fontFamily: T.font, fontSize: 13.5),
      behavior: SnackBarBehavior.floating,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: T.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: T.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.radius)),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? T.accent : Colors.transparent,
      ),
      side: const BorderSide(color: T.muted, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(), // push from the right, pop back
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
