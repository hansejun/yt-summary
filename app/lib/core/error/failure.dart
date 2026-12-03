/// 앱 전역에서 쓰는 오류 모델. Flutter/dio에 의존하지 않는다.
sealed class Failure implements Exception {
  const Failure(this.message);

  /// 사용자에게 보여줄 한국어 메시지.
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// 서버에 연결할 수 없음 (Wi-Fi 다름, 서버 꺼짐, 타임아웃 등).
final class ConnectionFailure extends Failure {
  const ConnectionFailure()
      : super('Mac의 ytsum serve에 연결할 수 없습니다 (같은 Wi-Fi인지 확인)');
}

/// 401 — 토큰 불일치.
final class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure([super.message = '인증에 실패했습니다. 설정에서 토큰을 확인하세요.']);
}

/// 404.
final class NotFoundFailure extends Failure {
  const NotFoundFailure([super.message = '대상을 찾을 수 없습니다.']);
}

/// 409 — 예: 대기 중이 아닌 항목 취소.
final class ConflictFailure extends Failure {
  const ConflictFailure([super.message = '현재 상태에서는 처리할 수 없습니다.']);
}

/// 422 — 잘못된 요청.
final class InvalidRequestFailure extends Failure {
  const InvalidRequestFailure([super.message = '요청이 올바르지 않습니다.']);
}

/// 500 또는 응답 형식 오류.
final class ServerFailure extends Failure {
  const ServerFailure([super.message = '서버에서 오류가 발생했습니다.']);
}

/// 그 외.
final class UnknownFailure extends Failure {
  const UnknownFailure([super.message = '알 수 없는 오류가 발생했습니다.']);
}

/// 어떤 예외든 [Failure]로 바꾼다.
Failure toFailure(Object error) =>
    error is Failure ? error : UnknownFailure(error.toString());
