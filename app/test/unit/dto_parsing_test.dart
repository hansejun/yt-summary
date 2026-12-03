import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/features/channels/data/models/channel_dto.dart';
import 'package:yt_summary/features/queue/data/models/queue_dto.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/summary/data/models/summary_dto.dart';

// docs/api.md의 샘플 JSON 형태 그대로.
const summaryListItem = <String, dynamic>{
  'video_id': '11111111-1111-4111-8111-111111111111',
  'youtube_video_id': 'dQw4w9WgXcQ',
  'title': '영상 제목',
  'channel_title': null,
  'thumbnail_url': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
  'duration_sec': 3600,
  'published_at': null,
  'is_live_archive': false,
  'tldr': '한눈 요약',
  'content_type': 'talk',
  'enriched': false,
  'is_read': false,
  'is_bookmarked': false,
  'created_at': '2026-12-03T07:40:00.000Z',
};

final summaryDetail = <String, dynamic>{
  ...summaryListItem,
  'is_live_archive': true,
  'enriched': true,
  'channel_title': '테크 채널',
  'published_at': '2026-12-02T10:00:00.000Z',
  'key_points': ['첫째', '둘째'],
  'sections': [
    {'title': '소주제', 'body': '**마크다운**', 'enriched': false},
    {'title': '보충', 'body': '- 항목', 'enriched': true},
  ],
  'keywords': ['AI', '에이전트'],
  'sources': [
    {'title': '참고 문서 제목', 'url': 'https://example.com/doc'},
  ],
  'confidence': 0.85,
  'description': '영상 설명란 원문',
  'youtube_url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
};

const queueItem = <String, dynamic>{
  'id': '22222222-2222-4222-8222-222222222222',
  'kind': 'summarize',
  'url': 'https://youtu.be/dQw4w9WgXcQ',
  'youtube_video_id': 'dQw4w9WgXcQ',
  'title': '미리보기 제목',
  'thumbnail_url': null,
  'status': 'done',
  'video_id': '11111111-1111-4111-8111-111111111111',
  'error': null,
  'created_at': '2026-12-03T07:40:00.000Z',
  'handled_at': '2026-12-03T07:50:00.000Z',
};

const channel = <String, dynamic>{
  'id': '33333333-3333-4333-8333-333333333333',
  'youtube_channel_id': 'UCabc',
  'title': '채널명',
  'handle': '@handle',
  'thumbnail_url': null,
  'is_active': true,
  'last_checked_at': null,
  'summary_count': 12,
};

void main() {
  group('SummaryListItemDto', () {
    test('null 허용 필드와 기본 필드를 파싱한다', () {
      final e = SummaryListItemDto.fromJson(summaryListItem).toEntity();
      expect(e.videoId, '11111111-1111-4111-8111-111111111111');
      expect(e.youtubeVideoId, 'dQw4w9WgXcQ');
      expect(e.channelTitle, isNull);
      expect(e.publishedAt, isNull);
      expect(e.durationSec, 3600);
      expect(e.isLiveArchive, isFalse);
      expect(e.isRead, isFalse);
      expect(e.createdAt, DateTime.utc(2026, 12, 3, 7, 40));
    });

    test('목록 응답과 next_cursor', () {
      final page = SummaryPageDto.fromJson({
        'items': [summaryListItem],
        'next_cursor': 'abc',
      }).toEntity();
      expect(page.items, hasLength(1));
      expect(page.nextCursor, 'abc');
      final last =
          SummaryPageDto.fromJson({'items': <dynamic>[], 'next_cursor': null})
              .toEntity();
      expect(last.nextCursor, isNull);
    });
  });

  group('SummaryDetailDto', () {
    test('상세 필드를 파싱한다', () {
      final d = SummaryDetailDto.fromJson(summaryDetail).toEntity();
      expect(d.keyPoints, ['첫째', '둘째']);
      expect(d.sections, hasLength(2));
      expect(d.sections[1].enriched, isTrue);
      expect(d.sections[0].body, '**마크다운**');
      expect(d.keywords, contains('AI'));
      expect(d.sources.single.url, 'https://example.com/doc');
      expect(d.confidence, 0.85);
      expect(d.description, '영상 설명란 원문');
      expect(d.youtubeUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(d.isLiveArchive, isTrue);
    });

    test('copyWith는 상세 필드를 보존한다', () {
      final d = SummaryDetailDto.fromJson(summaryDetail).toEntity();
      final b = d.copyWith(isBookmarked: true);
      expect(b.isBookmarked, isTrue);
      expect(b.sections, hasLength(2));
    });
  });

  group('QueueDto', () {
    test('QueueItem 파싱', () {
      final q = QueueItemDto.fromJson(queueItem).toEntity();
      expect(q.kind, QueueKind.summarize);
      expect(q.status, QueueStatus.done);
      expect(q.canOpenSummary, isTrue);
      expect(q.canCancel, isFalse);
      expect(q.thumbnailUrl, isNull);
      expect(q.handledAt, DateTime.utc(2026, 12, 3, 7, 50));
    });

    test('GET /queue 응답의 pending_count', () {
      final l = QueueListDto.fromJson({
        'items': [
          {...queueItem, 'status': 'pending', 'video_id': null},
          {...queueItem, 'status': 'failed', 'error': '실패 사유'},
        ],
        'pending_count': 3,
      }).toEntity();
      expect(l.pendingCount, 3);
      expect(l.items.first.canCancel, isTrue);
      expect(l.items.last.error, '실패 사유');
    });

    test('POST /queue 결과 3종', () {
      final queued = EnqueueResultDto.fromJson(
          {'result': 'queued', 'item': queueItem, 'video_id': null}).toEntity();
      expect(queued.outcome, EnqueueOutcome.queued);
      expect(queued.item, isNotNull);

      final already = EnqueueResultDto.fromJson(
          {'result': 'already_queued', 'item': queueItem}).toEntity();
      expect(already.outcome, EnqueueOutcome.alreadyQueued);

      final done = EnqueueResultDto.fromJson({
        'result': 'already_summarized',
        'item': null,
        'video_id': 'abc',
      }).toEntity();
      expect(done.outcome, EnqueueOutcome.alreadySummarized);
      expect(done.item, isNull);
      expect(done.videoId, 'abc');
    });
  });

  test('ChannelDto 파싱', () {
    final c = ChannelDto.fromJson(channel).toEntity();
    expect(c.handle, '@handle');
    expect(c.isActive, isTrue);
    expect(c.lastCheckedAt, isNull);
    expect(c.summaryCount, 12);
    expect(c.copyWith(isActive: false).isActive, isFalse);
  });
}
