import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/features/feed/presentation/feed_providers.dart';
import 'package:yt_summary/features/summary/domain/entities/summary.dart';
import 'package:yt_summary/app/di.dart';

import '../support/test_app.dart';

Future<SummaryListItem> _find(dynamic container, String titlePart) async {
  final repo = container.read(feedRepositoryProvider);
  final page = await repo.listSummaries(limit: 50);
  return (page.items as List<SummaryListItem>)
      .firstWhere((e) => e.title.contains(titlePart));
}

/// 목록을 스크롤해 카드를 찾아 연다.
Future<void> openCard(WidgetTester tester, String titlePart) async {
  final target = find.textContaining(titlePart);
  await tester.scrollUntilVisible(target, 300,
      scrollable: verticalScrollable());
  await tester.tap(target.first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('상세: TL;DR, 핵심 포인트, 섹션, 보충됨 배지, 키워드, 출처', (tester) async {
    final container = await pumpApp(tester);
    final item = await _find(container, 'Rust로 백엔드를');

    await tester.tap(find.textContaining('Rust로 백엔드를').first);
    await tester.pumpAndSettle();

    expect(find.text('TL;DR'), findsOneWidget);
    expect(find.textContaining('레거시 Node 서비스를 Rust로 이전한 팀'), findsOneWidget);
    expect(find.text('핵심 포인트'), findsOneWidget);
    expect(find.textContaining('p99 지연 시간이'), findsOneWidget);
    final scrollable = verticalScrollable();
    // 업로드 날짜·읽는 시간 표시
    expect(find.byKey(const ValueKey('detail-uploaded')), findsOneWidget);
    expect(find.textContaining('분 읽기'), findsOneWidget);
    // 목차(섹션 3개 이상)에서 섹션으로 이동
    await tester.scrollUntilVisible(find.byKey(const ValueKey('toc')), 300,
        scrollable: scrollable);
    expect(find.text('이전을 결정한 이유'), findsWidgets);
    // 마크다운 본문이 렌더링된다 (굵게 표시된 텍스트 포함)
    await tester.scrollUntilVisible(
        find.textContaining('GC 지연', findRichText: true), 300,
        scrollable: scrollable);
    expect(find.textContaining('GC 지연', findRichText: true), findsOneWidget);
    // 보충된 섹션 배지
    await tester.scrollUntilVisible(find.text('🔎 보충됨'), 300,
        scrollable: scrollable);
    expect(find.text('🔎 보충됨'), findsOneWidget);
    // 스크롤해서 키워드/출처 확인
    await tester.scrollUntilVisible(find.text('출처'), 400,
        scrollable: scrollable);
    expect(find.text('#Rust'), findsOneWidget);
    expect(find.text('Tokio 공식 튜토리얼'), findsOneWidget);
    expect(find.text('YouTube에서 보기'), findsOneWidget);
    expect(item.isBookmarked, isTrue);
  });

  testWidgets('상세를 열면 읽음 처리된다', (tester) async {
    final container = await pumpApp(tester);
    final item = await _find(container, '이번 주 AI 뉴스 브리핑');
    expect(item.isRead, isFalse);

    await openCard(tester, '이번 주 AI 뉴스 브리핑');

    final after = await _find(container, '이번 주 AI 뉴스 브리핑');
    expect(after.isRead, isTrue);
    expect(container.read(summaryFlagsProvider)[item.videoId]?.isRead, isTrue);
  });

  testWidgets('북마크 토글은 서버(가짜)에 반영된다', (tester) async {
    final container = await pumpApp(tester);
    await openCard(tester, '이번 주 AI 뉴스 브리핑');

    expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);
    await tester.tap(find.byTooltip('북마크'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

    final item = await _find(container, '이번 주 AI 뉴스 브리핑');
    expect(item.isBookmarked, isTrue);
  });

  testWidgets('섹션이 많은 라이브 아카이브는 일부만 펼쳐지고 모두 펼치기가 동작한다', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.textContaining('AI 에이전트 총정리').first);
    await tester.pumpAndSettle();

    expect(find.text('LIVE 다시보기'), findsOneWidget);
    final scrollable = verticalScrollable();
    await tester.scrollUntilVisible(find.text('세부 내용 · 13'), 300,
        scrollable: scrollable);
    expect(find.text('세부 내용 · 13'), findsOneWidget);
    // 처음 두 섹션 본문만 펼쳐져 있다.
    await tester.scrollUntilVisible(
        find.textContaining('도구를 부르는 정확도', findRichText: true), 300,
        scrollable: scrollable);
    expect(
        find.textContaining('도구를 부르는 정확도', findRichText: true), findsOneWidget);

    await tester.scrollUntilVisible(find.text('모두 펼치기'), -300,
        scrollable: scrollable);
    await tester.tap(find.text('모두 펼치기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.textContaining('다음 라이브에서는', findRichText: true), 600,
        scrollable: scrollable);
    expect(
        find.textContaining('다음 라이브에서는', findRichText: true), findsOneWidget);
  });
}
