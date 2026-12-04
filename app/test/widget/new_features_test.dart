import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/features/feed/presentation/widgets/summary_card.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('하단 탭에 채널 탭이 있고, 설정에는 채널 관리가 없다', (tester) async {
    await pumpApp(tester);
    expect(find.text('채널'), findsOneWidget);
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(find.text('채널 관리'), findsNothing);

    await tester.tap(find.text('채널'));
    await tester.pumpAndSettle();
    expect(find.text('구독 채널과 자동 수집 설정'), findsOneWidget);
    expect(find.text('개발자의 시간'), findsOneWidget);
    expect(find.text('수집 중지'), findsOneWidget); // 비활성 채널
  });

  testWidgets('채널 상세: 일반/라이브 탭, 라이브 포함 토글, 이름 변경', (tester) async {
    final fake = newFake();
    await pumpApp(tester, location: '/channels', backend: fake);
    await tester.tap(find.text('테크 인사이트'));
    await tester.pumpAndSettle();

    // 내부 탭: 일반 영상 목록에는 라이브가 없고, 라이브 탭에는 라이브만
    expect(find.textContaining('일반 영상'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);
    await tester.tap(find.widgetWithText(Tab, '라이브 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('AI 에이전트 총정리'), findsOneWidget);
    expect(find.text('LIVE'), findsWidgets);

    // 라이브 포함 토글 → 서버(가짜) 반영
    final liveSwitch = find.descendant(
        of: find.byKey(const ValueKey('toggle-live')),
        matching: find.byType(Switch));
    expect(tester.widget<Switch>(liveSwitch).value, isFalse);
    await tester.tap(liveSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(liveSwitch).value, isTrue);
    final saved = (await fake.listChannels())
        .firstWhere((c) => c.title == '테크 인사이트');
    expect(saved.includeLive, isTrue);

    // 이름 변경
    await tester.tap(find.byKey(const ValueKey('channel-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이름 변경'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('rename-field')), '테크 채널');
    await tester.tap(find.byKey(const ValueKey('rename-save')));
    await tester.pumpAndSettle();
    expect(find.text('테크 채널'), findsWidgets);
    expect(find.textContaining('원래 이름 테크 인사이트'), findsOneWidget);
  });

  testWidgets('정렬을 업로드 순으로 바꾸면 순서가 바뀐다', (tester) async {
    await pumpApp(tester);
    String firstTitle() {
      final card = tester.widget<SummaryCard>(find.byType(SummaryCard).first);
      return card.item.title;
    }

    expect(firstTitle(), isNot(contains('금리 인하 사이클')));
    expect(find.byKey(const ValueKey('card-dates')), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('업로드 순 최신'));
    await tester.pumpAndSettle();
    expect(firstTitle(), contains('금리 인하 사이클'));
    expect(find.text('업로드 순'), findsOneWidget);
  });

  testWidgets('카드를 밀어 삭제하면 목록과 서버에서 사라진다', (tester) async {
    final fake = newFake();
    await pumpApp(tester, backend: fake);
    final card = find.byType(SummaryCard).first;
    final title = tester.widget<SummaryCard>(card).item.title;
    await tester.drag(card, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('요약을 삭제할까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    final left = await fake.listSummaries(limit: 50);
    expect(left.items.any((e) => e.title == title), isFalse);
  });

  testWidgets('상세 메뉴에서 요약을 삭제하면 뒤로 돌아간다', (tester) async {
    final fake = newFake();
    await pumpApp(tester, backend: fake);
    await tester.tap(find.textContaining('Rust로 백엔드를').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('summary-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('요약 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rust로 백엔드를'), findsNothing);
    expect(find.text('피드'), findsWidgets);
  });
}
