import '../../../features/channels/data/models/channel_dto.dart';
import '../../../features/queue/data/models/queue_dto.dart';
import '../../../features/summary/data/models/summary_dto.dart';
import '../../../features/summary/domain/entities/summary.dart';
import '../../../features/youtube/domain/entities/youtube.dart';
import '../../error/failure.dart';
import '../../utils/youtube_url.dart';
import '../app_backend.dart';
import 'fake_data.dart';

/// 서버 없이 앱을 시연/테스트하기 위한 메모리 내 데이터 소스.
/// Supabase 데이터 소스와 같은 계약(docs/api.md)을 흉내 낸다.
class FakeDataSource implements AppBackend {
  FakeDataSource({
    DateTime? now,
    this.latency = const Duration(milliseconds: 350),
  }) {
    final base = now ?? DateTime.now();
    _summaries = buildFakeSummaries(base);
    _channels = buildFakeChannels(base);
    _queue = buildFakeQueue(base, _summaries);
    _now = base;
  }

  /// 가짜 네트워크 지연 (테스트에서는 Duration.zero).
  final Duration latency;
  late final DateTime _now;
  late List<Map<String, dynamic>> _summaries;
  late List<Map<String, dynamic>> _channels;
  late List<Map<String, dynamic>> _queue;
  int _seq = 100;

  /// true로 두면 모든 호출이 연결 실패를 던진다 (오류 상태 테스트용).
  bool simulateConnectionFailure = false;

  Future<void> _delay() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (simulateConnectionFailure) throw const ConnectionFailure();
  }

  // ---- summaries ----
  @override
  Future<SummaryPageDto> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
    SummarySort sort = SummarySort.summarized,
    bool? live,
  }) async {
    await _delay();
    String key(Map<String, dynamic> s) => switch (sort) {
          SummarySort.summarized => s['created_at'] as String,
          SummarySort.uploaded =>
            (s['published_at'] as String?) ?? s['created_at'] as String,
        };
    final sorted = [..._summaries]..sort((a, b) => key(b).compareTo(key(a)));
    final filtered = sorted.where((s) {
      if (channelId != null && s['channel_id'] != channelId) return false;
      if (live != null && (s['is_live_archive'] == true) != live) return false;
      if (bookmarked == true && s['is_bookmarked'] != true) return false;
      if (unread == true && s['is_read'] == true) return false;
      return true;
    }).toList();
    final start = int.tryParse(cursor ?? '') ?? 0;
    final size = limit.clamp(1, 50);
    final end = (start + size).clamp(0, filtered.length);
    final page = filtered.sublist(start.clamp(0, filtered.length), end);
    return SummaryPageDto(
      items: page.map(SummaryListItemDto.fromJson).toList(),
      nextCursor: end < filtered.length ? '$end' : null,
    );
  }

  Map<String, dynamic> _find(String videoId) => _summaries.firstWhere(
        (s) => s['video_id'] == videoId,
        orElse: () => throw const NotFoundFailure('요약을 찾을 수 없습니다.'),
      );

  @override
  Future<SummaryDetailDto> getSummary(String videoId) async {
    await _delay();
    return SummaryDetailDto.fromJson(_find(videoId));
  }

  @override
  Future<SummaryDetailDto> patchSummary(String videoId,
      {bool? isRead, bool? isBookmarked}) async {
    await _delay();
    final s = _find(videoId);
    if (isRead != null) s['is_read'] = isRead;
    if (isBookmarked != null) s['is_bookmarked'] = isBookmarked;
    return SummaryDetailDto.fromJson(s);
  }

  @override
  Future<void> deleteSummary(String videoId) async {
    await _delay();
    final before = _summaries.length;
    _summaries.removeWhere((s) => s['video_id'] == videoId);
    if (_summaries.length == before) {
      throw const NotFoundFailure('요약을 찾을 수 없습니다.');
    }
  }

  // ---- queue ----
  @override
  Future<QueueListDto> listQueue({Set<String>? statuses}) async {
    await _delay();
    final wanted = statuses ?? {'pending', 'processing', 'failed'};
    final items = _queue.where((q) => wanted.contains(q['status'])).toList()
      ..sort((a, b) =>
          (b['created_at'] as String).compareTo(a['created_at'] as String));
    return QueueListDto(
      items: items.map(QueueItemDto.fromJson).toList(),
      pendingCount: _queue.where((q) => q['status'] == 'pending').length,
    );
  }

  @override
  Future<EnqueueResultDto> enqueue(
      {required String url, required String kind}) async {
    await _delay();
    final parsed = parseYoutubeUrl(url);
    if (parsed == null) {
      throw const InvalidRequestFailure('YouTube URL을 찾을 수 없습니다');
    }
    if (kind == 'summarize' && parsed.isChannel) {
      throw const InvalidRequestFailure('영상 URL이 아닙니다');
    }
    final ytId = parsed.videoId;
    if (kind == 'summarize' && ytId != null) {
      final done = _summaries
          .where((s) => s['youtube_video_id'] == ytId)
          .cast<Map<String, dynamic>?>()
          .firstWhere((_) => true, orElse: () => null);
      if (done != null) {
        return EnqueueResultDto(
            result: 'already_summarized', videoId: done['video_id'] as String);
      }
    }
    final dup = _queue
        .where((q) =>
            q['status'] == 'pending' &&
            q['kind'] == kind &&
            ((ytId != null && q['youtube_video_id'] == ytId) ||
                q['url'] == parsed.url))
        .cast<Map<String, dynamic>?>()
        .firstWhere((_) => true, orElse: () => null);
    if (dup != null) {
      return EnqueueResultDto(
          result: 'already_queued', item: QueueItemDto.fromJson(dup));
    }
    _seq++;
    final item = <String, dynamic>{
      'id': 'q0000000-0000-4000-8000-${_seq.toString().padLeft(12, '0')}',
      'kind': kind,
      'url': parsed.url,
      'youtube_video_id': ytId,
      'title': ytId != null ? '새로 예약한 영상 ($ytId)' : parsed.channelRef,
      'thumbnail_url':
          ytId != null ? 'https://i.ytimg.com/vi/$ytId/hqdefault.jpg' : null,
      'status': 'pending',
      'video_id': null,
      'error': null,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'handled_at': null,
    };
    _queue.add(item);
    return EnqueueResultDto(
        result: 'queued', item: QueueItemDto.fromJson(item));
  }

  @override
  Future<void> cancel(String id) async {
    await _delay();
    final idx = _queue.indexWhere((q) => q['id'] == id);
    if (idx < 0) throw const NotFoundFailure('대기열 항목을 찾을 수 없습니다.');
    if (_queue[idx]['status'] != 'pending') {
      throw const ConflictFailure('대기 중인 항목만 취소할 수 있습니다.');
    }
    _queue.removeAt(idx);
  }

  // ---- channels ----
  Map<String, dynamic> _channelWithCount(Map<String, dynamic> c) => {
        ...c,
        'title': (c['custom_title'] as String?) ?? c['title'],
        'original_title': c['title'],
        'summary_count':
            _summaries.where((s) => s['channel_id'] == c['id']).length,
        'live_summary_count': _summaries
            .where((s) =>
                s['channel_id'] == c['id'] && s['is_live_archive'] == true)
            .length,
      };

  @override
  Future<List<ChannelDto>> listChannels() async {
    await _delay();
    return _channels
        .map((c) => ChannelDto.fromJson(_channelWithCount(c)))
        .toList();
  }

  @override
  Future<ChannelDto> setActive(String id, bool isActive) =>
      updateChannel(id, isActive: isActive);

  @override
  Future<ChannelDto> updateChannel(
    String id, {
    bool? isActive,
    bool? includeLive,
    String? customTitle,
  }) async {
    await _delay();
    final c = _channels.firstWhere((c) => c['id'] == id,
        orElse: () => throw const NotFoundFailure('채널을 찾을 수 없습니다.'));
    if (isActive != null) c['is_active'] = isActive;
    if (includeLive != null) c['include_live'] = includeLive;
    if (customTitle != null) {
      final t = customTitle.trim();
      c['custom_title'] = t.isEmpty ? null : t;
      for (final s in _summaries) {
        if (s['channel_id'] == id) {
          s['channel_title'] = (c['custom_title'] as String?) ?? c['title'];
        }
      }
    }
    return ChannelDto.fromJson(_channelWithCount(c));
  }

  @override
  Future<void> deleteChannel(String id) async {
    await _delay();
    final before = _channels.length;
    _channels.removeWhere((c) => c['id'] == id);
    if (_channels.length == before) {
      throw const NotFoundFailure('채널을 찾을 수 없습니다.');
    }
    // 영상·요약은 남기고 채널 연결만 해제
    for (final s in _summaries) {
      if (s['channel_id'] == id) s['channel_id'] = null;
    }
  }

  // ---- YouTube (가짜 카탈로그) ----

  /// 앱에 등록되지 않은 검색용 가짜 채널.
  static const _extraChannels = [
    {
      'youtube_channel_id': 'UCYO_jab_esuFRV4b17AJtAw',
      'title': '3Blue1Brown',
      'handle': '@3blue1brown',
      'description': '수학을 그림으로 설명하는 채널',
      'subscriber_count': 7000000,
    },
    {
      'youtube_channel_id': 'UCUpJs89fSBXNolQGOYKn0YQ',
      'title': '노마드 코더',
      'handle': '@nomadcoders',
      'description': '코딩 강의',
      'subscriber_count': 500000,
    },
  ];

  /// 한 페이지 크기 (더 불러오기 확인용으로 작게).
  static const fakeVideoPageSize = 6;

  Map<String, dynamic>? _channelByYoutubeId(String ytId) => _channels
      .cast<Map<String, dynamic>?>()
      .firstWhere((c) => c!['youtube_channel_id'] == ytId, orElse: () => null);

  RegisteredRef? _registeredRef(String ytId) {
    final c = _channelByYoutubeId(ytId);
    return c == null
        ? null
        : RegisteredRef(id: c['id'] as String, isActive: c['is_active'] as bool);
  }

  @override
  Future<List<ChannelSearchResult>> searchChannels(String query) async {
    await _delay();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final all = [
      for (final c in _channels)
        {
          'youtube_channel_id': c['youtube_channel_id'],
          'title': c['title'],
          'handle': c['handle'],
          'description': null,
          'subscriber_count': 120000,
        },
      ..._extraChannels,
    ];
    return [
      for (final c in all)
        if ((c['title'] as String).toLowerCase().contains(q) ||
            ((c['handle'] as String?) ?? '').toLowerCase().contains(q))
          ChannelSearchResult(
            youtubeChannelId: c['youtube_channel_id'] as String,
            title: c['title'] as String,
            handle: c['handle'] as String?,
            description: c['description'] as String?,
            subscriberCount: c['subscriber_count'] as int?,
            registered: _registeredRef(c['youtube_channel_id'] as String),
          ),
    ];
  }

  /// 채널마다 일반 영상 10편 + 라이브 3편(마지막 1편은 예정 라이브, 일반 1편·라이브 1편은 회원 전용).
/// 등록 채널의 요약도 포함한다.
  List<YoutubeVideo> _catalog(String ytChannelId) {
    final ch = _channelByYoutubeId(ytChannelId);
    final out = <YoutubeVideo>[];
    if (ch != null) {
      for (final s in _summaries.where((s) => s['channel_id'] == ch['id'])) {
        final id = s['youtube_video_id'] as String;
        out.add(YoutubeVideo(
          youtubeVideoId: id,
          title: s['title'] as String,
          url: 'https://www.youtube.com/watch?v=$id',
          thumbnailUrl: s['thumbnail_url'] as String?,
          publishedAt: DateTime.tryParse(s['published_at'] as String? ?? ''),
          durationSec: s['duration_sec'] as int?,
          kind: s['is_live_archive'] == true
              ? YoutubeVideoKind.live
              : YoutubeVideoKind.video,
          available: true,
          state: YoutubeVideoState.summarized,
          videoId: s['video_id'] as String,
        ));
      }
    }
    final tag = ytChannelId.substring(2, 6);
    for (var i = 0; i < 13; i++) {
      final live = i >= 10;
      final id = 'f${tag}v${i.toString().padLeft(5, '0')}'.substring(0, 11);
      out.add(YoutubeVideo(
        youtubeVideoId: id,
        title: live ? '가짜 라이브 ${i - 9}' : '가짜 영상 ${i + 1}',
        url: 'https://www.youtube.com/watch?v=$id',
        publishedAt: _now.subtract(Duration(days: i + 1)),
        durationSec: live ? 7200 : 600 + i * 60,
        kind: live ? YoutubeVideoKind.live : YoutubeVideoKind.video,
        available: i != 12,
        state: i == 2 ? YoutubeVideoState.skipped : YoutubeVideoState.fresh,
        membersOnly: i == 4 || i == 11, // 회원 전용 (공개 영상과 섞여 최신순)
      ));
    }
    // 대기열에 있으면 queued
    final queued = _queue
        .where((q) => q['status'] == 'pending' || q['status'] == 'processing')
        .map((q) => q['youtube_video_id'])
        .toSet();
    return [
      for (final v in out)
        v.state != YoutubeVideoState.summarized && queued.contains(v.youtubeVideoId)
            ? v.withState(YoutubeVideoState.queued)
            : v,
    ];
  }

  @override
  Future<YoutubeVideoPage> channelVideos(
    String youtubeChannelId, {
    required YoutubeVideoFilter filter,
    String? pageToken,
  }) async {
    await _delay();
    final wanted = filter == YoutubeVideoFilter.live
        ? YoutubeVideoKind.live
        : YoutubeVideoKind.video;
    final items =
        _catalog(youtubeChannelId).where((v) => v.kind == wanted).toList();
    final start = int.tryParse(pageToken ?? '') ?? 0;
    final end = (start + fakeVideoPageSize).clamp(0, items.length);
    final known = _channelByYoutubeId(youtubeChannelId);
    final extra = _extraChannels.cast<Map<String, Object?>?>().firstWhere(
        (c) => c!['youtube_channel_id'] == youtubeChannelId,
        orElse: () => null);
    return YoutubeVideoPage(
      channel: pageToken != null
          ? null
          : YoutubeChannelInfo(
              youtubeChannelId: youtubeChannelId,
              title: (known?['title'] ?? extra?['title'] ?? youtubeChannelId)
                  as String,
              handle: (known?['handle'] ?? extra?['handle']) as String?,
              registered: _registeredRef(youtubeChannelId),
            ),
      items: items.sublist(start.clamp(0, items.length), end),
      nextPageToken: end < items.length ? '$end' : null,
    );
  }

  @override
  Future<AddChannelResult> addChannel(String youtubeChannelId,
      {required bool autoCollect}) async {
    await _delay();
    final existing = _channelByYoutubeId(youtubeChannelId);
    if (existing != null) {
      if (autoCollect && existing['is_active'] != true) {
        existing['is_active'] = true;
        return AddChannelResult(
            outcome: AddChannelOutcome.activated,
            channelId: existing['id'] as String);
      }
      return AddChannelResult(
          outcome: AddChannelOutcome.exists, channelId: existing['id'] as String);
    }
    final extra = _extraChannels.cast<Map<String, Object?>?>().firstWhere(
        (c) => c!['youtube_channel_id'] == youtubeChannelId,
        orElse: () => null);
    if (extra == null) throw const NotFoundFailure('채널을 찾을 수 없습니다');
    _seq++;
    final id = 'c0000000-0000-4000-8000-${_seq.toString().padLeft(12, '0')}';
    _channels.add({
      'id': id,
      'youtube_channel_id': youtubeChannelId,
      'title': extra['title'],
      'handle': extra['handle'],
      'thumbnail_url': null,
      'is_active': autoCollect,
      'last_checked_at': null,
      'summary_count': 0,
    });
    return AddChannelResult(outcome: AddChannelOutcome.added, channelId: id);
  }

  /// 시연 기준 시각 (테스트 보조).
  DateTime get baseTime => _now;
}
