enum QueueKind { summarize, subscribe }

enum QueueStatus { pending, processing, done, failed }

class QueueItem {
  const QueueItem({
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

  final String id;
  final QueueKind kind;
  final String url;
  final String? youtubeVideoId;
  final String? title;
  final String? thumbnailUrl;
  final QueueStatus status;

  /// 처리 후 연결된 영상 uuid. done이면 요약 상세로 이동 가능.
  final String? videoId;
  final String? error;
  final DateTime createdAt;
  final DateTime? handledAt;

  bool get canOpenSummary => status == QueueStatus.done && videoId != null;
  bool get canCancel => status == QueueStatus.pending;
}

class QueueList {
  const QueueList({required this.items, required this.pendingCount});
  final List<QueueItem> items;
  final int pendingCount;
}

enum EnqueueOutcome { queued, alreadyQueued, alreadySummarized }

class EnqueueResult {
  const EnqueueResult({required this.outcome, this.item, this.videoId});
  final EnqueueOutcome outcome;
  final QueueItem? item;

  /// alreadySummarized일 때 기존 요약 uuid.
  final String? videoId;
}
