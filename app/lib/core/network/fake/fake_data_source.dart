import '../../../features/channels/data/models/channel_dto.dart';
import '../../../features/queue/data/models/queue_dto.dart';
import '../../../features/summary/data/models/summary_dto.dart';
import '../../../features/summary/domain/entities/summary.dart';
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

  /// 시연 기준 시각 (테스트 보조).
  DateTime get baseTime => _now;
}
