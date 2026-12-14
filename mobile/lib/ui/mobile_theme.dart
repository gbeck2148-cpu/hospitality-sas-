import 'package:flutter/material.dart';

import '../app_context.dart' show enamel, ground, indigo, ink, line, teal;

abstract final class MobilePalette {
  static const lightField = Color(0xFFFAFBFE);
  static const lightError = Color(0xFFB42318);
  static const lightAction = Color(0xFFDCE5FF);
  static const darkSurface = Color(0xFF172436);
  static const darkBackground = Color(0xFF101A28);
  static const darkPrimary = Color(0xFFAAB9FF);
  static const darkSecondary = Color(0xFF78CEC2);
  static const darkAppBar = Color(0xFF0D1B2A);
  static const darkBorder = Color(0xFF344458);
  static const darkField = Color(0xFF1F3044);
  static const darkSnackbar = Color(0xFF26384D);
  static const darkError = Color(0xFFFFB4AB);
  static const mutedText = Color(0xFF667085);
  static const strongText = Color(0xFF344054);
  static const neutralText = Color(0xFF475467);
  static const alternateNeutralText = Color(0xFF58657A);
  static const errorText = Color(0xFFB42318);
  static const deepErrorText = Color(0xFF8B3022);
  static const errorSurface = Color(0xFFFFF1F0);
  static const errorSurfaceBorder = Color(0xFFF2B8B5);
  static const successText = Color(0xFF17685F);
  static const strongSuccessText = Color(0xFF067647);
  static const successSurface = Color(0xFFEAF7F3);
  static const successSurfaceBorder = Color(0xFFB8E3D8);
  static const warningText = Color(0xFF9A6700);
  static const alternateWarningText = Color(0xFF8A5A00);
  static const neutralSurface = Color(0xFFF2F4F7);
  static const successContainer = Color(0xFFE7F6EE);
  static const errorContainer = Color(0xFFFEE4E2);
  static const infoSurface = Color(0xFFEDF1FF);
  static const strongInfoSurface = Color(0xFFEAF0FC);
  static const infoText = Color(0xFF344F91);
  static const successSurfaceTint = Color(0xFFE6F4F1);
  static const neutralSurfaceSubtle = Color(0xFFF9FAFC);
  static const errorSurfaceTint = Color(0xFFFDEBE7);
  static const neutralSurfaceBright = Color(0xFFF8FAFC);
  static const neutralBorder = Color(0xFFE4E7EC);
  static const infoSurfaceBright = Color(0xFFF1F4FF);
  static const neutralBorderStrong = Color(0xFFDDE2EC);
  static const neutralSurfaceSoft = Color(0xFFF4F6FB);
  static const errorBorderStrong = Color(0xFFEDB6AA);
  static const neutralSurfaceMedium = Color(0xFFF0F3F8);
  static const warningTextStrong = Color(0xFF7A4F00);
  static const warningSurfaceBright = Color(0xFFFFF4D6);
  static const warningSurface = Color(0xFFFFF3D6);
  static const warningTextDark = Color(0xFF805B00);
  static const successSurfaceBright = Color(0xFFE6F4EF);
  static const successTileSurface = Color(0xFFE3F1EE);
  static const errorSurfaceBright = Color(0xFFFCE9E7);
  static const neutralSurfaceLow = Color(0xFFF0F2F5);
  static const successTextDark = Color(0xFF20674E);
  static const errorTextDark = Color(0xFF9B332B);
  static const warningTextLow = Color(0xFF79530A);
  static const successNoticeBorder = Color(0xFFB8DCD7);
  static const warningNoticeSurface = Color(0xFFFFF3DD);
  static const warningNoticeBorder = Color(0xFFE6B642);
  static const warningTextNotice = Color(0xFF7A5200);
  static const onDarkText = Color(0xFFD9E2EF);
  static const onDarkMutedText = Color(0xFFD8E1EF);
}

abstract final class MobileSpacing {
  static const micro = 2.0;
  static const tight = 3.0;
  static const xxs = 4.0;
  static const dense = 5.0;
  static const xxsPlus = 6.0;
  static const compact = 7.0;
  static const xs = 8.0;
  static const xsPlus = 9.0;
  static const inline = 11.0;
  static const sm = 12.0;
  static const smPlus = 13.0;
  static const md = 16.0;
  static const mdCompact = 15.0;
  static const mdPlus = 17.0;
  static const mdLarge = 19.0;
  static const lg = 20.0;
  static const lgPlus = 22.0;
  static const xlCompact = 25.0;
  static const xl = 24.0;
  static const xlPlus = 28.0;
  static const fieldInset = 14.0;
  static const sectionTop = 18.0;
  static const buttonVertical = 10.0;
  static const xxlCompact = 30.0;
  static const xxl = 32.0;
  static const xxlPlus = 36.0;
  static const xxxl = 40.0;
  static const xxxlPlus = 42.0;
  static const xxxlWide = 44.0;
  static const heroGap = 54.0;
}

abstract final class MobileRadius {
  static const micro = 5.0;
  static const compact = 4.0;
  static const compactPlus = 9.0;
  static const compactLarge = 10.0;
  static const tooltip = 8.0;
  static const control = 12.0;
  static const menu = 14.0;
  static const card = 16.0;
  static const dialog = 20.0;
  static const sheet = 24.0;
}

abstract final class MobileTypography {
  static const micro = 10.0;
  static const caption = 11.0;
  static const bodySmall = 12.0;
  static const body = 13.0;
  static const bodyLarge = 15.0;
  static const title = 16.0;
  static const titleLarge = 18.0;
  static const headline = 20.0;
  static const display = 22.0;
  static const tightLineHeight = 1.02;
  static const compactLineHeight = 1.35;
  static const bodyLineHeight = 1.4;
  static const readableLineHeight = 1.45;
  static const relaxedLineHeight = 1.5;
  static const displayLetterSpacing = -1.2;
  static const headingLetterSpacing = -0.5;
  static const brandLetterSpacing = 1.3;
  static const navigationBrandLetterSpacing = 1.2;
  static const sectionLabelLetterSpacing = 0.7;
}

abstract final class MobileIconSize {
  static const tiny = 16.0;
  static const compact = 17.0;
  static const small = 18.0;
  static const smallPlus = 19.0;
  static const medium = 20.0;
  static const standard = 24.0;
  static const large = 30.0;
  static const extraLarge = 34.0;
  static const emptyState = 36.0;
  static const feature = 38.0;
  static const hero = 40.0;
}

abstract final class MobileLayout {
  static const compactNavigationWidth = 600.0;
  static const summaryRowStackBreakpoint = 340.0;
  static const compactControlBreakpoint = 480.0;
  static const permissionDropdownWidth = 132.0;
  static const expandedNavigationWidth = 1200.0;
  static const maxContentWidth = 1280.0;
  static const dialogMaxWidth = 520.0;
  static const bottomSheetMaxWidth = 720.0;
  static const detailPlaceholderHeight = 240.0;
  static const inlineProgressIndicatorSize = 18.0;
  static const progressStrokeWidth = 2.0;
  static const compactThumbnailSize = 48.0;
  static const profileImageSize = 72.0;
  static const metricCardMinWidth = 150.0;
  static const compactIconContainerSize = 36.0;
  static const bottomSheetHandleWidth = 36.0;
  static const bottomSheetHandleHeight = 4.0;
  static const tenantToolbarHeight = 82.0;
  static const menuPhotoSize = 70.0;
  static const signupFilterRailHeight = 54.0;
  static const signupActivityChartHeight = 128.0;
  static const imagePreviewErrorHeight = 56.0;
  static const accountAvatarSize = 60.0;
  static const staffInitialAvatarRadius = 17.0;
  static const qrCodeSize = 190.0;
  static const dividerExtent = 1.0;
  static const thumbnailWidth = 120.0;
  static const thumbnailHeight = 84.0;
  static const compactContentHeight = 70.0;
  static const previewContentHeight = 120.0;
  static const emptyStateHeight = 150.0;
  static const compactPanelHeight = 170.0;
  static const panelHeight = 220.0;
  static const largePanelHeight = 320.0;

  static double dialogWidth(BuildContext context) {
    final available = MediaQuery.sizeOf(context).width - 2 * MobileSpacing.xl;
    return available.clamp(0.0, dialogMaxWidth).toDouble();
  }
}

abstract final class MobileDateBounds {
  static DateTime earliest([DateTime? reference]) =>
      DateTime((reference ?? DateTime.now()).year - 100);

  static DateTime latest([DateTime? reference]) =>
      DateTime((reference ?? DateTime.now()).year + 100);
}

abstract final class MobileTouchTarget {
  static const minimum = 48.0;
  static const navigationBarHeight = 72.0;
  static const navigationRailMinWidth = 96.0;
}

ThemeData buildMobileTheme() => _buildTheme(
  brightness: Brightness.light,
  surface: Colors.white,
  background: ground,
  primary: indigo,
  secondary: teal,
  appBarColor: enamel,
  onAppBar: Colors.white,
  cardBorder: line,
  fieldFill: MobilePalette.lightField,
);

ThemeData buildMobileDarkTheme() => _buildTheme(
  brightness: Brightness.dark,
  surface: MobilePalette.darkSurface,
  background: MobilePalette.darkBackground,
  primary: MobilePalette.darkPrimary,
  secondary: MobilePalette.darkSecondary,
  appBarColor: MobilePalette.darkAppBar,
  onAppBar: Colors.white,
  cardBorder: MobilePalette.darkBorder,
  fieldFill: MobilePalette.darkField,
);

ThemeData _buildTheme({
  required Brightness brightness,
  required Color surface,
  required Color background,
  required Color primary,
  required Color secondary,
  required Color appBarColor,
  required Color onAppBar,
  required Color cardBorder,
  required Color fieldFill,
}) {
  final isLight = brightness == Brightness.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: indigo,
    brightness: brightness,
    primary: primary,
    secondary: secondary,
    surface: surface,
    error: isLight ? MobilePalette.lightError : MobilePalette.darkError,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(MobileRadius.control),
  );
  final cardShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(MobileRadius.card),
    side: BorderSide(color: cardBorder),
  );
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(MobileRadius.control),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );

  return base.copyWith(
    scaffoldBackgroundColor: background,
    textTheme: base.textTheme
        .apply(
          bodyColor: isLight ? ink : scheme.onSurface,
          displayColor: isLight ? ink : scheme.onSurface,
        )
        .copyWith(
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: appBarColor,
      foregroundColor: onAppBar,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: onAppBar,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: MobileTouchTarget.navigationBarHeight,
      backgroundColor: surface,
      indicatorColor: scheme.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => base.textTheme.labelSmall?.copyWith(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: surface,
      indicatorColor: scheme.secondaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.primary),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: base.textTheme.labelMedium?.copyWith(
        color: scheme.primary,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: base.textTheme.labelMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fieldFill,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: MobileSpacing.fieldInset,
        vertical: MobileSpacing.fieldInset,
      ),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      errorBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: fieldBorder.copyWith(
        borderSide: BorderSide(color: scheme.error, width: 1.5),
      ),
      labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
    cardTheme: CardThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: cardShape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.dialog),
      ),
      titleTextStyle: base.textTheme.titleLarge?.copyWith(
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(
        color: scheme.onSurface,
        height: MobileTypography.readableLineHeight,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        MobileSpacing.xs,
        MobileSpacing.md,
        MobileSpacing.md,
      ),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: MobileSpacing.lg,
        vertical: MobileSpacing.xl,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: scheme.outlineVariant,
      dragHandleSize: const Size(36, 4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(MobileRadius.sheet),
        ),
      ),
      constraints: const BoxConstraints(
        maxWidth: MobileLayout.bottomSheetMaxWidth,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(MobileTouchTarget.minimum, MobileTouchTarget.minimum),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: MobileSpacing.lg,
            vertical: MobileSpacing.sm,
          ),
        ),
        shape: WidgetStatePropertyAll(controlShape),
        textStyle: WidgetStatePropertyAll(
          base.textTheme.labelLarge!.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(MobileTouchTarget.minimum, MobileTouchTarget.minimum),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: MobileSpacing.lg,
            vertical: MobileSpacing.sm,
          ),
        ),
        shape: WidgetStatePropertyAll(controlShape),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(MobileTouchTarget.minimum, MobileTouchTarget.minimum),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: MobileSpacing.lg,
            vertical: MobileSpacing.sm,
          ),
        ),
        shape: WidgetStatePropertyAll(controlShape),
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(MobileTouchTarget.minimum, MobileTouchTarget.minimum),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(
            horizontal: MobileSpacing.sm,
            vertical: MobileSpacing.buttonVertical,
          ),
        ),
        shape: WidgetStatePropertyAll(controlShape),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(
          Size(MobileTouchTarget.minimum, MobileTouchTarget.minimum),
        ),
        foregroundColor: WidgetStatePropertyAll(scheme.onSurfaceVariant),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: MobileSpacing.md),
      minVerticalPadding: MobileSpacing.xs,
      iconColor: scheme.onSurfaceVariant,
      textColor: scheme.onSurface,
      shape: controlShape,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.menu),
        side: BorderSide(color: cardBorder),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isLight ? enamel : MobilePalette.darkSnackbar,
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(
        color: Colors.white,
      ),
      actionTextColor: isLight ? MobilePalette.lightAction : scheme.primary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.control),
      ),
      insetPadding: const EdgeInsets.fromLTRB(
        MobileSpacing.md,
        0,
        MobileSpacing.md,
        MobileSpacing.md,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.secondaryContainer,
      circularTrackColor: scheme.secondaryContainer,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.outline,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerHighest,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.compact),
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.onSurfaceVariant,
      ),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: surface,
      hourMinuteColor: scheme.secondaryContainer,
      dayPeriodColor: scheme.secondaryContainer,
      dialHandColor: scheme.primary,
      dialBackgroundColor: scheme.surfaceContainerHighest,
      entryModeIconColor: scheme.primary,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.dialog),
      ),
      headerBackgroundColor: scheme.primary,
      headerForegroundColor: scheme.onPrimary,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MobileRadius.card),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: isLight ? enamel : MobilePalette.darkSnackbar,
        borderRadius: BorderRadius.circular(MobileRadius.tooltip),
      ),
      textStyle: base.textTheme.bodySmall?.copyWith(color: Colors.white),
    ),
    dividerColor: scheme.outlineVariant,
    visualDensity: VisualDensity.standard,
  );
}
