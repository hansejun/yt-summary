/// 앱 테마 선택 (Flutter ThemeMode와 분리된 도메인 값).
enum AppThemePreference { system, dark, light }

class AppSettings {
  const AppSettings({
    required this.baseUrl,
    this.token = '',
    this.useFake = false,
    this.theme = AppThemePreference.system,
  });

  final String baseUrl;
  final String token;
  final bool useFake;
  final AppThemePreference theme;

  AppSettings copyWith({
    String? baseUrl,
    String? token,
    bool? useFake,
    AppThemePreference? theme,
  }) =>
      AppSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        token: token ?? this.token,
        useFake: useFake ?? this.useFake,
        theme: theme ?? this.theme,
      );
}

/// 연결 테스트 결과.
class ConnectionTestResult {
  const ConnectionTestResult({required this.ok, required this.message});
  final bool ok;
  final String message;
}
