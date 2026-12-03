import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/network/api_client.dart';
import 'package:yt_summary/core/network/fake/fake_data_source.dart';
import 'package:yt_summary/core/network/local_api_data_source.dart';
import 'package:yt_summary/features/channels/data/repositories/channel_repository_impl.dart';
import 'package:yt_summary/features/feed/data/repositories/feed_repository_impl.dart';
import 'package:yt_summary/features/queue/data/repositories/queue_repository_impl.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/summary/data/repositories/summary_repository_impl.dart';

/// 요청을 기록하고 미리 정한 응답을 돌려주는 어댑터.
class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(String body, [int status = 200]) => ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

void main() {
  group('FakeDataSource + 리포지토리', () {
    late FakeDataSource fake;
    setUp(() => fake = FakeDataSource(latency: Duration.zero));

    test('피드는 최신순이고 next_cursor로 이어진다', () async {
      final repo = FeedRepositoryImpl(fake);
      final p1 = await repo.listSummaries(limit: 20);
      expect(p1.items, hasLength(20));
      expect(p1.nextCursor, isNotNull);
      final dates = p1.items.map((e) => e.createdAt).toList();
      expect([...dates]..sort((a, b) => b.compareTo(a)), dates);

      final p2 = await repo.listSummaries(limit: 20, cursor: p1.nextCursor);
      expect(p2.items, isNotEmpty);
      expect(p2.items.first.videoId, isNot(p1.items.last.videoId));
      expect(p2.nextCursor, isNull);
    });

    test('bookmarked / channel 필터', () async {
      final repo = FeedRepositoryImpl(fake);
      final marked = await repo.listSummaries(bookmarked: true);
      expect(marked.items, isNotEmpty);
      expect(marked.items.every((e) => e.isBookmarked), isTrue);

      final channels = await ChannelRepositoryImpl(fake).listChannels();
      final dev = channels.firstWhere((c) => c.title == '개발자의 시간');
      final byChannel = await repo.listSummaries(channelId: dev.id, limit: 50);
      expect(byChannel.items.length, dev.summaryCount);
    });

    test('상세 조회와 PATCH(읽음/북마크)', () async {
      final feed = FeedRepositoryImpl(fake);
      final summary = SummaryRepositoryImpl(fake);
      final first = (await feed.listSummaries()).items.first;
      expect(first.isRead, isFalse);

      final detail = await summary.getSummary(first.videoId);
      expect(detail.sections, isNotEmpty);

      final updated =
          await summary.updateSummary(first.videoId, isRead: true, isBookmarked: true);
      expect(updated.isRead, isTrue);
      expect(updated.isBookmarked, isTrue);

      final again = (await feed.listSummaries(bookmarked: true))
          .items
          .any((e) => e.videoId == first.videoId);
      expect(again, isTrue);
    });

    test('존재하지 않는 요약은 NotFoundFailure', () async {
      expect(SummaryRepositoryImpl(fake).getSummary('nope'),
          throwsA(isA<NotFoundFailure>()));
    });

    test('큐: 기본 조회는 done 제외, pending_count', () async {
      final repo = QueueRepositoryImpl(fake);
      final def = await repo.listQueue();
      expect(def.items.any((e) => e.status == QueueStatus.done), isFalse);
      expect(def.pendingCount, 2);

      final all = await repo.listQueue(statuses: QueueStatus.values.toSet());
      expect(all.items.map((e) => e.status).toSet(), QueueStatus.values.toSet());
    });

    test('큐: queued → already_queued → already_summarized', () async {
      final repo = QueueRepositoryImpl(fake);
      final r1 = await repo.enqueue(
          url: '보세요 https://youtu.be/abcDEF12345', kind: QueueKind.summarize);
      expect(r1.outcome, EnqueueOutcome.queued);
      expect(r1.item!.status, QueueStatus.pending);

      final r2 = await repo.enqueue(
          url: 'https://www.youtube.com/watch?v=abcDEF12345',
          kind: QueueKind.summarize);
      expect(r2.outcome, EnqueueOutcome.alreadyQueued);

      final r3 = await repo.enqueue(
          url: 'https://youtu.be/M7lc1UVf-VE', kind: QueueKind.summarize);
      expect(r3.outcome, EnqueueOutcome.alreadySummarized);
      expect(r3.videoId, isNotNull);
    });

    test('큐: 잘못된 URL / 채널 URL 요약은 InvalidRequestFailure', () async {
      final repo = QueueRepositoryImpl(fake);
      expect(repo.enqueue(url: '그냥 글', kind: QueueKind.summarize),
          throwsA(isA<InvalidRequestFailure>()));
      expect(
          repo.enqueue(
              url: 'https://www.youtube.com/@fireship', kind: QueueKind.summarize),
          throwsA(isA<InvalidRequestFailure>()));
      final ok = await repo.enqueue(
          url: 'https://www.youtube.com/@newchannel', kind: QueueKind.subscribe);
      expect(ok.outcome, EnqueueOutcome.queued);
    });

    test('큐: pending만 취소 가능 (그 외 409)', () async {
      final repo = QueueRepositoryImpl(fake);
      final all = await repo.listQueue(statuses: QueueStatus.values.toSet());
      final pending = all.items.firstWhere((e) => e.status == QueueStatus.pending);
      final done = all.items.firstWhere((e) => e.status == QueueStatus.done);
      await repo.cancel(pending.id);
      expect(repo.cancel(done.id), throwsA(isA<ConflictFailure>()));
      expect((await repo.listQueue()).pendingCount, 1);
    });

    test('채널: 활성 토글과 삭제', () async {
      final repo = ChannelRepositoryImpl(fake);
      final list = await repo.listChannels();
      final target = list.first;
      final off = await repo.setActive(target.id, false);
      expect(off.isActive, isFalse);
      await repo.deleteChannel(target.id);
      expect((await repo.listChannels()).any((c) => c.id == target.id), isFalse);
    });

    test('연결 실패 시뮬레이션', () async {
      fake.simulateConnectionFailure = true;
      expect(FeedRepositoryImpl(fake).listSummaries(),
          throwsA(isA<ConnectionFailure>()));
    });
  });

  group('LocalApiDataSource (HTTP 스텁)', () {
    Dio dioWith(_StubAdapter a) {
      final dio = buildDio(baseUrl: 'localhost:8787/', token: ' secret ');
      dio.httpClientAdapter = a;
      return dio;
    }

    test('주소 정규화와 Bearer 헤더, 쿼리 파라미터', () async {
      final a = _StubAdapter((o) => _json('{"items": [], "next_cursor": null}'));
      final ds = LocalApiDataSource(dioWith(a));
      await ds.listSummaries(limit: 5, cursor: 'c1', channelId: 'ch', bookmarked: true);
      final r = a.requests.single;
      expect(r.uri.toString(),
          'http://localhost:8787/summaries?limit=5&cursor=c1&channel_id=ch&bookmarked=true');
      expect(r.headers['Authorization'], 'Bearer secret');
    });

    test('PATCH 본문에는 지정한 필드만 포함', () async {
      final a = _StubAdapter((o) => _json(
          '{"video_id":"v","youtube_video_id":"y","title":"t","created_at":"2026-12-03T07:40:00.000Z"}'));
      final ds = LocalApiDataSource(dioWith(a));
      await ds.patchSummary('v', isRead: true);
      expect(a.requests.single.method, 'PATCH');
      expect(a.requests.single.data, {'is_read': true});
    });

    test('POST /queue / DELETE /queue/{id}', () async {
      final a = _StubAdapter((o) => o.method == 'DELETE'
          ? ResponseBody.fromString('', 204)
          : _json('{"result":"queued","item":null,"video_id":null}', 201));
      final ds = LocalApiDataSource(dioWith(a));
      final r = await ds.enqueue(url: 'https://youtu.be/x', kind: 'subscribe');
      expect(r.result, 'queued');
      expect(a.requests.last.data, {'url': 'https://youtu.be/x', 'kind': 'subscribe'});
      await ds.cancel('q1');
      expect(a.requests.last.path, '/queue/q1');
    });

    test('GET /queue status 쿼리', () async {
      final a = _StubAdapter((o) => _json('{"items": [], "pending_count": 0}'));
      final ds = LocalApiDataSource(dioWith(a));
      await ds.listQueue(statuses: {'pending', 'done'});
      expect(a.requests.single.queryParameters['status'], 'pending,done');
    });

    test('오류 응답 매핑 (401/409/422/500)', () async {
      Future<Object?> run(int status) async {
        final a = _StubAdapter((o) => _json(
            '{"error":{"code":"x","message":"서버 메시지 $status"}}', status));
        try {
          await LocalApiDataSource(dioWith(a)).cancel('q');
        } catch (e) {
          return e;
        }
        return null;
      }

      expect(await run(401), isA<UnauthorizedFailure>());
      expect(await run(409), isA<ConflictFailure>());
      final f = await run(422);
      expect(f, isA<InvalidRequestFailure>());
      expect((f as Failure).message, '서버 메시지 422');
      expect(await run(500), isA<ServerFailure>());
    });

    test('연결 오류는 ConnectionFailure (안내 문구 포함)', () async {
      final a = _StubAdapter((o) => throw DioException.connectionError(
          requestOptions: o, reason: 'refused'));
      try {
        await LocalApiDataSource(dioWith(a)).listChannels();
        fail('예외가 발생해야 함');
      } catch (e) {
        expect(e, isA<ConnectionFailure>());
        expect((e as Failure).message, contains('같은 Wi-Fi'));
      }
    });
  });
}
