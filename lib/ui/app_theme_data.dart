import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

const appPageGutter = 16.0;
const appCardInnerHorizontal = 14.0;
const appSectionGap = 18.0;
const appTopBarEdgeInset = 8.0;
const appMicroRadius = 4.0;
const appMediaThumbRadius = 8.0;
const appBadgeRadius = 6.0;
const appInnerRadius = 12.0;
const appComposerRadius = 22.0;
const appCardRadius = 16.0;
const appSheetRadius = 22.0;
const appDialogRadius = 20.0;
const appInputRadius = appInnerRadius;
const appCapsuleRadius = 999.0;
const appDividerThickness = 0.5;
const appCardDividerThickness = 0.8;

EdgeInsets appPagePadding(BuildContext context,
        {double top = 16, double bottom = 16}) =>
    EdgeInsets.fromLTRB(appPageGutter, top, appPageGutter,
        bottom + MediaQuery.paddingOf(context).bottom);

bool appIsAmoled(ColorScheme colors) =>
    colors.brightness == Brightness.dark && colors.surface == Colors.black;

BorderSide appSurfaceBorder(ColorScheme colors) => appIsAmoled(colors)
    ? BorderSide(color: colors.outlineVariant, width: appDividerThickness)
    : BorderSide.none;

Color appLikedColor(ColorScheme colors) => colors.brightness == Brightness.dark
    ? const Color(0xffff637b)
    : const Color(0xffc52543);

bool appReduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

/// Card-to-card separator, a touch stronger than [ColorScheme.outlineVariant]
/// so it stays legible on light and AMOLED black surfaces.
Color appCardDividerColor(ThemeData theme) => theme.colorScheme.outlineVariant
    .withValues(alpha: theme.brightness == Brightness.dark ? .72 : .65);
const appToastRadius = 16.0;
const appToastPadding = EdgeInsetsDirectional.fromSTEB(14, 9, 12, 9);
const appToastMargin = EdgeInsets.fromLTRB(16, 0, 16, 10);

const appSheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(appSheetRadius)),
);

/// Colour-emoji fallback for Android devices whose system emoji font predates
/// Unicode 14+ emoji (such as 🩵 🩷 🫚 🐦‍🔥). Do NOT add `Apple Color Emoji`
/// or enable this fallback on iOS: `Apple Color Emoji` maps ASCII space (0x20)
/// and keycap digits (0x30-0x39), which breaks iOS text/digit spacing if placed
/// in `ThemeData.fontFamilyFallback`, and iOS already handles full emoji
/// cascading natively via CoreText.
const appEmojiFontFamily = 'NotoColorEmojiNew';
const appFontFamilyFallback = <String>[
  appEmojiFontFamily,
];

ThemeData buildAppTheme(Brightness brightness, {bool pureBlack = false}) {
  final dark = brightness == Brightness.dark;
  final amoled = dark && pureBlack;
  Color neutral(int light, int darkValue, [int? blackValue]) => Color(
      amoled && blackValue != null ? blackValue : (dark ? darkValue : light));
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xff167d9a),
    brightness: brightness,
  ).copyWith(
    surface: neutral(0xfffafafa, 0xff141414, 0xff000000),
    surfaceDim: neutral(0xffdedede, 0xff141414, 0xff000000),
    surfaceBright: neutral(0xfffdfdfd, 0xff373737),
    surfaceContainerLowest: neutral(0xffffffff, 0xff0f0f0f, 0xff000000),
    surfaceContainerLow: neutral(0xfff6f6f6, 0xff1c1c1c, 0xff0d0d0d),
    surfaceContainer: neutral(0xffefefef, 0xff222222, 0xff141414),
    surfaceContainerHigh: neutral(0xffeaeaea, 0xff2b2b2b, 0xff1d1d1d),
    surfaceContainerHighest: neutral(0xffe3e3e3, 0xff343434, 0xff262626),
    onSurface: neutral(0xff1c1c1c, 0xffeeeeee),
    onSurfaceVariant: neutral(0xff535353, 0xffbfbfbf),
    outline: neutral(0xff747474, 0xff949494),
    outlineVariant: neutral(0xffd0d0d0, 0xff464646, 0xff2e2e2e),
    inverseSurface: neutral(0xff2d2d2d, 0xffe5e5e5),
    onInverseSurface: neutral(0xfff6f6f6, 0xff262626),
    surfaceTint: Colors.transparent,
  );
  const inputRadius = BorderRadius.all(Radius.circular(appInputRadius));
  const cardRadius = BorderRadius.all(Radius.circular(appCardRadius));
  const dialogRadius = BorderRadius.all(Radius.circular(appDialogRadius));
  final inputBorder = OutlineInputBorder(
    borderRadius: inputRadius,
    borderSide:
        BorderSide(color: colors.outlineVariant, width: appDividerThickness),
  );
  final surfaceBorder = appSurfaceBorder(colors);
  const defaultTransitions = PageTransitionsTheme();
  return ThemeData(
    useMaterial3: true,
    fontFamilyFallback: defaultTargetPlatform == TargetPlatform.android
        ? appFontFamilyFallback
        : null,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.25,
      ),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
      closeButtonIconBuilder: (_) => const Icon(Icons.close_rounded, size: 22),
    ),
    checkboxTheme: const CheckboxThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(5)),
      ),
      visualDensity: VisualDensity.compact,
    ),
    cardTheme: CardThemeData(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape:
          RoundedRectangleBorder(borderRadius: cardRadius, side: surfaceBorder),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: dialogRadius, side: surfaceBorder),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surfaceContainerLow,
      modalBackgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: appSheetShape.copyWith(side: surfaceBorder),
      clipBehavior: Clip.antiAlias,
      dragHandleSize: const Size(34, 4),
      dragHandleColor: colors.outlineVariant,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: amoled ? 0 : 6,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(14)),
        side: surfaceBorder,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant,
      space: appDividerThickness,
      thickness: appDividerThickness,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      isDense: true,
      filled: true,
      fillColor:
          amoled ? colors.surfaceContainerLow : colors.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.error),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: colors.error, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.inverseSurface,
      contentTextStyle: TextStyle(color: colors.onInverseSurface, fontSize: 14),
      actionTextColor: colors.inversePrimary,
      elevation: 2,
      insetPadding: appToastMargin,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(appToastRadius)),
      ),
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        ...defaultTransitions
            .builders, // Includes Cupertino builders on iOS and macOS.
        TargetPlatform.android: const ZoomPageTransitionsBuilder(),
      },
    ),
  );
}
