import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('채널 탭 검색 → 영상만 골라서 추가하면 "추가됨"', (tester) async {
    final fake = newFake();
    await pumpApp(tester, location: '/channels', backend: fake);
    await tester.tap(find.byKey(const ValueKey('channels-search')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const ValueKey('channel-search-field')), '노마드');
    await tester.tap(find.byKey(const ValueKey('channel-search-submit')));
    await tester.pumpAndSettle();
    expect(find.text('노마드 코더'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-UCUpJs89fSBXNolQGOYKn0YQ')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-manual')));
    await tester.pumpAndSettle();
    expect(find.text('추가됨'), findsOneWidget);
    expect(find.textContaining('원하는 영상을 골라'), findsOneWidget);
    final ch = (await fake.listChannels())
        .firstWhere((c) => c.youtubeChannelId == 'UCUpJs89fSBXNolQGOYKn0YQ');
    expect(ch.isActive, isFalse);
  });

  testWidgets('등록된 채널 검색 결과는 "자동 수집" 표시', (tester) async {
    await pumpApp(tester, location: '/channels/search');
    await tester.enterText(
        find.byKey(const ValueKey('channel-search-field')), '테크');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('자동 수집'), findsOneWidget);
  });

  testWidgets('미등록 채널 영상 요약 → 대기 중, 채널은 추가되지 않는다', (tester) async {
    final fake = newFake();
    await pumpApp(tester,
        location: '/yt/UCYO_jab_esuFRV4b17AJtAw?title=3Blue1Brown',
        backend: fake);
    expect(find.text('3Blue1Brown'), findsWidgets);
    expect(find.textContaining('추가하지 않은 채널'), findsOneWidget);
    expect(find.text('가짜 영상 1'), findsOneWidget);
    expect(find.text('건너뜀'), findsOneWidget); // 3번째 영상
    expect(find.text('다시 요약'), findsOneWidget);

    const id = 'fYO_jv00000'; // 가짜 카탈로그 첫 영상
    await tester.tap(find.byKey(const ValueKey('yt-queue-$id')));
    await tester.pumpAndSettle();
    expect(find.text('대기 중'), findsOneWidget);
    expect(find.byKey(const ValueKey('yt-queue-$id')), findsNothing);
    // 영상만 예약했으므로 상단은 그대로 "추가하지 않은 채널" + 추가 버튼
    expect(find.textContaining('추가하지 않은 채널'), findsOneWidget);
    expect(find.byKey(const ValueKey('yt-add-channel')), findsOneWidget);
    expect(find.byKey(const ValueKey('yt-open-channel')), findsNothing);

    final channels = await fake.listChannels();
    expect(channels.any((c) => c.youtubeChannelId == 'UCYO_jab_esuFRV4b17AJtAw'),
        isFalse);
    final q = await fake.listQueue();
    expect(q.items.any((e) => e.youtubeVideoId == id), isTrue);
  });

  testWidgets('회원 전용 영상은 같은 목록에 배지로 표시되고 예약할 수 있다', (tester) async {
    final fake = newFake();
    await pumpApp(tester, location: '/yt/UCYO_jab_esuFRV4b17AJtAw', backend: fake);
    const id = 'fYO_jv00004'; // 회원 전용 일반 영상
    expect(find.text('가짜 영상 5'), findsOneWidget);
    expect(find.byKey(const ValueKey('yt-members-$id')), findsOneWidget);
    expect(find.text('회원 전용'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('yt-queue-$id')));
    await tester.pumpAndSettle();
    final q = await fake.listQueue();
    expect(q.items.any((e) => e.youtubeVideoId == id), isTrue);

    await tester.tap(find.widgetWithText(Tab, '라이브'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('yt-members-fYO_jv00011')), findsOneWidget);
  });

  testWidgets('더 보기·라이브 탭', (tester) async {
    await pumpApp(tester, location: '/yt/UCYO_jab_esuFRV4b17AJtAw');
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('yt-load-more')), 300,
        scrollable: verticalScrollable());
    await tester.tap(find.byKey(const ValueKey('yt-load-more')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('가짜 영상 10'), 300,
        scrollable: verticalScrollable());
    expect(find.text('가짜 영상 10'), findsOneWidget);
    expect(find.byKey(const ValueKey('yt-load-more')), findsNothing);

    await tester.tap(find.widgetWithText(Tab, '라이브'));
    await tester.pumpAndSettle();
    expect(find.text('가짜 라이브 1'), findsOneWidget);
    expect(find.text('라이브 진행 전·중'), findsOneWidget);
  });

  testWidgets('등록 채널: 요약된 영상은 요약 보기, 설정 버튼으로 채널 상세', (tester) async {
    await pumpApp(tester, location: '/channels');
    await tester.tap(find.text('테크 인사이트'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('channel-browse-youtube')));
    await tester.pumpAndSettle();
    expect(find.text('자동 수집 중'), findsOneWidget);
    final open = find.byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('yt-open-'));
    expect(open, findsWidgets);
    await tester.tap(open.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('yt-tabs')), findsNothing); // 요약 상세로 이동
  });
}
