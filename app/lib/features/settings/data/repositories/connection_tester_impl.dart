import 'package:dio/dio.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/entities/app_settings.dart';
import '../../domain/repositories/settings_repository.dart';

/// 입력된 값(저장 전이라도)으로 서버를 점검한다.
class ConnectionTesterImpl implements ConnectionTester {
  const ConnectionTesterImpl();

  @override
  Future<ConnectionTestResult> test({
    required String baseUrl,
    required String token,
  }) async {
    final dio = buildDio(baseUrl: baseUrl, token: token);
    try {
      final health = await dio.get('/health');
      final data = health.data;
      final version = data is Map ? data['version'] : null;
      try {
        await dio.get('/queue');
      } on DioException catch (e) {
        final f = mapDioException(e);
        if (f is UnauthorizedFailure) {
          return const ConnectionTestResult(
              ok: false, message: '서버는 응답하지만 토큰이 올바르지 않습니다 (401).');
        }
        return ConnectionTestResult(ok: false, message: f.message);
      }
      return ConnectionTestResult(
        ok: true,
        message: '연결 성공${version != null ? ' · 서버 v$version' : ''} · 인증 확인됨',
      );
    } on DioException catch (e) {
      return ConnectionTestResult(ok: false, message: mapDioException(e).message);
    } finally {
      dio.close();
    }
  }
}

/// 가짜 모드에서 쓰는 즉시 성공 테스터.
class FakeConnectionTester implements ConnectionTester {
  const FakeConnectionTester();

  @override
  Future<ConnectionTestResult> test(
          {required String baseUrl, required String token}) async =>
      const ConnectionTestResult(ok: true, message: '가짜 데이터 모드 — 서버 연결 없이 동작 중입니다.');
}
