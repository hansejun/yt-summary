import '../entities/app_settings.dart';

abstract interface class SettingsRepository {
  AppSettings load();
  Future<void> save(AppSettings settings);
}

/// 서버 연결 테스트 (GET /health → 인증 GET /queue).
abstract interface class ConnectionTester {
  Future<ConnectionTestResult> test({
    required String baseUrl,
    required String token,
  });
}
