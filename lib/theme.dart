import 'package:flutter/material.dart';

import 'theme_tokens.dart';
import 'util/reader_prefs.dart';

/// The app's colour, type and size names. The values come from theme_tokens.dart, which is generated
/// from limelight's tokens.json (BL26100903); change a value there, not here. The names stay the same
/// so no call site changes. Lesson callouts follow the web values (decision 9 Oct 2026).
/// BI26101804: the active-tab tint of the bottom navigation, named once so everything that wears "the app's subtle nav
/// green" (every secondary FAB, the calendar chips, the active sub-tab) reads the same three colours and cannot drift.
class NavTint {
  static const bg = C.greenBg;
  static const fg = C.greenBright;
  static const border = C.greenDim;
  /// A control that is switched on (the tutor FAB while ask mode is on).
  static const bgOn = C.greenBg2;
  /// BI26111598: the floating buttons' fill, solid: the same green tint laid over the panel colour, so nothing behind
  /// a button shows through it (Sconl, 15 Nov 2026). [fabBgOn] is the switched-on state, a little stronger.
  static const fabBg = Color(0xFF1A2B27);
  static const fabBgOn = Color(0xFF1D352A);
}

class C {
  static const bg = TokenColors.bg;
  static const bgRaised = TokenColors.bgRaised;
  static const panel = TokenColors.panel;
  static const panelHover = TokenColors.panelHover;
  static const surface = TokenColors.surface;
  static const border = TokenColors.border;
  static const borderMid = TokenColors.borderMid;
  static const text = TokenColors.text;
  static const text2 = TokenColors.text2;
  static const text3 = TokenColors.text3;
  static const textInverse = TokenColors.textInverse;
  static const green = TokenColors.green;
  static const greenBright = TokenColors.greenBright;
  static const greenDim = TokenColors.greenDim;
  static const greenHover = TokenColors.greenHover;
  static const greenBg = TokenColors.greenBg;
  static const greenBg2 = TokenColors.greenBg2;
  static const greenGlow = TokenColors.greenGlow;
  static const amber = TokenColors.amber;
  static const amberBg = TokenColors.amberBg;

  /// BI26121237 (Sconl, 12 Dec 2026): "Let the money out be color coded yellow or given a yellow accent, and money in
  /// to be in green". Every QFloat in/out figure, icon and bar uses these two.
  static const moneyIn = TokenColors.green;
  static const moneyOut = Color(0xFFE3B341);
  static const red = TokenColors.red;
  static const redBg = TokenColors.redBg;
  static const cyan = TokenColors.cyan;
  static const cyanBg = TokenColors.cyanBg;
  static const blue = TokenColors.blue;
  static const violet = TokenColors.violet;
  static const violetBg = TokenColors.violetBg;
  static const callLearn = TokenColors.callLearn;
  // CI26103091 / BI26103094: the Health Tip callout of the medicine modules (Sconl, 30 Oct 2026).
  static const callHealth = TokenColors.greenBright;
  static const callHealthBg = TokenColors.greenBg2;
  static const callLearnBg = TokenColors.callLearnBg;
  // BI26111891 (course standard 4.9.0 §8.5): the section takeaways and the Chronicle callouts. Hues chosen to sit
  // apart from every callout a section can already hold (rose and lime are unused elsewhere). Move into sail's
  // tokens.json with the next token build; the values stay the same.
  static const callKeyIdea = Color(0xFFD9849E);
  static const callKeyIdeaBg = Color(0x1AD9849E);
  static const callTakeaway = Color(0xFFA8C95A);
  static const callTakeawayBg = Color(0x1AA8C95A);
  static const callPlayer = TokenColors.cyan;
  static const callPlayerBg = TokenColors.cyanBg;
  static const callRecord = Color(0xFF8FA3B8);
  static const callRecordBg = Color(0x1A8FA3B8);
  static const callJargon = TokenColors.callJargon;
  static const callJargonBg = TokenColors.callJargonBg;
  static const callWatch = TokenColors.callWatch;
  static const callWatchBg = TokenColors.callWatchBg;
  static const callBook = TokenColors.callBook;
  static const callBookBg = TokenColors.callBookBg;
  static const callQuote = TokenColors.callQuote;
  static const callQuoteBg = TokenColors.callQuoteBg;
  static const callResearch = TokenColors.callResearch;
  static const callResearchBg = TokenColors.callResearchBg;
  static const callFact = TokenColors.callFact;
  static const callFactBg = TokenColors.callFactBg;
  static const callQuiz = TokenColors.callQuiz;
  static const callQuizBg = TokenColors.callQuizBg;

  static Color forPriority(String p) => switch (p.toLowerCase()) {
        'high' => red,
        'low' => text3,
        _ => amber,
      };

  static Color forSeverity(String s) => switch (s.toLowerCase()) {
        'high' || 'critical' => red,
        'medium' || 'warn' => amber,
        _ => cyan,
      };
}

/// Type scale. UI font is Inter; identifiers, hashes and timestamps use JetBrains Mono.
class T {
  static const body = TokenType.body;
  static const body2 = TokenType.body2;
  static const small = TokenType.small;
  static const tiny = TokenType.tiny;
  static const label = TokenType.label;
  static const title = TokenType.title;
  static const headline = TokenType.headline;
  static const mono = TokenType.mono;
  static const monoSmall = TokenType.monoSmall;
  static const idBadge = TokenType.idBadge;

  /// The small monospace status line: the app-bar status chip and the checkpoint card share it.
  static final statusMono = monoSmall.copyWith(fontSize: 11, color: C.text3);

  /// BI26121606 (Sconl, 16 Dec 2026: body text "too small"): the one style for reading text outside the reader:
  /// descriptions, reasons, summaries, dossier lines. It is the module reader's paragraph (16.5 at M) and line height
  /// (1.65), and it follows his reader settings: the S/M/L/XL size and relaxed spacing.
  static TextStyle get prose {
    final p = ReaderPrefs.instance;
    return body.copyWith(fontSize: 16.5 * ReaderPrefs.sizeScales[p.sizeStep] / ReaderPrefs.sizeScales[1], height: 1.65 + p.lineBoost, color: C.text2);
  }

    static TextStyle w500(TextStyle s) => s.copyWith(fontWeight: FontWeight.w500);
  static TextStyle w600(TextStyle s) => s.copyWith(fontWeight: FontWeight.w600);
  static TextStyle c(TextStyle s, Color color) => s.copyWith(color: color);
}

/// Shape and spacing. rMd is 10 in the app (BG26091015) and 8 on the web; see tokens.json.
class Sz {
  static const rSm = TokenSize.rSm;
  static const rMd = TokenSize.rMd;
  static const rLg = TokenSize.rLg;
  static const rCard = TokenSize.rCard;
  static const rXl = TokenSize.rXl;

  /// 5 Dec 2026, per Sconl: one button shape across the whole app, rounded like iSpark's Learning, Done and Opened
  /// pills (about a third of the height), never a full pill and never a sharp box. Every button theme reads this.
  static const rButton = 12.0;
  static const buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(rButton)));
  // BI26121104 (Sconl, 11 Dec 2026: "some of the elements feel claustrophobic to each other, this is throughout the
  // whole app"): two steps more room than the token file's 14 and 10, for every card and grid that reads these.
  static const pad = TokenSize.pad + 2; // card padding
  static const gap = TokenSize.gap + 2; // grid gap

  /// BI26122359 (Sconl, 23 Dec 2026): the one gap between cards and tiles in every card list and grid in the app.
  static const cardGap = gap;

  /// Below this width, the web build gets the phone-shaped [Shell] instead
  /// of [DesktopShell] - see ui/adaptive_shell.dart.
  static const desktopMinWidth = 900.0;
}

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    colorScheme: const ColorScheme.dark(
      primary: C.green,
      onPrimary: C.textInverse,
      // BI26101519: no blue in a control. Material derives chips, segmented buttons, selected
      // toggles and tonal fills from the secondary family, so it is the app's green.
      secondary: C.green,
      onSecondary: C.textInverse,
      secondaryContainer: C.greenBg2,
      onSecondaryContainer: C.greenBright,
      tertiary: C.green,
      surface: C.panel,
      onSurface: C.text,
      error: C.red,
      outline: C.border,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: 'Inter',
      bodyColor: C.text,
      displayColor: C.text,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: C.panel,
      foregroundColor: C.text,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      shape: CircleBorder(),
      backgroundColor: C.green,
      foregroundColor: C.textInverse,
    ),
    dividerTheme: const DividerThemeData(color: C.border, thickness: 1, space: 1),
    // BI26121603 (Sconl, 16 Dec 2026): one alert style for the whole app, floating clear of the floating buttons
    // (they stand about 88 px high on the right), rounded and in the app's own panel colours.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: C.panelHover,
      contentTextStyle: T.body2.copyWith(color: C.text, height: 1.35),
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 104),
      elevation: 6,
      actionTextColor: C.greenBright,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: C.borderMid),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.panel,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: C.panel,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: C.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Sz.rLg),
        side: const BorderSide(color: C.border),
      ),
      titleTextStyle: T.title,
      contentTextStyle: T.body2,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.bg,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      hintStyle: T.body2.copyWith(color: C.text3),
      labelStyle: T.small.copyWith(color: C.text3),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: C.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: C.green),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: C.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: C.red),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.greenDim,
        foregroundColor: Colors.white,
        // A light shade over the button's own colour, so the app's green reads as a gradient (Sconl, 27 Dec 2026: "just
        // to breathe a little life into the app"). A product's view replaces it with its own (brandTheme).
        backgroundBuilder: (context, states, child) => states.contains(WidgetState.disabled)
            ? child!
            : Ink(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0x26FFFFFF), Color(0x1F000000)])), child: child),
        textStyle: T.w600(T.body2),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(Sz.rButton)),
          side: BorderSide(color: Color(0x1AF0F6FC)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        minimumSize: const Size(64, 44),
        visualDensity: VisualDensity.standard,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.text2,
        textStyle: T.w500(T.body2),
        side: const BorderSide(color: C.border),
        shape: Sz.buttonShape,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        minimumSize: const Size(64, 44),
        visualDensity: VisualDensity.standard,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.green,
        textStyle: T.w500(T.body2),
        shape: Sz.buttonShape,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        minimumSize: const Size(48, 40),
        visualDensity: VisualDensity.standard,
      ),
    ),
    // Sconl, 21 Nov 2026: no button in the app should look squashed. Every button theme opts out of the app-wide
    // compact density and carries a real minimum height; icon buttons keep a full touch target.
    iconButtonTheme: const IconButtonThemeData(style: ButtonStyle(visualDensity: VisualDensity.standard)),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: Sz.buttonShape,
        minimumSize: const Size(64, 44),
        visualDensity: VisualDensity.standard,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? C.greenBright : C.text3),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? C.greenDim : C.surface),
      trackOutlineColor: const WidgetStatePropertyAll(C.border),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: C.green,
      inactiveTrackColor: C.surface,
      thumbColor: C.greenBright,
      overlayColor: C.greenBg,
      valueIndicatorColor: C.surface,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: C.green,
      linearTrackColor: C.surface,
      circularTrackColor: C.surface,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: C.greenBright,
      unselectedLabelColor: C.text3,
      indicatorColor: C.green,
      dividerColor: C.border,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: C.surface,
      selectedColor: C.greenBg2,
      checkmarkColor: C.greenBright,
      side: const BorderSide(color: C.border),
      labelStyle: T.small,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      shape: Sz.buttonShape,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : null),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.textInverse : C.text2),
        side: const WidgetStatePropertyAll(BorderSide(color: C.border)),
        visualDensity: VisualDensity.standard,
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
        minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
        shape: const WidgetStatePropertyAll(Sz.buttonShape),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : null),
      checkColor: const WidgetStatePropertyAll(C.textInverse),
      side: const BorderSide(color: C.text3, width: 1.5),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green : C.text3),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: C.text3,
      textColor: C.text,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: C.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: T.body2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Sz.rMd),
        side: const BorderSide(color: C.border),
      ),
    ),
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.compact,
  );
}
