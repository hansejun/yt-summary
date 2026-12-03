/// 앱 전역 설정 상수.
///
/// Supabase 접속 정보는 `--dart-define-from-file=env.json`으로 주입한다
/// (`env.example.json` 참고).
class AppConfig {
  const AppConfig._();

  static const String supabaseUrl =
      String.fromEnvironment('SUPABASE_URL', defaultValue: '');

  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

  /// Supabase 접속 정보가 모두 주입되었는지.
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// 로그인 메일 링크가 앱으로 돌아오는 주소 (iOS URL 스킴 + Supabase redirect allow list).
  static const String authRedirectUrl =
      'com.hansejun.ytsummary://login-callback';

  /// 공유 확장에 입력할 intake 함수 주소.
  static String get intakeUrl => supabaseUrl.isEmpty
      ? 'https://<project-ref>.supabase.co/functions/v1/intake'
      : '$supabaseUrl/functions/v1/intake';

  /// `--dart-define=USE_FAKE=true` 로 기본값을 가짜 데이터 모드로 시작.
  static const bool useFakeByDefault =
      bool.fromEnvironment('USE_FAKE', defaultValue: false);

  /// 개발/스크린샷용: `--dart-define=INITIAL_ROUTE=/queue`
  static const String initialRoute =
      String.fromEnvironment('INITIAL_ROUTE', defaultValue: '/feed');

  /// 개발용: `--dart-define=DEFAULT_THEME=light|dark|system` (저장된 설정이 없을 때)
  static const String defaultTheme =
      String.fromEnvironment('DEFAULT_THEME', defaultValue: 'dark');

  static const int feedPageSize = 20;
}
