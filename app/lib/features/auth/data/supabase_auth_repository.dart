import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/error/failure.dart';
import '../../../core/network/supabase/supabase_errors.dart';
import '../domain/auth_repository.dart';

AppUser? _toUser(User? u) =>
    u == null ? null : AppUser(id: u.id, email: u.email);

/// Supabase Auth 기반 구현. 링크 클릭 후 앱이 열리면 supabase_flutter가
/// 딥링크(PKCE 코드)를 교환해 세션을 만들고 [changes]로 알려준다.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._auth);
  final GoTrueClient _auth;

  @override
  AppUser? get currentUser => _toUser(_auth.currentSession?.user);

  @override
  Stream<AppUser?> get changes =>
      _auth.onAuthStateChange.map((s) => _toUser(s.session?.user));

  @override
  Future<void> sendMagicLink(String email) async {
    try {
      await _auth.signInWithOtp(
        email: email.trim(),
        shouldCreateUser: false,
        emailRedirectTo: AppConfig.authRedirectUrl,
      );
    } catch (e) {
      throw mapLoginError(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // 서버 호출이 실패해도 이 기기의 세션은 반드시 지운다.
      await _auth.signOut(scope: SignOutScope.local);
    }
  }
}

/// 로그인 링크 요청 오류 → 사용자용 [Failure].
Failure mapLoginError(Object e) {
  if (e is AuthRetryableFetchException) return const ConnectionFailure();
  if (e is AuthException) {
    final code = e.code ?? '';
    final status = e.statusCode ?? '';
    if (status == '429' || code.contains('rate_limit')) {
      return const ServerFailure('메일 발송 한도를 넘었어요. 잠시(약 1시간 이내) 후 다시 시도하세요.');
    }
    if (code == 'otp_disabled' ||
        code == 'signup_disabled' ||
        code == 'user_not_found' ||
        e.message.toLowerCase().contains('signups not allowed')) {
      return const InvalidRequestFailure('등록되지 않은 이메일이에요. 이메일 주소를 확인하세요.');
    }
    if (code == 'validation_failed' || code == 'email_address_invalid') {
      return const InvalidRequestFailure('이메일 주소 형식이 올바르지 않아요.');
    }
    return ServerFailure('로그인 링크를 보내지 못했어요. (${e.message})');
  }
  return mapSupabaseError(e);
}
