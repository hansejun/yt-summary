import '../../domain/entities/summary.dart';

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// SummaryListItem JSON ↔ 엔티티 변환 DTO.
class SummaryListItemDto {
  const SummaryListItemDto({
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

  factory SummaryListItemDto.fromJson(Map<String, dynamic> json) =>
      SummaryListItemDto(
        videoId: json['video_id'] as String,
        youtubeVideoId: json['youtube_video_id'] as String,
        title: json['title'] as String,
        channelTitle: json['channel_title'] as String?,
        thumbnailUrl: json['thumbnail_url'] as String?,
        durationSec: (json['duration_sec'] as num?)?.toInt(),
        publishedAt: _date(json['published_at']),
        isLiveArchive: json['is_live_archive'] as bool? ?? false,
        tldr: json['tldr'] as String? ?? '',
        contentType: json['content_type'] as String? ?? '',
        enriched: json['enriched'] as bool? ?? false,
        isRead: json['is_read'] as bool? ?? false,
        isBookmarked: json['is_bookmarked'] as bool? ?? false,
        createdAt: _date(json['created_at']) ?? DateTime.now(),
      );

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

  SummaryListItem toEntity() => SummaryListItem(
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
        isRead: isRead,
        isBookmarked: isBookmarked,
        createdAt: createdAt,
      );
}

class SummarySectionDto {
  const SummarySectionDto(
      {required this.title, required this.body, this.enriched = false});

  factory SummarySectionDto.fromJson(Map<String, dynamic> json) =>
      SummarySectionDto(
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        enriched: json['enriched'] as bool? ?? false,
      );

  final String title;
  final String body;
  final bool enriched;

  SummarySection toEntity() =>
      SummarySection(title: title, body: body, enriched: enriched);
}

class SummarySourceDto {
  const SummarySourceDto({required this.title, required this.url});

  factory SummarySourceDto.fromJson(Map<String, dynamic> json) =>
      SummarySourceDto(
        title: json['title'] as String? ?? json['url'] as String,
        url: json['url'] as String,
      );

  final String title;
  final String url;

  SummarySource toEntity() => SummarySource(title: title, url: url);
}

/// SummaryDetail JSON ↔ 엔티티 변환 DTO.
class SummaryDetailDto {
  const SummaryDetailDto({
    required this.base,
    this.keyPoints = const [],
    this.sections = const [],
    this.keywords = const [],
    this.sources = const [],
    this.confidence,
    this.description,
    required this.youtubeUrl,
  });

  factory SummaryDetailDto.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Object? e) map) =>
        ((json[key] as List?) ?? const []).map(map).toList();
    final videoId = json['youtube_video_id'] as String;
    return SummaryDetailDto(
      base: SummaryListItemDto.fromJson(json),
      keyPoints: list('key_points', (e) => e as String),
      sections: list('sections',
          (e) => SummarySectionDto.fromJson(e as Map<String, dynamic>)),
      keywords: list('keywords', (e) => e as String),
      sources: list('sources',
          (e) => SummarySourceDto.fromJson(e as Map<String, dynamic>)),
      confidence: (json['confidence'] as num?)?.toDouble(),
      description: json['description'] as String?,
      youtubeUrl: json['youtube_url'] as String? ??
          'https://www.youtube.com/watch?v=$videoId',
    );
  }

  final SummaryListItemDto base;
  final List<String> keyPoints;
  final List<SummarySectionDto> sections;
  final List<String> keywords;
  final List<SummarySourceDto> sources;
  final double? confidence;
  final String? description;
  final String youtubeUrl;

  SummaryDetail toEntity() => SummaryDetail(
        videoId: base.videoId,
        youtubeVideoId: base.youtubeVideoId,
        title: base.title,
        channelTitle: base.channelTitle,
        thumbnailUrl: base.thumbnailUrl,
        durationSec: base.durationSec,
        publishedAt: base.publishedAt,
        isLiveArchive: base.isLiveArchive,
        tldr: base.tldr,
        contentType: base.contentType,
        enriched: base.enriched,
        isRead: base.isRead,
        isBookmarked: base.isBookmarked,
        createdAt: base.createdAt,
        keyPoints: keyPoints,
        sections: sections.map((e) => e.toEntity()).toList(),
        keywords: keywords,
        sources: sources.map((e) => e.toEntity()).toList(),
        confidence: confidence,
        description: description,
        youtubeUrl: youtubeUrl,
      );
}

/// GET /summaries 응답.
class SummaryPageDto {
  const SummaryPageDto({required this.items, this.nextCursor});

  factory SummaryPageDto.fromJson(Map<String, dynamic> json) => SummaryPageDto(
        items: ((json['items'] as List?) ?? const [])
            .map((e) => SummaryListItemDto.fromJson(e as Map<String, dynamic>))
            .toList(),
        nextCursor: json['next_cursor'] as String?,
      );

  final List<SummaryListItemDto> items;
  final String? nextCursor;

  SummaryPage toEntity() => SummaryPage(
        items: items.map((e) => e.toEntity()).toList(),
        nextCursor: nextCursor,
      );
}
