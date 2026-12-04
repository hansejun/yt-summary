import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/error/failure.dart';
import 'package:yt_summary/core/utils/formatters.dart';
import 'package:yt_summary/features/queue/domain/entities/queue.dart';
import 'package:yt_summary/features/youtube/data/models/youtube_dto.dart';
import 'package:yt_summary/features/youtube/domain/entities/youtube.dart';
import 'package:yt_summary/features/youtube/presentation/youtube_providers.dart';

import '../support/test_app.dart';

void main() {
  group('youtube 함수 응답 파싱', () {
    test('채널 검색 결과: 등록 정보·구독자 수', () {
      final items = channelSearchFromJson({
        'items': [
          {
            'youtube_channel_id': 'UCa',
            'title': '채널 A',
            'handle': '@a',
            'subscriber_count': 13600,
            'video_count': 42,
            'registered': {'id': 'c1', 'is_active': false},
          },
          {'youtube_channel_id': 'UCb', 'title': 'B', 'subscriber_count': null},
          'garbage',
        ],
      });
      expect(items, hasLength(2));
      expect(items[0].registered!.id, 'c1');
      expect(items[0].registered!.isActive, isFalse);
      expect(items[0].subscriberCount, 13600);
      expect(items[1].registered, isNull);
      expect(items[1].subscriberCount, isNull);
    });

    test('영상 페이지: 채널 정보·상태·다음 토큰', () {
      final page = youtubeVideoPageFromJson({
        'channel': {
          'youtube_channel_id': 'UCa',
          'title': 'A',
          'registered': null,
        },
        'items': [
          {
            'youtube_video_id': 'abcdefghijk',
            'title': '영상',
            'url': 'https://www.youtube.com/watch?v=abcdefghijk',
            'published_at': '2026-12-01T00:00:00Z',
            'duration_sec': 600,
            'kind': 'live',
            'available': false,
            'state': 'summarized',
            'video_id': 'v-uuid',
            'members_only': true,
          },
          {'youtube_video_id': 'zzzzzzzzzzz', 'state': 'new'},
        ],
        'next_page_token': 'NEXT',
      });
      expect(page.channel!.title, 'A');
      expect(page.channel!.registered, isNull);
      expect(page.nextPageToken, 'NEXT');
      final v = page.items.first;
      expect(v.kind, YoutubeVideoKind.live);
      expect(v.available, isFalse);
      expect(v.state, YoutubeVideoState.summarized);
      expect(v.videoId, 'v-uuid');
      expect(v.membersOnly, isTrue);
      expect(page.items[1].membersOnly, isFalse);
      expect(page.items[1].state, YoutubeVideoState.fresh);
      expect(page.items[1].url, contains('zzzzzzzzzzz'));
    });

    test('채널 추가 결과', () {
      expect(
          addChannelResultFromJson({'result': 'activated', 'channel_id': 'c'})
              .outcome,
          AddChannelOutcome.activated);
      expect(
          addChannelResultFromJson({'result': 'added', 'channel_id': 'c'})
              .outcome,
          AddChannelOutcome.added);
    });
  });

  test('요약 가능 상태와 예약 후 상태', () {
    expect(YoutubeVideoState.fresh.canQueue, isTrue);
    expect(YoutubeVideoState.skipped.canQueue, isTrue);
    expect(YoutubeVideoState.failed.canQueue, isTrue);
    expect(YoutubeVideoState.queued.canQueue, isFalse);
    expect(YoutubeVideoState.summarized.canQueue, isFalse);
    expect(stateAfterEnqueue(EnqueueOutcome.alreadySummarized),
        YoutubeVideoState.summarized);
    expect(stateAfterEnqueue(EnqueueOutcome.queued), YoutubeVideoState.queued);
    expect(stateAfterEnqueue(EnqueueOutcome.alreadyQueued),
        YoutubeVideoState.queued);
  });

  test('구독자 수 표기', () {
    expect(formatCount(null), '');
    expect(formatCount(950), '950');
    expect(formatCount(13600), '1.4만');
    expect(formatCount(7000000), '700만');
    expect(formatCount(120000000), '1.2억');
  });

  group('가짜 백엔드 YouTube', () {
    test('검색은 등록 여부를 함께 준다', () async {
      final fake = newFake();
      final r = await fake.searchChannels('테크');
      expect(r.single.registered, isNotNull);
      final r2 = await fake.searchChannels('3blue');
      expect(r2.single.registered, isNull);
      expect(await fake.searchChannels('  '), isEmpty);
    });

    test('영상 목록은 필터·페이지로 나뉜다', () async {
      final fake = newFake();
      const id = 'UCYO_jab_esuFRV4b17AJtAw';
      final p1 =
          await fake.channelVideos(id, filter: YoutubeVideoFilter.video);
      expect(p1.channel!.title, '3Blue1Brown');
      expect(p1.items, hasLength(6));
      expect(p1.items.every((v) => v.kind == YoutubeVideoKind.video), isTrue);
      final p2 = await fake.channelVideos(id,
          filter: YoutubeVideoFilter.video, pageToken: p1.nextPageToken);
      expect(p2.channel, isNull);
      expect(p2.items, hasLength(4));
      expect(p2.nextPageToken, isNull);
      final live = await fake.channelVideos(id, filter: YoutubeVideoFilter.live);
      expect(live.items, hasLength(3));
      expect(live.items.last.available, isFalse);
    });

    test('채널 추가: 새로 추가 → 이미 있음 → 자동 수집 켜기', () async {
      final fake = newFake();
      const id = 'UCUpJs89fSBXNolQGOYKn0YQ';
      final a = await fake.addChannel(id, autoCollect: false);
      expect(a.outcome, AddChannelOutcome.added);
      final ch = (await fake.listChannels())
          .firstWhere((c) => c.youtubeChannelId == id);
      expect(ch.isActive, isFalse);
      expect((await fake.addChannel(id, autoCollect: false)).outcome,
          AddChannelOutcome.exists);
      expect((await fake.addChannel(id, autoCollect: true)).outcome,
          AddChannelOutcome.activated);
      await expectLater(fake.addChannel('UCnope', autoCollect: true),
          throwsA(isA<NotFoundFailure>()));
    });
  });
}
