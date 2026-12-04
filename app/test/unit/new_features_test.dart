import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/network/fake/fake_data_source.dart';
import 'package:yt_summary/core/network/supabase/feed_cursor.dart';
import 'package:yt_summary/core/network/supabase/supabase_data_source.dart';
import 'package:yt_summary/core/utils/formatters.dart';
import 'package:yt_summary/features/channels/data/models/channel_dto.dart';
import 'package:yt_summary/features/channels/data/repositories/channel_repository_impl.dart';
import 'package:yt_summary/features/feed/data/repositories/feed_repository_impl.dart';
import 'package:yt_summary/features/summary/data/repositories/summary_repository_impl.dart';
import 'package:yt_summary/features/summary/domain/entities/summary.dart';

void main() {
  group('정렬 커서', () {
    test('업로드순 커서는 정렬 컬럼을 담고 필터에 쓴다', () {
      const c = FeedCursor(
          createdAt: '2026-11-01T00:00:00+00:00',
          videoId: 'v1',
          column: FeedCursor.uploadedColumn);
      final back = FeedCursor.tryDecode(c.encode())!;
      expect(back.column, FeedCursor.uploadedColumn);
      expect(back.toOrFilter(), startsWith('uploaded_sort_at.lt.'));
    });

    test('컬럼 없는 옛 커서는 요약순', () {
      const c = FeedCursor(createdAt: '2026', videoId: 'v');
      expect(FeedCursor.tryDecode(c.encode())!.column, 'created_at');
    });

    test('알 수 없는 정렬 컬럼은 거부', () {
      const c = FeedCursor(createdAt: '2026', videoId: 'v', column: 'title');
      expect(FeedCursor.tryDecode(c.encode()), isNull);
    });

    test('업로드순 페이지의 다음 커서는 uploaded_sort_at 값', () {
      Map<String, dynamic> row(String id, String up) => {
            'video_id': id,
            'youtube_video_id': 'yt$id',
            'title': 't',
            'created_at': '2026-12-01T00:00:00+00:00',
            'uploaded_sort_at': up,
          };
      final page = mapSummaryPage(
          [row('a', '2026-11-03'), row('b', '2026-11-02'), row('c', '2026-11-01')],
          2,
          column: FeedCursor.uploadedColumn);
      final cur = FeedCursor.tryDecode(page.nextCursor)!;
      expect(cur.createdAt, '2026-11-02');
      expect(cur.column, FeedCursor.uploadedColumn);
      expect(sortColumn(SummarySort.uploaded), 'uploaded_sort_at');
      expect(sortColumn(SummarySort.summarized), 'created_at');
    });
  });

  group('채널 수정 값', () {
    test('별칭은 다듬고, 빈 값이면 null(원래 이름)', () {
      expect(channelPatch(customTitle: '  새 이름 '), {'custom_title': '새 이름'});
      expect(channelPatch(customTitle: '   '), {'custom_title': null});
      expect(channelPatch(isActive: false, includeLive: true),
          {'is_active': false, 'include_live': true});
      expect(channelPatch(), isEmpty);
    });

    test('80자 넘는 별칭은 거부', () {
      expect(() => channelPatch(customTitle: '가' * 81),
          throwsA(isA<InvalidRequestFailure>()));
    });

    test('channel_list 행의 별칭·라이브 필드 파싱', () {
      final ch = ChannelDto.fromJson({
        'id': 'c1',
        'youtube_channel_id': 'UC1',
        'title': '내 별칭',
        'original_title': '원래 이름',
        'custom_title': '내 별칭',
        'include_live': true,
        'is_active': true,
        'summary_count': 5,
        'live_summary_count': 2,
      }).toEntity();
      expect(ch.title, '내 별칭');
      expect(ch.originalTitle, '원래 이름');
      expect(ch.hasCustomTitle, isTrue);
      expect(ch.includeLive, isTrue);
      expect(ch.videoSummaryCount, 3);
      expect(ch.copyWith(clearCustomTitle: true).title, '원래 이름');
    });
  });

  group('가짜 백엔드', () {
    late FakeDataSource fake;
    setUp(() => fake = FakeDataSource(latency: Duration.zero));

    test('업로드순 정렬은 요약순과 다르다', () async {
      final feed = FeedRepositoryImpl(fake);
      final bySummary = await feed.listSummaries(limit: 50);
      final byUpload =
          await feed.listSummaries(limit: 50, sort: SummarySort.uploaded);
      expect(byUpload.items.first.title, contains('금리 인하 사이클'));
      expect(bySummary.items.first.title, isNot(contains('금리 인하 사이클')));
      // 업로드일 내림차순
      final dates = byUpload.items.map((e) => e.publishedAt!).toList();
      for (var i = 1; i < dates.length; i++) {
        expect(dates[i - 1].isBefore(dates[i]), isFalse);
      }
    });

    test('라이브 필터', () async {
      final feed = FeedRepositoryImpl(fake);
      final live = await feed.listSummaries(limit: 50, live: true);
      final normal = await feed.listSummaries(limit: 50, live: false);
      final all = await feed.listSummaries(limit: 50);
      expect(live.items, isNotEmpty);
      expect(live.items.every((e) => e.isLiveArchive), isTrue);
      expect(normal.items.every((e) => !e.isLiveArchive), isTrue);
      expect(live.items.length + normal.items.length, all.items.length);
    });

    test('요약 삭제', () async {
      final feed = FeedRepositoryImpl(fake);
      final repo = SummaryRepositoryImpl(fake);
      final first = (await feed.listSummaries()).items.first;
      await repo.deleteSummary(first.videoId);
      final after = await feed.listSummaries(limit: 50);
      expect(after.items.any((e) => e.videoId == first.videoId), isFalse);
      expect(repo.deleteSummary(first.videoId),
          throwsA(isA<NotFoundFailure>()));
    });

    test('채널 이름 변경·라이브 포함', () async {
      final repo = ChannelRepositoryImpl(fake);
      final target = (await repo.listChannels()).first;
      final renamed = await repo.updateChannel(target.id,
          customTitle: '내 채널', includeLive: true);
      expect(renamed.title, '내 채널');
      expect(renamed.originalTitle, target.title);
      expect(renamed.includeLive, isTrue);
      // 요약 카드 채널명도 별칭
      final items = (await FeedRepositoryImpl(fake)
              .listSummaries(limit: 50, channelId: target.id))
          .items;
      expect(items.every((e) => e.channelTitle == '내 채널'), isTrue);
      final reset = await repo.updateChannel(target.id, customTitle: '');
      expect(reset.title, target.title);
      expect(reset.hasCustomTitle, isFalse);
    });
  });

  group('날짜 표시', () {
    final now = DateTime(2026, 12, 4, 12);
    test('업로드 날짜: 일주일 이내는 상대, 이후는 날짜', () {
      expect(formatUploaded(now.subtract(const Duration(days: 2)), now: now),
          '2일 전');
      expect(formatUploaded(DateTime(2026, 11, 3, 9), now: now), '2026.11.03');
      expect(formatUploaded(null), '');
    });
    test('읽는 시간은 최소 1분', () {
      expect(estimateReadMinutes(10), 1);
      expect(estimateReadMinutes(1600), 4);
    });
  });
}
