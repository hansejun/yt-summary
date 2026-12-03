import 'dart:async';

import '../../../core/error/failure.dart';
import '../domain/auth_repository.dart';

/// 테스트·데모용 인증 저장소 (메모리).
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({bool signedIn = true, this.sendError})
      : _user = signedIn
            ? const AppUser(id: 'fake-user', email: 'demo@example.com')
            : null;

  AppUser? _user;

  /// 설정하면 [sendMagicLink]가 이 오류를 던진다.
  Failure? sendError;

  /// 링크를 보낸 이메일 기록.
  final sentTo = <String>[];

  final _controller = StreamController<AppUser?>.broadcast();

  @override
  AppUser? get currentUser => _user;

  @override
  Stream<AppUser?> get changes => _controller.stream;

  /// 메일 링크를 눌러 로그인된 상황을 흉내 낸다.
  void simulateSignIn([String email = 'demo@example.com']) {
    _user = AppUser(id: 'fake-user', email: email);
    _controller.add(_user);
  }

  @override
  Future<void> sendMagicLink(String email) async {
    if (sendError != null) throw sendError!;
    sentTo.add(email.trim());
  }

  @override
  Future<void> signOut() async {
    _user = null;
    _controller.add(null);
  }
}
