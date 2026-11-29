import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_palette.dart';

const appThemeModePreferenceKey = 'ui_theme_mode';

class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.page,
    required this.surface,
    required this.surfaceVariant,
    required this.primary,
    required this.accent,
    required this.ink,
    required this.muted,
    required this.border,
    required this.icon,
    required this.success,
    required this.error,
  });

  final Color page;
  final Color surface;
  final Color surfaceVariant;
  final Color primary;
  final Color accent;
  final Color ink;
  final Color muted;
  final Color border;
  final Color icon;
  final Color success;
  final Color error;

  static const light = AppColors(
    page: AppPalette.page,
    surface: AppPalette.surface,
    surfaceVariant: AppPalette.ice,
    primary: AppPalette.primary,
    accent: AppPalette.accent,
    ink: AppPalette.primary,
    muted: AppPalette.muted,
    border: AppPalette.border,
    icon: AppPalette.icon,
    success: AppPalette.success,
    error: AppPalette.error,
  );

  static const dark = AppColors(
    page: Color(0xff101923),
    surface: Color(0xff192635),
    surfaceVariant: Color(0xff223447),
    primary: Color(0xff263f5c),
    accent: Color(0xff85cde0),
    ink: Color(0xffe8f0f7),
    muted: Color(0xffa8bacb),
    border: Color(0xff354b60),
    icon: Color(0xff9bd8e7),
    success: Color(0xff56c5a6),
    error: Color(0xffff8a80),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ?? light;

  @override
  AppColors copyWith({
    Color? page,
    Color? surface,
    Color? surfaceVariant,
    Color? primary,
    Color? accent,
    Color? ink,
    Color? muted,
    Color? border,
    Color? icon,
    Color? success,
    Color? error,
  }) => AppColors(
    page: page ?? this.page,
    surface: surface ?? this.surface,
    surfaceVariant: surfaceVariant ?? this.surfaceVariant,
    primary: primary ?? this.primary,
    accent: accent ?? this.accent,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    border: border ?? this.border,
    icon: icon ?? this.icon,
    success: success ?? this.success,
    error: error ?? this.error,
  );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      page: Color.lerp(page, other.page, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      icon: Color.lerp(icon, other.icon, t)!,
      success: Color.lerp(success, other.success, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}

ThemeData appTheme(ThemeMode mode) {
  final colors = mode == ThemeMode.dark ? AppColors.dark : AppColors.light;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppPalette.primary,
        brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: colors.accent,
        onPrimary: mode == ThemeMode.dark
            ? const Color(0xff101923)
            : Colors.white,
        secondary: colors.accent,
        surface: colors.surface,
        onSurface: colors.ink,
        error: colors.error,
      );
  return ThemeData(
    useMaterial3: true,
    brightness: mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: colors.page,
    colorScheme: scheme,
    fontFamily: 'Roboto',
    extensions: [colors],
    appBarTheme: AppBarTheme(
      backgroundColor: colors.page,
      foregroundColor: colors.ink,
      surfaceTintColor: Colors.transparent,
    ),
    cardTheme: CardThemeData(color: colors.surface),
    dialogTheme: DialogThemeData(backgroundColor: colors.surface),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
    ),
    dividerColor: colors.border,
    snackBarTheme: SnackBarThemeData(
      backgroundColor: mode == ThemeMode.dark
          ? const Color(0xff304256)
          : const Color(0xff263f5c),
      contentTextStyle: const TextStyle(color: Colors.white),
    ),
  );
}

class AppThemeController extends ChangeNotifier {
  AppThemeController(this._mode);

  ThemeMode _mode;
  ThemeMode get mode => _mode;
  Future<void> _writeQueue = Future<void>.value();

  void setMode(ThemeMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    _writeQueue = _writeQueue
        .catchError((Object error) {
          debugPrint('Could not save theme preference: $error');
        })
        .then((_) async {
          final preferences = await SharedPreferences.getInstance();
          await preferences.setString(
            appThemeModePreferenceKey,
            preferenceForMode(mode),
          );
        })
        .catchError((Object error) {
          debugPrint('Could not save theme preference: $error');
        });
  }

  static ThemeMode modeFromPreference(String? value) =>
      value == 'light' ? ThemeMode.light : ThemeMode.dark;

  static String preferenceForMode(ThemeMode mode) =>
      mode == ThemeMode.dark ? 'dark' : 'light';
}
