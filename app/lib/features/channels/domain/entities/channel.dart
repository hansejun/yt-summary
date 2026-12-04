class Channel {
  const Channel({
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

  final String id;
  final String youtubeChannelId;

  /// 표시 이름 (별칭이 있으면 별칭).
  final String title;

  /// YouTube 원래 채널명.
  final String? originalTitle;

  /// 사용자가 지정한 별칭 (없으면 null).
  final String? customTitle;
  final String? handle;
  final String? thumbnailUrl;
  final bool isActive;

  /// 켜면 자동 수집에서 라이브 다시보기도 대기열에 넣는다.
  final bool includeLive;
  final DateTime? lastCheckedAt;
  final int summaryCount;
  final int liveSummaryCount;

  int get videoSummaryCount => summaryCount - liveSummaryCount;
  bool get hasCustomTitle => customTitle != null && customTitle!.isNotEmpty;

  Channel copyWith({
    bool? isActive,
    bool? includeLive,
    String? customTitle,
    bool clearCustomTitle = false,
  }) {
    final nextCustom = clearCustomTitle ? null : (customTitle ?? this.customTitle);
    return Channel(
      id: id,
      youtubeChannelId: youtubeChannelId,
      title: nextCustom ?? originalTitle ?? title,
      originalTitle: originalTitle,
      customTitle: nextCustom,
      handle: handle,
      thumbnailUrl: thumbnailUrl,
      isActive: isActive ?? this.isActive,
      includeLive: includeLive ?? this.includeLive,
      lastCheckedAt: lastCheckedAt,
      summaryCount: summaryCount,
      liveSummaryCount: liveSummaryCount,
    );
  }
}
