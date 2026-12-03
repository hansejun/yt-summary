import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/network/fake/fake_data_source.dart';
import 'package:yt_summary/features/channels/data/repositories/channel_repository_impl.dart';
import 'package:yt_summary/features/feed/data/repositories/feed_repository_impl.dart';
import 'package:yt_summary/features/queue/data/repositories/queue_repository_impl.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/summary/data/repositories/summary_repository_impl.dart';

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

      final updated = await summary.updateSummary(first.videoId,
          isRead: true, isBookmarked: true);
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
      expect(
          all.items.map((e) => e.status).toSet(), QueueStatus.values.toSet());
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
              url: 'https://www.youtube.com/@fireship',
              kind: QueueKind.summarize),
          throwsA(isA<InvalidRequestFailure>()));
      final ok = await repo.enqueue(
          url: 'https://www.youtube.com/@newchannel',
          kind: QueueKind.subscribe);
      expect(ok.outcome, EnqueueOutcome.queued);
    });

    test('큐: pending만 취소 가능 (그 외 409)', () async {
      final repo = QueueRepositoryImpl(fake);
      final all = await repo.listQueue(statuses: QueueStatus.values.toSet());
      final pending =
          all.items.firstWhere((e) => e.status == QueueStatus.pending);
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
      expect(
          (await repo.listChannels()).any((c) => c.id == target.id), isFalse);
    });

    test('연결 실패 시뮬레이션', () async {
      fake.simulateConnectionFailure = true;
      expect(FeedRepositoryImpl(fake).listSummaries(),
          throwsA(isA<ConnectionFailure>()));
    });
  });
}
