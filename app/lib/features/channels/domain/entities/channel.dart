class Channel {
  const Channel({
    required this.id,
    required this.youtubeChannelId,
    required this.title,
    this.handle,
    this.thumbnailUrl,
    required this.isActive,
    this.lastCheckedAt,
    this.summaryCount = 0,
  });

  final String id;
  final String youtubeChannelId;
  final String title;
  final String? handle;
  final String? thumbnailUrl;
  final bool isActive;
  final DateTime? lastCheckedAt;
  final int summaryCount;

  Channel copyWith({bool? isActive}) => Channel(
        id: id,
        youtubeChannelId: youtubeChannelId,
        title: title,
        handle: handle,
        thumbnailUrl: thumbnailUrl,
        isActive: isActive ?? this.isActive,
        lastCheckedAt: lastCheckedAt,
        summaryCount: summaryCount,
      );
}
