import '../../domain/entities/summary.dart';
import '../models/summary_dto.dart';

/// 요약 원격 데이터 소스. Supabase / 가짜 구현으로 교체 가능.
abstract interface class SummaryRemoteDataSource {
  Future<SummaryPageDto> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
    SummarySort sort = SummarySort.summarized,

    /// true면 라이브 다시보기만, false면 일반 영상만, null이면 전체.
    bool? live,
  });

  Future<SummaryDetailDto> getSummary(String videoId);

  Future<SummaryDetailDto> patchSummary(
    String videoId, {
    bool? isRead,
    bool? isBookmarked,
  });

  /// 요약 삭제. 삭제된 영상은 자동 수집이 다시 요약하지 않는다.
  Future<void> deleteSummary(String videoId);
}
