/// 요약 목록 정렬. 기본은 요약한 시점 최신순.
enum SummarySort {
  /// 요약한 시점 최신순 (`created_at desc`)
  summarized('요약한 순'),

  /// 영상 업로드 최신순 (`uploaded_sort_at desc` — 업로드일이 없으면 요약 시각)
  uploaded('업로드 순');

  const SummarySort(this.label);
  final String label;
}

/// 요약 목록 항목 (docs/api.md SummaryListItem).
class SummaryListItem {
  const SummaryListItem({
    required this.videoId,
    required this.youtubeVideoId,
    required this.title,
    this.channelTitle,
    this.thumbnailUrl,
    this.durationSec,
    this.publishedAt,
    this.isLiveArchive = false,
    this.tldr = '',
    this.contentType = '',
    this.enriched = false,
    this.isRead = false,
    this.isBookmarked = false,
    required this.createdAt,
  });

  final String videoId;
  final String youtubeVideoId;
  final String title;
  final String? channelTitle;
  final String? thumbnailUrl;
  final int? durationSec;
  final DateTime? publishedAt;
  final bool isLiveArchive;
  final String tldr;
  final String contentType;
  final bool enriched;
  final bool isRead;
  final bool isBookmarked;
  final DateTime createdAt;

  SummaryListItem copyWith({bool? isRead, bool? isBookmarked}) =>
      SummaryListItem(
        videoId: videoId,
        youtubeVideoId: youtubeVideoId,
        title: title,
        channelTitle: channelTitle,
        thumbnailUrl: thumbnailUrl,
        durationSec: durationSec,
        publishedAt: publishedAt,
        isLiveArchive: isLiveArchive,
        tldr: tldr,
        contentType: contentType,
        enriched: enriched,
        isRead: isRead ?? this.isRead,
        isBookmarked: isBookmarked ?? this.isBookmarked,
        createdAt: createdAt,
      );
}

class SummarySection {
  const SummarySection({
    required this.title,
    required this.body,
    this.enriched = false,
  });
  final String title;

  /// 마크다운 본문.
  final String body;
  final bool enriched;
}

class SummarySource {
  const SummarySource({required this.title, required this.url});
  final String title;
  final String url;
}

/// 요약 상세 (SummaryListItem + 추가 필드).
class SummaryDetail extends SummaryListItem {
  const SummaryDetail({
    required super.videoId,
    required super.youtubeVideoId,
    required super.title,
    super.channelTitle,
    super.thumbnailUrl,
    super.durationSec,
    super.publishedAt,
    super.isLiveArchive,
    super.tldr,
    super.contentType,
    super.enriched,
    super.isRead,
    super.isBookmarked,
    required super.createdAt,
    this.keyPoints = const [],
    this.sections = const [],
    this.keywords = const [],
    this.sources = const [],
    this.confidence,
    this.description,
    required this.youtubeUrl,
  });

  final List<String> keyPoints;
  final List<SummarySection> sections;
  final List<String> keywords;
  final List<SummarySource> sources;
  final double? confidence;
  final String? description;
  final String youtubeUrl;

  @override
  SummaryDetail copyWith({bool? isRead, bool? isBookmarked}) => SummaryDetail(
        videoId: videoId,
        youtubeVideoId: youtubeVideoId,
        title: title,
        channelTitle: channelTitle,
        thumbnailUrl: thumbnailUrl,
        durationSec: durationSec,
        publishedAt: publishedAt,
        isLiveArchive: isLiveArchive,
        tldr: tldr,
        contentType: contentType,
        enriched: enriched,
        isRead: isRead ?? this.isRead,
        isBookmarked: isBookmarked ?? this.isBookmarked,
        createdAt: createdAt,
        keyPoints: keyPoints,
        sections: sections,
        keywords: keywords,
        sources: sources,
        confidence: confidence,
        description: description,
        youtubeUrl: youtubeUrl,
      );
}

/// 커서 기반 페이지.
class SummaryPage {
  const SummaryPage({required this.items, this.nextCursor});
  final List<SummaryListItem> items;
  final String? nextCursor;
}
