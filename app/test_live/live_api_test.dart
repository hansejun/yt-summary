// 실제 `ytsum serve`(127.0.0.1:8787)에 대한 라이브 통합 테스트.
// 일반 `flutter test`(test/)에는 포함되지 않는다.
// 실행: cd app && flutter test test_live/live_api_test.dart
// 주의: TestWidgetsFlutterBinding을 쓰지 않으므로 dart:io HttpClient가 실제 소켓을 쓴다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/network/api_client.dart';
import 'package:yt_summary/core/network/local_api_data_source.dart';
import 'package:yt_summary/features/channels/data/repositories/channel_repository_impl.dart';
import 'package:yt_summary/features/feed/data/repositories/feed_repository_impl.dart';
import 'package:yt_summary/features/queue/data/repositories/queue_repository_impl.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/settings/data/repositories/connection_tester_impl.dart';
import 'package:yt_summary/features/summary/data/repositories/summary_repository_impl.dart';

const baseUrl = 'http://127.0.0.1:8787';
const shareText = '공유 https://www.youtube.com/live/XEzRZ35urlk?si=abc';

/// 토큰은 런타임에 설정 파일에서 읽는다 (하드코딩/출력 금지).
String readToken() {
  final f = File('${Platform.environment['HOME']}/.ytsum/config.json');
  return (jsonDecode(f.readAsStringSync()) as Map)['api_token'] as String;
}

void main() {
  late LocalApiDataSource backend;
  late FeedRepositoryImpl feed;
  late SummaryRepositoryImpl summary;
  late QueueRepositoryImpl queue;
  late ChannelRepositoryImpl channels;
  late String token;

  setUpAll(() {
    token = readToken();
    backend = LocalApiDataSource(buildDio(baseUrl: baseUrl, token: token));
    feed = FeedRepositoryImpl(backend);
    summary = SummaryRepositoryImpl(backend);
    queue = QueueRepositoryImpl(backend);
    channels = ChannelRepositoryImpl(backend);
  });

  test('health (인증 불필요)', () async {
    final r = await buildDio(baseUrl: baseUrl).get('/health');
    expect(r.data['status'], 'ok');
    expect(r.data['version'], isNotEmpty);
  });

  test('연결 테스터: 올바른 토큰 성공 / 잘못된 토큰 실패', () async {
    final ok = await const ConnectionTesterImpl()
        .test(baseUrl: baseUrl, token: token);
    expect(ok.ok, isTrue, reason: ok.message);
    final bad = await const ConnectionTesterImpl()
        .test(baseUrl: baseUrl, token: 'wrong-token');
    expect(bad.ok, isFalse);
    expect(bad.message, contains('토큰'));
  });

  test('요약 목록: 비어있지 않고 라이브 아카이브 포함', () async {
    final page = await feed.listSummaries(limit: 50);
    expect(page.items, isNotEmpty);
    expect(page.items.any((e) => e.isLiveArchive), isTrue);
  });

  test('페이지네이션: limit=1 + next cursor', () async {
    final p1 = await feed.listSummaries(limit: 1);
    expect(p1.items, hasLength(1));
    expect(p1.nextCursor, isNotNull);
    final p2 = await feed.listSummaries(limit: 1, cursor: p1.nextCursor);
    expect(p2.items, hasLength(1));
    expect(p2.items.first.videoId, isNot(p1.items.first.videoId));
  });

  test('상세 조회 + 북마크 on/off 후 원복', () async {
    final first = (await feed.listSummaries(limit: 1)).items.first;
    final detail = await summary.getSummary(first.videoId);
    expect(detail.sections, isNotEmpty);
    expect(detail.videoId, first.videoId);

    final original = detail.isBookmarked;
    try {
      final on = await summary.updateSummary(first.videoId, isBookmarked: true);
      expect(on.isBookmarked, isTrue);
      final off =
          await summary.updateSummary(first.videoId, isBookmarked: false);
      expect(off.isBookmarked, isFalse);
    } finally {
      final restored =
          await summary.updateSummary(first.videoId, isBookmarked: original);
      expect(restored.isBookmarked, original);
    }
  });

  test('채널 목록에 3Blue1Brown 포함', () async {
    final list = await channels.listChannels();
    expect(list.any((c) => c.title.contains('3Blue1Brown')), isTrue);
  });

  test('큐 목록 조회', () async {
    final q = await queue.listQueue();
    expect(q.pendingCount, greaterThanOrEqualTo(0));
  });

  test('큐 등록: 공유 텍스트 → queued/already_queued, 재등록 → already_queued',
      () async {
    final r1 = await queue.enqueue(url: shareText, kind: QueueKind.summarize);
    // ignore: avoid_print
    print('1차 결과: ${r1.outcome} id=${r1.item?.id} '
        'yt=${r1.item?.youtubeVideoId} status=${r1.item?.status}');
    expect(
        r1.outcome,
        anyOf(EnqueueOutcome.queued, EnqueueOutcome.alreadyQueued));
    expect(r1.item?.youtubeVideoId, 'XEzRZ35urlk');

    final r2 = await queue.enqueue(url: shareText, kind: QueueKind.summarize);
    // ignore: avoid_print
    print('2차 결과: ${r2.outcome} id=${r2.item?.id}');
    expect(r2.outcome, EnqueueOutcome.alreadyQueued);
    // 의도적으로 삭제하지 않는다 (코디네이터가 ytsum sync로 처리).
  });

  test('채널 URL + summarize → 422 InvalidRequestFailure(한국어 메시지)', () async {
    await expectLater(
      queue.enqueue(
          url: 'https://www.youtube.com/@3blue1brown', kind: QueueKind.summarize),
      throwsA(isA<InvalidRequestFailure>()
          .having((f) => f.message, 'message', contains('영상 URL이 아닙니다'))),
    );
  });

  test('잘못된 토큰 → UnauthorizedFailure', () async {
    final bad = LocalApiDataSource(buildDio(baseUrl: baseUrl, token: 'nope'));
    await expectLater(bad.listQueue(), throwsA(isA<UnauthorizedFailure>()));
  });

  test('죽은 포트 → ConnectionFailure', () async {
    final dead =
        LocalApiDataSource(buildDio(baseUrl: 'http://127.0.0.1:9', token: token));
    await expectLater(dead.listQueue(), throwsA(isA<ConnectionFailure>()));
  });
}
