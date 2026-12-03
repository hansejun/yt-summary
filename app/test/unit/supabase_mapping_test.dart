import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/network/supabase/feed_cursor.dart';
import 'package:yt_summary/core/network/supabase/supabase_data_source.dart';
import 'package:yt_summary/core/network/supabase/supabase_errors.dart';
import 'package:yt_summary/features/auth/data/supabase_auth_repository.dart';
import 'package:yt_summary/features/channels/data/models/channel_dto.dart';
import 'package:yt_summary/features/queue/data/models/queue_dto.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/summary/data/models/summary_dto.dart';

Map<String, dynamic> feedRow({String id = 'v1', String? createdAt}) => {
      'video_id': id,
      'youtube_video_id': 'dQw4w9WgXcQ',
      'title': '제목',
      'channel_title': '채널',
      'channel_id': 'c1',
      'thumbnail_url': null,
      'duration_sec': 600,
      'published_at': '2026-12-01T00:00:00+00:00',
      'is_live_archive': false,
      'description': null,
      'youtube_url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'tldr': '요약',
      'content_type': 'tutorial',
      'enriched': true,
      'is_read': false,
      'is_bookmarked': true,
      'key_points': ['a', 'b'],
      'sections': [
        {'title': 's', 'body': 'b', 'enriched': true}
      ],
      'keywords': ['k1', 'k2'],
      'sources': [
        {'title': 't', 'url': 'https://example.com'}
      ],
      'confidence': 0.8,
      'created_at': createdAt ?? '2026-12-03T07:40:00.123456+00:00',
    };

void main() {
  group('FeedCursor', () {
    test('encode/decode 왕복', () {
      const c = FeedCursor(
          createdAt: '2026-12-03T07:40:00.123456+00:00', videoId: 'abc-123');
      final back = FeedCursor.tryDecode(c.encode());
      expect(back?.createdAt, c.createdAt);
      expect(back?.videoId, c.videoId);
    });

    test('불투명 문자열이며 URL에 안전하다', () {
      final s = const FeedCursor(createdAt: '2026+', videoId: 'v').encode();
      expect(s, isNot(contains('+')));
      expect(s, isNot(contains('2026')));
    });

    test('잘못된 입력은 null', () {
      expect(FeedCursor.tryDecode(null), isNull);
      expect(FeedCursor.tryDecode(''), isNull);
      expect(FeedCursor.tryDecode('%%%'), isNull);
      expect(
          FeedCursor.tryDecode(base64Url.encode(utf8.encode('[1]'))), isNull);
      expect(
          FeedCursor.tryDecode(base64Url.encode(utf8.encode('{"c":1,"v":2}'))),
          isNull);
    });

    test('or 필터는 값을 따옴표로 감싼다', () {
      const c =
          FeedCursor(createdAt: '2026-12-03T07:40:00+00:00', videoId: 'v');
      expect(
        c.toOrFilter(),
        'created_at.lt."2026-12-03T07:40:00+00:00",'
        'and(created_at.eq."2026-12-03T07:40:00+00:00",video_id.lt."v")',
      );
    });
  });

  group('행 → 엔티티 매핑', () {
    test('summary_feed 행 → SummaryDetail', () {
      final d = SummaryDetailDto.fromJson(feedRow()).toEntity();
      expect(d.videoId, 'v1');
      expect(d.channelTitle, '채널');
      expect(d.isBookmarked, isTrue);
      expect(d.keywords, ['k1', 'k2']);
      expect(d.sections.single.enriched, isTrue);
      expect(d.sources.single.url, 'https://example.com');
      expect(d.confidence, 0.8);
      expect(d.youtubeUrl, contains('dQw4w9WgXcQ'));
      expect(d.createdAt.toUtc().year, 2026);
    });

    test('null jsonb / 선택 컬럼 허용', () {
      final row = feedRow()
        ..['keywords'] = null
        ..['sections'] = null
        ..['sources'] = null
        ..['key_points'] = null
        ..['confidence'] = null
        ..['youtube_url'] = null
        ..['channel_title'] = null;
      final d = SummaryDetailDto.fromJson(row).toEntity();
      expect(d.keywords, isEmpty);
      expect(d.sections, isEmpty);
      expect(d.confidence, isNull);
      expect(d.channelTitle, isNull);
      expect(d.youtubeUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
    });

    test('share_requests 행 → QueueItem', () {
      final item = QueueItemDto.fromJson({
        'id': 'q1',
        'kind': 'subscribe',
        'url': 'https://youtube.com/@x',
        'youtube_video_id': null,
        'title': null,
        'thumbnail_url': null,
        'status': 'failed',
        'video_id': null,
        'error': '실패',
        'created_at': '2026-12-03T07:40:00+00:00',
        'handled_at': '2026-12-03T08:00:00+00:00',
      }).toEntity();
      expect(item.kind, QueueKind.subscribe);
      expect(item.status, QueueStatus.failed);
      expect(item.error, '실패');
      expect(item.handledAt, isNotNull);
      expect(item.canCancel, isFalse);
    });

    test('channel_list 행 → Channel', () {
      final ch = ChannelDto.fromJson({
        'id': 'c1',
        'youtube_channel_id': 'UCxxx',
        'title': '채널',
        'handle': '@x',
        'thumbnail_url': null,
        'is_active': false,
        'last_checked_at': null,
        'created_at': '2026-12-03T07:40:00+00:00',
        'summary_count': 7,
      }).toEntity();
      expect(ch.isActive, isFalse);
      expect(ch.summaryCount, 7);
      expect(ch.lastCheckedAt, isNull);
    });

    test('intake 응답 → EnqueueResult', () {
      final r = EnqueueResultDto.fromJson({
        'result': 'already_summarized',
        'item': null,
        'video_id': 'v1',
      }).toEntity();
      expect(r.outcome, EnqueueOutcome.alreadySummarized);
      expect(r.videoId, 'v1');
    });
  });

  group('mapSummaryPage', () {
    test('limit+1개면 다음 커서를 만들고 마지막 항목은 잘라낸다', () {
      final rows = [
        feedRow(id: 'a', createdAt: '2026-12-03T03:00:00+00:00'),
        feedRow(id: 'b', createdAt: '2026-12-03T02:00:00+00:00'),
        feedRow(id: 'c', createdAt: '2026-12-03T01:00:00+00:00'),
      ];
      final page = mapSummaryPage(rows, 2);
      expect(page.items.map((e) => e.videoId), ['a', 'b']);
      final cur = FeedCursor.tryDecode(page.nextCursor);
      expect(cur?.videoId, 'b');
      expect(cur?.createdAt, '2026-12-03T02:00:00+00:00');
    });

    test('마지막 페이지는 커서가 없다', () {
      final page = mapSummaryPage([feedRow()], 2);
      expect(page.items, hasLength(1));
      expect(page.nextCursor, isNull);
    });
  });

  group('오류 매핑', () {
    test('Functions 401/422/409/500', () {
      Failure f(int s, [Object? d]) =>
          mapSupabaseError(FunctionException(status: s, details: d));
      expect(f(401), isA<UnauthorizedFailure>());
      final inv = f(422, {
        'error': {'code': 'invalid_url', 'message': 'YouTube 링크가 아니에요'}
      });
      expect(inv, isA<InvalidRequestFailure>());
      expect(inv.message, 'YouTube 링크가 아니에요');
      expect(f(409), isA<ConflictFailure>());
      expect(f(500), isA<ServerFailure>());
    });

    test('details가 JSON 문자열이어도 메시지를 꺼낸다', () {
      expect(extractFunctionMessage('{"error":{"message":"m"}}'), 'm');
      expect(extractFunctionMessage('not json'), isNull);
      expect(extractFunctionMessage(null), isNull);
    });

    test('Postgrest 오류', () {
      expect(
          mapSupabaseError(
              const PostgrestException(message: 'x', code: 'PGRST116')),
          isA<NotFoundFailure>());
      expect(
          mapSupabaseError(const PostgrestException(
              message: 'JWT expired', code: 'PGRST301')),
          isA<UnauthorizedFailure>());
      expect(
          mapSupabaseError(
              const PostgrestException(message: 'boom', code: '58000')),
          isA<ServerFailure>());
    });

    test('네트워크 오류는 ConnectionFailure', () {
      expect(mapSupabaseError(AuthRetryableFetchException(message: 'x')),
          isA<ConnectionFailure>());
      expect(
          mapSupabaseError(const FormatException('x')), isA<ServerFailure>());
    });
  });

  group('로그인 오류 매핑', () {
    test('발송 한도 초과', () {
      final f = mapLoginError(const AuthApiException('rate',
          statusCode: '429', code: 'over_email_send_rate_limit'));
      expect(f.message, contains('한도'));
    });

    test('가입되지 않은 이메일', () {
      final f = mapLoginError(const AuthApiException(
          'Signups not allowed for otp',
          statusCode: '422',
          code: 'otp_disabled'));
      expect(f, isA<InvalidRequestFailure>());
      expect(f.message, contains('등록되지 않은'));
    });

    test('네트워크 오류', () {
      expect(mapLoginError(AuthRetryableFetchException(message: 'x')),
          isA<ConnectionFailure>());
    });
  });
}
