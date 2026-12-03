/// 로그인된 사용자 (표시용 최소 정보).
class AppUser {
  const AppUser({required this.id, this.email});
  final String id;
  final String? email;
}

/// 인증 저장소. 이메일 매직 링크 로그인만 지원한다 (비밀번호 없음).
abstract interface class AuthRepository {
  AppUser? get currentUser;

  /// 로그인/로그아웃/세션 갱신 시 현재 사용자(없으면 null)를 내보낸다.
  Stream<AppUser?> get changes;

  /// 로그인 링크 메일을 보낸다. 실패 시 [Failure]를 던진다.
  Future<void> sendMagicLink(String email);

  Future<void> signOut();
}
