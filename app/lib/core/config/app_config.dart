/// 앱 전역 설정 상수.
class AppConfig {
  const AppConfig._();

  /// 기본 서버 주소 (시뮬레이터 → 같은 Mac의 ytsum serve).
  static const String defaultBaseUrl = 'http://127.0.0.1:8787';

  /// `--dart-define=USE_FAKE=true` 로 기본값을 가짜 데이터 모드로 시작.
  static const bool useFakeByDefault =
      bool.fromEnvironment('USE_FAKE', defaultValue: false);

  /// 개발/스크린샷용: `--dart-define=INITIAL_ROUTE=/queue`
  static const String initialRoute =
      String.fromEnvironment('INITIAL_ROUTE', defaultValue: '/feed');

  /// 개발용: `--dart-define=DEFAULT_THEME=light|dark|system` (저장된 설정이 없을 때)
  static const String defaultTheme =
      String.fromEnvironment('DEFAULT_THEME', defaultValue: 'dark');

  static const Duration connectTimeout = Duration(seconds: 5);
  static const Duration receiveTimeout = Duration(seconds: 20);

  static const int feedPageSize = 20;
}
