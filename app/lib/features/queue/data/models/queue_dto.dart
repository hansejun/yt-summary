import '../../domain/entities/queue.dart';

QueueKind _kind(String? v) =>
    v == 'subscribe' ? QueueKind.subscribe : QueueKind.summarize;

QueueStatus _status(String? v) => switch (v) {
      'processing' => QueueStatus.processing,
      'done' => QueueStatus.done,
      'failed' => QueueStatus.failed,
      _ => QueueStatus.pending,
    };

class QueueItemDto {
  const QueueItemDto({
    required this.id,
    required this.kind,
    required this.url,
    this.youtubeVideoId,
    this.title,
    this.thumbnailUrl,
    required this.status,
    this.videoId,
    this.error,
    required this.createdAt,
    this.handledAt,
  });

  factory QueueItemDto.fromJson(Map<String, dynamic> json) => QueueItemDto(
        id: json['id'] as String,
        kind: json['kind'] as String? ?? 'summarize',
        url: json['url'] as String? ?? '',
        youtubeVideoId: json['youtube_video_id'] as String?,
        title: json['title'] as String?,
        thumbnailUrl: json['thumbnail_url'] as String?,
        status: json['status'] as String? ?? 'pending',
        videoId: json['video_id'] as String?,
        error: json['error'] as String?,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.now(),
        handledAt: DateTime.tryParse(json['handled_at'] as String? ?? ''),
      );

  final String id;
  final String kind;
  final String url;
  final String? youtubeVideoId;
  final String? title;
  final String? thumbnailUrl;
  final String status;
  final String? videoId;
  final String? error;
  final DateTime createdAt;
  final DateTime? handledAt;

  QueueItem toEntity() => QueueItem(
        id: id,
        kind: _kind(kind),
        url: url,
        youtubeVideoId: youtubeVideoId,
        title: title,
        thumbnailUrl: thumbnailUrl,
        status: _status(status),
        videoId: videoId,
        error: error,
        createdAt: createdAt,
        handledAt: handledAt,
      );
}

/// GET /queue 응답.
class QueueListDto {
  const QueueListDto({required this.items, required this.pendingCount});

  factory QueueListDto.fromJson(Map<String, dynamic> json) => QueueListDto(
        items: ((json['items'] as List?) ?? const [])
            .map((e) => QueueItemDto.fromJson(e as Map<String, dynamic>))
            .toList(),
        pendingCount: (json['pending_count'] as num?)?.toInt() ?? 0,
      );

  final List<QueueItemDto> items;
  final int pendingCount;

  QueueList toEntity() => QueueList(
        items: items.map((e) => e.toEntity()).toList(),
        pendingCount: pendingCount,
      );
}

/// POST /queue 응답.
class EnqueueResultDto {
  const EnqueueResultDto({required this.result, this.item, this.videoId});

  factory EnqueueResultDto.fromJson(Map<String, dynamic> json) =>
      EnqueueResultDto(
        result: json['result'] as String,
        item: json['item'] == null
            ? null
            : QueueItemDto.fromJson(json['item'] as Map<String, dynamic>),
        videoId: json['video_id'] as String?,
      );

  final String result;
  final QueueItemDto? item;
  final String? videoId;

  EnqueueResult toEntity() => EnqueueResult(
        outcome: switch (result) {
          'already_queued' => EnqueueOutcome.alreadyQueued,
          'already_summarized' => EnqueueOutcome.alreadySummarized,
          _ => EnqueueOutcome.queued,
        },
        item: item?.toEntity(),
        videoId: videoId,
      );
}
