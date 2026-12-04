import '../../domain/entities/youtube.dart';

/// Edge Function `youtube` 응답(JSON) → 엔티티. 알 수 없는 값은 안전한 기본값으로 둔다.

RegisteredRef? _registered(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  if (id is! String) return null;
  return RegisteredRef(id: id, isActive: raw['is_active'] as bool? ?? true);
}

int? _int(Object? v) => v is num ? v.toInt() : null;

ChannelSearchResult channelSearchResultFromJson(Map<String, dynamic> j) =>
    ChannelSearchResult(
      youtubeChannelId: j['youtube_channel_id'] as String,
      title: j['title'] as String? ?? '',
      handle: j['handle'] as String?,
      description: j['description'] as String?,
      thumbnailUrl: j['thumbnail_url'] as String?,
      subscriberCount: _int(j['subscriber_count']),
      videoCount: _int(j['video_count']),
      registered: _registered(j['registered']),
    );

List<ChannelSearchResult> channelSearchFromJson(Map<String, dynamic> j) =>
    ((j['items'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(channelSearchResultFromJson)
        .toList();

YoutubeChannelInfo youtubeChannelInfoFromJson(Map<String, dynamic> j) =>
    YoutubeChannelInfo(
      youtubeChannelId: j['youtube_channel_id'] as String,
      title: j['title'] as String? ?? '',
      handle: j['handle'] as String?,
      thumbnailUrl: j['thumbnail_url'] as String?,
      registered: _registered(j['registered']),
    );

YoutubeVideoKind _kind(Object? v) => switch (v) {
      'live' => YoutubeVideoKind.live,
      'short' => YoutubeVideoKind.short,
      _ => YoutubeVideoKind.video,
    };

YoutubeVideoState youtubeVideoStateFromString(Object? v) => switch (v) {
      'queued' => YoutubeVideoState.queued,
      'processing' => YoutubeVideoState.processing,
      'summarized' => YoutubeVideoState.summarized,
      'skipped' => YoutubeVideoState.skipped,
      'failed' => YoutubeVideoState.failed,
      _ => YoutubeVideoState.fresh,
    };

YoutubeVideo youtubeVideoFromJson(Map<String, dynamic> j) {
  final id = j['youtube_video_id'] as String;
  return YoutubeVideo(
    youtubeVideoId: id,
    title: j['title'] as String? ?? id,
    url: j['url'] as String? ?? 'https://www.youtube.com/watch?v=$id',
    thumbnailUrl: j['thumbnail_url'] as String?,
    publishedAt: DateTime.tryParse(j['published_at'] as String? ?? ''),
    durationSec: _int(j['duration_sec']),
    kind: _kind(j['kind']),
    available: j['available'] as bool? ?? true,
    state: youtubeVideoStateFromString(j['state']),
    videoId: j['video_id'] as String?,
    membersOnly: j['members_only'] as bool? ?? false,
  );
}

YoutubeVideoPage youtubeVideoPageFromJson(Map<String, dynamic> j) {
  final ch = j['channel'];
  return YoutubeVideoPage(
    channel: ch is Map<String, dynamic> ? youtubeChannelInfoFromJson(ch) : null,
    items: ((j['items'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(youtubeVideoFromJson)
        .toList(),
    nextPageToken: j['next_page_token'] as String?,
  );
}

AddChannelResult addChannelResultFromJson(Map<String, dynamic> j) =>
    AddChannelResult(
      outcome: switch (j['result']) {
        'activated' => AddChannelOutcome.activated,
        'exists' => AddChannelOutcome.exists,
        _ => AddChannelOutcome.added,
      },
      channelId: j['channel_id'] as String,
    );
