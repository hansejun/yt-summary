/// 앱 테마 선택 (Flutter ThemeMode와 분리된 도메인 값).
enum AppThemePreference { system, dark, light }

class AppSettings {
  const AppSettings({
    this.useFake = false,
    this.theme = AppThemePreference.system,
  });

  final bool useFake;
  final AppThemePreference theme;

  AppSettings copyWith({
    bool? useFake,
    AppThemePreference? theme,
  }) =>
      AppSettings(
        useFake: useFake ?? this.useFake,
        theme: theme ?? this.theme,
      );
}
