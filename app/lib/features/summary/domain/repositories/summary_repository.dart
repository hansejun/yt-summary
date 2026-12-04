import '../entities/summary.dart';

/// 요약 상세 조회/갱신.
abstract interface class SummaryRepository {
  Future<SummaryDetail> getSummary(String videoId);

  Future<SummaryDetail> updateSummary(
    String videoId, {
    bool? isRead,
    bool? isBookmarked,
  });

  Future<void> deleteSummary(String videoId);
}
