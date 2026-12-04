import '../../../summary/domain/entities/summary.dart';

/// 요약 목록 조회 (피드/북마크 공용).
abstract interface class FeedRepository {
  Future<SummaryPage> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
    SummarySort sort = SummarySort.summarized,
    bool? live,
  });
}
