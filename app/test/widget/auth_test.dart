import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/features/auth/data/fake_auth_repository.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('로그아웃 상태면 로그인 화면으로 가고, 링크 발송 후 안내를 보여준다', (tester) async {
    final auth = FakeAuthRepository(signedIn: false);
    await pumpApp(tester, auth: auth);
    expect(find.text('로그인 링크 보내기'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'me@example.com');
    await tester.pump();
    await tester.tap(find.text('로그인 링크 보내기'));
    await tester.pumpAndSettle();

    expect(auth.sentTo, ['me@example.com']);
    expect(find.text('메일함에서 로그인 링크를 누르세요'), findsOneWidget);

    // 메일 링크를 눌러 세션이 생기면 피드로 이동한다.
    auth.simulateSignIn();
    await tester.pumpAndSettle();
    expect(find.text('로그인 링크 보내기'), findsNothing);
    expect(find.text('피드'), findsWidgets);
  });

  testWidgets('발송 실패 시 오류 문구를 보여준다', (tester) async {
    final auth = FakeAuthRepository(signedIn: false)
      ..sendError = const InvalidRequestFailure('등록되지 않은 이메일이에요.');
    await pumpApp(tester, auth: auth);
    await tester.enterText(find.byType(TextField), 'x@example.com');
    await tester.pump();
    await tester.tap(find.text('로그인 링크 보내기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login_error')), findsOneWidget);
    expect(find.text('등록되지 않은 이메일이에요.'), findsOneWidget);
  });

  testWidgets('설정: 계정 이메일, intake 주소, 로그아웃', (tester) async {
    final auth = FakeAuthRepository();
    await pumpApp(tester, location: '/settings', auth: auth);
    expect(find.text('demo@example.com'), findsOneWidget);
    expect(find.byKey(const Key('intake_url')), findsOneWidget);
    expect(find.textContaining('ytsum intake-token --copy'), findsOneWidget);

    await tester.tap(find.text('로그아웃').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('로그아웃').last);
    await tester.pumpAndSettle();
    expect(find.text('로그인 링크 보내기'), findsOneWidget);
  });
}
