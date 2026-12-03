import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/app/di.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';

import '../support/test_app.dart';

void main() {
  testWidgets('대기열: pending_count 헤더와 상태 칩', (tester) async {
    await pumpApp(tester, location: '/queue');

    expect(find.text('다음 ytsum sync 때 2개 처리 예정'), findsOneWidget);
    expect(find.text('대기'), findsNWidgets(2));
    expect(find.text('처리 중'), findsOneWidget);
    expect(find.text('완료'), findsOneWidget);
    expect(find.text('실패'), findsOneWidget);
    expect(find.textContaining('자막을 가져올 수 없습니다'), findsOneWidget);
    expect(find.text('채널 구독'), findsOneWidget);
  });

  testWidgets('대기 항목을 스와이프하면 확인 후 취소(DELETE)된다', (tester) async {
    final container = await pumpApp(tester, location: '/queue');
    final target = find.textContaining('개발자 커리어 Q&A');
    expect(target, findsOneWidget);

    await tester.drag(target, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('예약을 취소할까요?'), findsOneWidget);
    await tester.tap(find.text('예약 취소').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('개발자 커리어 Q&A'), findsNothing);
    expect(find.text('다음 ytsum sync 때 1개 처리 예정'), findsOneWidget);
    final remote = await container
        .read(queueRepositoryProvider)
        .listQueue(statuses: {QueueStatus.pending});
    expect(remote.pendingCount, 1);
  });

  testWidgets('스와이프 후 "유지"를 누르면 항목이 남는다', (tester) async {
    await pumpApp(tester, location: '/queue');
    await tester.drag(
        find.textContaining('개발자 커리어 Q&A'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('유지'));
    await tester.pumpAndSettle();
    expect(find.textContaining('개발자 커리어 Q&A'), findsOneWidget);
    expect(find.text('다음 ytsum sync 때 2개 처리 예정'), findsOneWidget);
  });

  testWidgets('완료 항목을 탭하면 요약 상세로 이동한다', (tester) async {
    await pumpApp(tester, location: '/queue');
    await tester.tap(find.textContaining('Rust로 백엔드를'));
    await tester.pumpAndSettle();
    expect(find.text('TL;DR'), findsOneWidget);
    expect(find.text('YouTube에서 보기'), findsOneWidget);
  });

  testWidgets('+ 로 URL을 예약하고 결과 메시지를 보여준다', (tester) async {
    await pumpApp(tester, location: '/queue');

    Future<void> submit(String url) async {
      await tester.tap(find.byTooltip('링크로 예약 추가'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), url);
      await tester.tap(find.text('예약하기'));
      await tester.pumpAndSettle();
    }

    await submit('https://youtu.be/abcDEF12345');
    expect(find.text('예약됨 · 다음 sync 때 요약됩니다'), findsOneWidget);
    expect(find.text('다음 ytsum sync 때 3개 처리 예정'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await submit('https://youtu.be/abcDEF12345');
    expect(find.text('이미 예약된 항목이에요'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await submit('https://youtu.be/M7lc1UVf-VE');
    expect(find.text('이미 요약된 영상이에요'), findsOneWidget);
  });

  testWidgets('잘못된 URL은 시트에 서버 오류 메시지를 표시한다', (tester) async {
    await pumpApp(tester, location: '/queue');
    await tester.tap(find.byTooltip('링크로 예약 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '유튜브 아님');
    await tester.tap(find.text('예약하기'));
    await tester.pumpAndSettle();
    expect(find.text('YouTube URL을 찾을 수 없습니다'), findsOneWidget);
    // 시트는 열려 있다
    expect(find.text('요약 예약'), findsOneWidget);
  });
}
