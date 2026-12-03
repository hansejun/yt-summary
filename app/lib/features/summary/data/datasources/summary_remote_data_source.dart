import '../models/summary_dto.dart';

/// 요약 원격 데이터 소스. Supabase / 가짜 구현으로 교체 가능.
abstract interface class SummaryRemoteDataSource {
  Future<SummaryPageDto> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
  });

  Future<SummaryDetailDto> getSummary(String videoId);

  Future<SummaryDetailDto> patchSummary(
    String videoId, {
    bool? isRead,
    bool? isBookmarked,
  });
}
