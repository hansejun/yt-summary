import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/network/fake/fake_data_source.dart';
import 'package:yt_summary/features/feed/presentation/widgets/summary_card.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('피드가 가짜 데이터로 카드를 렌더링한다', (tester) async {
    await pumpApp(tester);

    expect(find.text('피드'), findsWidgets);
    expect(find.byType(SummaryCard), findsWidgets);
    expect(find.textContaining('AI 에이전트 총정리'), findsOneWidget);
    expect(find.text('LIVE'), findsWidgets); // 라이브 배지
    expect(find.text('3:01:00'), findsOneWidget); // 길이
    expect(find.byKey(const ValueKey('unread-dot')), findsWidgets); // 읽지 않음 점
    // 채널 필터 칩
    expect(find.text('전체'), findsOneWidget);
    expect(find.text('개발자의 시간'), findsWidgets);
  });

  testWidgets('채널 칩을 누르면 해당 채널 요약만 보인다', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(AnimatedContainer, '개발자의 시간'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Rust로 백엔드를'), findsOneWidget);
    expect(find.textContaining('금리 인하 사이클'), findsNothing);
    expect(find.textContaining('AI 에이전트 총정리'), findsNothing);
  });

  testWidgets('끝까지 스크롤하면 다음 페이지를 불러온다', (tester) async {
    await pumpApp(tester);
    // 초기 20개, 총 22개 → 끝까지 스크롤하면 추가 페이지가 이어 붙는다.
    final last = find.textContaining('배당주 포트폴리오 점검 #14');
    expect(last, findsNothing);
    await tester.scrollUntilVisible(last, 400,
        scrollable: verticalScrollable(), maxScrolls: 80);
    expect(last, findsOneWidget);
  });

  testWidgets('연결 실패 시 안내 문구와 다시 시도 버튼을 보여준다', (tester) async {
    final fake = FakeDataSource(latency: Duration.zero)
      ..simulateConnectionFailure = true;
    await pumpApp(tester, backend: fake);

    expect(find.text('Mac의 ytsum serve에 연결할 수 없습니다 (같은 Wi-Fi인지 확인)'),
        findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);

    fake.simulateConnectionFailure = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.byType(SummaryCard), findsWidgets);
  });

  testWidgets('북마크 탭은 북마크한 요약만 보여준다', (tester) async {
    await pumpApp(tester, location: '/bookmarks');
    expect(find.textContaining('Rust로 백엔드를'), findsOneWidget);
    expect(find.textContaining('SQLite 내부 구조'), findsOneWidget);
    expect(find.textContaining('AI 에이전트 총정리'), findsNothing);
  });
}
