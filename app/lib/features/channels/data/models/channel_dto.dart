import '../../domain/entities/channel.dart';

class ChannelDto {
  const ChannelDto({
    required this.id,
    required this.youtubeChannelId,
    required this.title,
    this.handle,
    this.thumbnailUrl,
    required this.isActive,
    this.lastCheckedAt,
    this.summaryCount = 0,
  });

  factory ChannelDto.fromJson(Map<String, dynamic> json) => ChannelDto(
        id: json['id'] as String,
        youtubeChannelId: json['youtube_channel_id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        handle: json['handle'] as String?,
        thumbnailUrl: json['thumbnail_url'] as String?,
        isActive: json['is_active'] as bool? ?? true,
        lastCheckedAt:
            DateTime.tryParse(json['last_checked_at'] as String? ?? ''),
        summaryCount: (json['summary_count'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String youtubeChannelId;
  final String title;
  final String? handle;
  final String? thumbnailUrl;
  final bool isActive;
  final DateTime? lastCheckedAt;
  final int summaryCount;

  Channel toEntity() => Channel(
        id: id,
        youtubeChannelId: youtubeChannelId,
        title: title,
        handle: handle,
        thumbnailUrl: thumbnailUrl,
        isActive: isActive,
        lastCheckedAt: lastCheckedAt,
        summaryCount: summaryCount,
      );
}
