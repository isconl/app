import 'package:flutter/material.dart';

import 'tokens.g.dart';

/// Below this width an app uses its phone-shaped shell; at or above it, its desktop shell.
const double kKitDesktopMinWidth = 900.0;

TextStyle _weight(TextStyle style, FontWeight weight) => style.copyWith(fontWeight: weight);

/// The kit's dark [ThemeData], built only from the generated tokens. An app that needs another
/// accent or a different product name changes the token source for that client, never this file.
ThemeData buildKitTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: TokenColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: TokenColors.green,
      onPrimary: TokenColors.textInverse,
      secondary: TokenColors.cyan,
      surface: TokenColors.panel,
      onSurface: TokenColors.text,
      error: TokenColors.red,
      outline: TokenColors.border,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: TokenFonts.ui,
      bodyColor: TokenColors.text,
      displayColor: TokenColors.text,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: TokenColors.panel,
      foregroundColor: TokenColors.text,
      elevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      shape: CircleBorder(),
      backgroundColor: TokenColors.green,
      foregroundColor: TokenColors.textInverse,
    ),
    dividerTheme: const DividerThemeData(color: TokenColors.border, thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: TokenColors.surface,
      contentTextStyle: TokenType.body2.copyWith(color: TokenColors.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TokenSize.rMd),
        side: const BorderSide(color: TokenColors.border),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: TokenColors.panel,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: TokenColors.panel,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: TokenColors.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TokenSize.rLg),
        side: const BorderSide(color: TokenColors.border),
      ),
      titleTextStyle: TokenType.title,
      contentTextStyle: TokenType.body2,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: TokenColors.bg,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      hintStyle: TokenType.body2.copyWith(color: TokenColors.text3),
      labelStyle: TokenType.small.copyWith(color: TokenColors.text3),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: TokenColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: TokenColors.green),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: TokenColors.red),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: const BorderSide(color: TokenColors.red),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: TokenColors.greenDim,
        foregroundColor: Colors.white,
        textStyle: _weight(TokenType.body2, TokenWeights.semibold),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: Color(0x1AF0F6FC)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: TokenColors.text2,
        textStyle: _weight(TokenType.body2, TokenWeights.medium),
        side: const BorderSide(color: TokenColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: TokenColors.green,
        textStyle: _weight(TokenType.body2, TokenWeights.medium),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected) ? TokenColors.greenBright : TokenColors.text3,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected) ? TokenColors.greenDim : TokenColors.surface,
      ),
      trackOutlineColor: const WidgetStatePropertyAll<Color>(TokenColors.border),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: TokenColors.green,
      inactiveTrackColor: TokenColors.surface,
      thumbColor: TokenColors.greenBright,
      overlayColor: TokenColors.greenBg,
      valueIndicatorColor: TokenColors.surface,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: TokenColors.green,
      linearTrackColor: TokenColors.surface,
      circularTrackColor: TokenColors.surface,
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: TokenColors.greenBright,
      unselectedLabelColor: TokenColors.text3,
      indicatorColor: TokenColors.green,
      dividerColor: TokenColors.border,
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: TokenColors.surface,
      side: const BorderSide(color: TokenColors.border),
      labelStyle: TokenType.small,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: TokenColors.text3,
      textColor: TokenColors.text,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: TokenColors.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: TokenType.body2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TokenSize.rMd),
        side: const BorderSide(color: TokenColors.border),
      ),
    ),
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.compact,
  );
}