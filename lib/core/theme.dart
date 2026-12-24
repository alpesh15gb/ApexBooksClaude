import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// ApexBooks design system.
///
/// Brand: one solid indigo, teal accent, emerald / rose / amber for
/// money states, slate neutrals. Type is Inter (bundled, OFL licence) with
/// tabular figures for amounts. Light and dark modes share one set of tokens.
/// See docs/REDESIGN.md for usage rules.
class AppColors {
  // Brand
  static const brand = Color(0xFF4F46E5); // indigo 600
  static const brandDeep = Color(0xFF3730A3); // indigo 800
  static const violet = Color(0xFF7C3AED); // violet 600
  static const accent = Color(0xFF0D9488); // teal 600
  static const sky = Color(0xFF0284C7);
  static const pink = Color(0xFFDB2777);

  // Money states
  static const positive = Color(0xFF059669); // emerald 600
  static const negative = Color(0xFFE11D48); // rose 600
  static const warning = Color(0xFFD97706); // amber 600

  // Neutrals (slate)
  static const ink = Color(0xFF0F172A);
  static const inkSoft = Color(0xFF475569);
  static const muted = Color(0xFF94A3B8);
  static const lineLight = Color(0xFFE5E7EF);
  static const canvasLight = Color(0xFFF5F6FA);

  static const canvasDark = Color(0xFF0A0E17);
  static const surfaceDark = Color(0xFF111725);
  static const surfaceDark2 = Color(0xFF172033);
  static const surfaceDark3 = Color(0xFF1E293B);
  static const lineDark = Color(0xFF243044);

  /// Distinct colours per category (charts, avatars, icons).
  static const series = [
    brand,
    accent,
    Color(0xFFF59E0B),
    pink,
    sky,
    violet,
    Color(0xFF16A34A),
    Color(0xFFEA580C),
  ];
}

/// Fills for the few surfaces that carry colour (primary buttons, the
/// selected state, a money-state panel). They are solid on purpose: no
/// two-hue gradients anywhere in the app. They stay `Gradient`s only so the
/// `BoxDecoration(gradient: ...)` call sites keep working.
class AppGradients {
  static const brand = LinearGradient(colors: [AppColors.brand, AppColors.brand]);

  static const brandSoft = LinearGradient(colors: [AppColors.brand, AppColors.brand]);

  static LinearGradient tint(Color c) => LinearGradient(colors: [c, c]);
}

/// Spacing scale (4-pt grid).
class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

class Radii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 22;
  static const double pill = 999;

  static final card = BorderRadius.circular(lg);
  static final field = BorderRadius.circular(md);
}

/// Elevation as soft layered shadows. Dark mode relies on surface tone, so
/// e1 is empty there.
class Elevations {
  static List<BoxShadow> e1(Brightness b) => b == Brightness.dark
      ? const []
      : const [
          BoxShadow(color: Color(0x0A0F172A), blurRadius: 2, offset: Offset(0, 1)),
          BoxShadow(color: Color(0x0D0F172A), blurRadius: 12, offset: Offset(0, 4)),
        ];

  static List<BoxShadow> e2(Brightness b) => b == Brightness.dark
      ? const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 12))]
      : const [
          BoxShadow(color: Color(0x0F0F172A), blurRadius: 4, offset: Offset(0, 2)),
          BoxShadow(color: Color(0x1A0F172A), blurRadius: 28, offset: Offset(0, 14)),
        ];

  /// Lift for a coloured surface (a primary button, a selected tile).
  /// Neutral on purpose: a coloured glow under a button reads as decoration.
  /// The colour argument is kept so call sites don't change.
  static List<BoxShadow> glow(Color c) => const [
        BoxShadow(color: Color(0x140F172A), blurRadius: 2, offset: Offset(0, 1)),
        BoxShadow(color: Color(0x0F0F172A), blurRadius: 8, offset: Offset(0, 3)),
      ];
}

class Motion {
  static const fast = Duration(milliseconds: 160);
  static const medium = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 520);
  static const curve = Curves.easeOutCubic;
  static const emphasized = Cubic(0.2, 0, 0, 1);
}

/// Tabular figures so amounts line up in columns.
const tabular = [FontFeature.tabularFigures()];

extension ThemeX on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get cs => Theme.of(this).colorScheme;
  TextTheme get tt => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Card / panel surface colour.
  Color get panel => isDark ? AppColors.surfaceDark : Colors.white;

  /// Hairline colour for borders and dividers.
  Color get line => isDark ? AppColors.lineDark : AppColors.lineLight;
}

class AppTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ColorScheme _scheme(Brightness b) {
    if (b == Brightness.light) {
      return ColorScheme.fromSeed(seedColor: AppColors.brand).copyWith(
        primary: AppColors.brand,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE0E7FF),
        onPrimaryContainer: const Color(0xFF1E1B4B),
        secondary: AppColors.violet,
        secondaryContainer: const Color(0xFFEDE9FE),
        onSecondaryContainer: const Color(0xFF2E1065),
        tertiary: AppColors.accent,
        tertiaryContainer: const Color(0xFFCCFBF1),
        onTertiaryContainer: const Color(0xFF042F2E),
        error: AppColors.negative,
        surface: Colors.white,
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.inkSoft,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: const Color(0xFFF8F9FC),
        surfaceContainer: const Color(0xFFF2F4F8),
        surfaceContainerHigh: const Color(0xFFECEFF5),
        surfaceContainerHighest: const Color(0xFFE5E8F0),
        outline: const Color(0xFFCBD2DE),
        outlineVariant: AppColors.lineLight,
        inverseSurface: AppColors.ink,
        shadow: AppColors.ink,
      );
    }
    return ColorScheme.fromSeed(seedColor: AppColors.brand, brightness: Brightness.dark).copyWith(
      primary: const Color(0xFF8B8DFB),
      onPrimary: const Color(0xFF14123A),
      primaryContainer: const Color(0xFF2E2A7A),
      onPrimaryContainer: const Color(0xFFE0E7FF),
      secondary: const Color(0xFFB59CFB),
      secondaryContainer: const Color(0xFF3B2470),
      onSecondaryContainer: const Color(0xFFEDE9FE),
      tertiary: const Color(0xFF2DD4BF),
      tertiaryContainer: const Color(0xFF134E4A),
      onTertiaryContainer: const Color(0xFFCCFBF1),
      error: const Color(0xFFFB7185),
      surface: AppColors.surfaceDark,
      onSurface: const Color(0xFFE6EAF2),
      onSurfaceVariant: const Color(0xFF94A3B8),
      surfaceContainerLowest: AppColors.canvasDark,
      surfaceContainerLow: const Color(0xFF0E1420),
      surfaceContainer: AppColors.surfaceDark2,
      surfaceContainerHigh: AppColors.surfaceDark3,
      surfaceContainerHighest: const Color(0xFF263247),
      outline: const Color(0xFF334155),
      outlineVariant: AppColors.lineDark,
      inverseSurface: const Color(0xFFE6EAF2),
      shadow: Colors.black,
    );
  }

  static TextTheme _text(ColorScheme cs) {
    TextStyle s(double size, FontWeight w, {double ls = 0, double h = 1.3, Color? c}) => TextStyle(
          fontFamily: 'Inter',
          fontSize: size,
          fontWeight: w,
          letterSpacing: ls,
          height: h,
          color: c ?? cs.onSurface,
        );
    return TextTheme(
      displayLarge: s(48, FontWeight.w800, ls: -1.6, h: 1.1),
      displayMedium: s(38, FontWeight.w800, ls: -1.2, h: 1.1),
      displaySmall: s(30, FontWeight.w700, ls: -0.8, h: 1.15),
      headlineLarge: s(28, FontWeight.w700, ls: -0.7, h: 1.2),
      headlineMedium: s(24, FontWeight.w700, ls: -0.5, h: 1.2),
      headlineSmall: s(20, FontWeight.w700, ls: -0.3, h: 1.25),
      titleLarge: s(18, FontWeight.w700, ls: -0.2),
      titleMedium: s(15.5, FontWeight.w600, ls: -0.1),
      titleSmall: s(13.5, FontWeight.w600),
      bodyLarge: s(15, FontWeight.w400, h: 1.45),
      bodyMedium: s(14, FontWeight.w400, h: 1.45),
      bodySmall: s(12.5, FontWeight.w400, h: 1.4, c: cs.onSurfaceVariant),
      labelLarge: s(14, FontWeight.w600, ls: 0.1),
      labelMedium: s(12.5, FontWeight.w600, ls: 0.1),
      labelSmall: s(12, FontWeight.w600),
    );
  }

  static ThemeData _build(Brightness b) {
    final cs = _scheme(b);
    final text = _text(cs);
    final dark = b == Brightness.dark;
    final panel = dark ? AppColors.surfaceDark : Colors.white;
    final line = dark ? AppColors.lineDark : AppColors.lineLight;
    final canvas = dark ? AppColors.canvasDark : AppColors.canvasLight;
    final fieldFill = dark ? AppColors.surfaceDark2 : const Color(0xFFF7F8FB);

    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: Radii.field,
          borderSide: BorderSide(color: c, width: w),
        );

    final shape12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: cs,
      fontFamily: 'Inter',
      textTheme: text,
      primaryTextTheme: text,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
      }),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: cs.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        shadowColor: line,
        titleSpacing: Space.lg,
        titleTextStyle: text.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
        systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: panel,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: Radii.card, side: BorderSide(color: line)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fieldFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        border: border(line),
        enabledBorder: border(line),
        focusedBorder: border(cs.primary, 1.6),
        errorBorder: border(cs.error),
        focusedErrorBorder: border(cs.error, 1.6),
        labelStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        floatingLabelStyle: text.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
        hintStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant.withValues(alpha: 0.8)),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: text.labelLarge,
          shape: shape12,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, 48),
          elevation: 0,
          textStyle: text.labelLarge,
          shape: shape12,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          textStyle: text.labelLarge,
          side: BorderSide(color: line, width: 1.2),
          foregroundColor: cs.onSurface,
          shape: shape12,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(textStyle: text.labelLarge, shape: shape12),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(shape: shape12)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle: text.labelLarge,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: panel,
        selectedColor: cs.primaryContainer,
        side: BorderSide(color: line),
        labelStyle: text.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.pill)),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: panel,
          selectedBackgroundColor: cs.primaryContainer,
          selectedForegroundColor: cs.onPrimaryContainer,
          side: BorderSide(color: line),
          textStyle: text.labelMedium,
          shape: shape12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cs.primaryContainer,
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelSmall?.copyWith(
              color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            )),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              size: 23,
              color: s.contains(WidgetState.selected) ? cs.primary : cs.onSurfaceVariant,
            )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: panel,
        elevation: 0,
        indicatorColor: cs.primaryContainer,
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        selectedIconTheme: IconThemeData(color: cs.primary, size: 22),
        unselectedIconTheme: IconThemeData(color: cs.onSurfaceVariant, size: 22),
        selectedLabelTextStyle: text.labelLarge?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w700),
        unselectedLabelTextStyle:
            text.labelLarge?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w500),
        minExtendedWidth: 232,
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        labelColor: cs.primary,
        unselectedLabelColor: cs.onSurfaceVariant,
        indicatorColor: cs.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: line,
        tabAlignment: TabAlignment.start,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: panel,
        showDragHandle: true,
        dragHandleColor: cs.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl + 4)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: line),
        ),
        textStyle: text.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? AppColors.surfaceDark3 : AppColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        insetPadding: const EdgeInsets.all(Space.lg),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
        titleTextStyle: text.titleSmall?.copyWith(fontSize: 14.5),
        subtitleTextStyle: text.bodySmall,
        iconColor: cs.onSurfaceVariant,
        shape: shape12,
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Colors.white : cs.outline),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? cs.primary : cs.surfaceContainerHighest),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.surfaceContainerHigh,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: dark ? AppColors.surfaceDark3 : AppColors.ink,
          borderRadius: BorderRadius.circular(Radii.sm),
        ),
        textStyle: text.labelSmall?.copyWith(color: Colors.white),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: cs.onSurfaceVariant,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.xl)),
      ),
      drawerTheme: DrawerThemeData(backgroundColor: panel, surfaceTintColor: Colors.transparent),
    );
  }
}
