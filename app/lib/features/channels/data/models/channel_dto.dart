import '../../domain/entities/channel.dart';

class ChannelDto {
  const ChannelDto({
    required this.id,
    required this.youtubeChannelId,
    required this.title,
    this.originalTitle,
    this.customTitle,
    this.handle,
    this.thumbnailUrl,
    required this.isActive,
    this.includeLive = false,
    this.lastCheckedAt,
    this.summaryCount = 0,
    this.liveSummaryCount = 0,
  });

  factory ChannelDto.fromJson(Map<String, dynamic> json) {
    final custom = (json['custom_title'] as String?)?.trim();
    final original = json['original_title'] as String?;
    return ChannelDto(
      id: json['id'] as String,
      youtubeChannelId: json['youtube_channel_id'] as String? ?? '',
      title: json['title'] as String? ?? original ?? '',
      originalTitle: original ?? json['title'] as String?,
      customTitle: (custom == null || custom.isEmpty) ? null : custom,
      handle: json['handle'] as String?,
      thumbnailUrl: json['thumbnail_url'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      includeLive: json['include_live'] as bool? ?? false,
      lastCheckedAt: DateTime.tryParse(json['last_checked_at'] as String? ?? ''),
      summaryCount: (json['summary_count'] as num?)?.toInt() ?? 0,
      liveSummaryCount: (json['live_summary_count'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String youtubeChannelId;
  final String title;
  final String? originalTitle;
  final String? customTitle;
  final String? handle;
  final String? thumbnailUrl;
  final bool isActive;
  final bool includeLive;
  final DateTime? lastCheckedAt;
  final int summaryCount;
  final int liveSummaryCount;

  Channel toEntity() => Channel(
        id: id,
        youtubeChannelId: youtubeChannelId,
        title: title,
        originalTitle: originalTitle,
        customTitle: customTitle,
        handle: handle,
        thumbnailUrl: thumbnailUrl,
        isActive: isActive,
        includeLive: includeLive,
        lastCheckedAt: lastCheckedAt,
        summaryCount: summaryCount,
        liveSummaryCount: liveSummaryCount,
      );
}
