import '../../domain/entities/summary.dart';
import '../../domain/repositories/summary_repository.dart';
import '../datasources/summary_remote_data_source.dart';

class SummaryRepositoryImpl implements SummaryRepository {
  SummaryRepositoryImpl(this._remote);
  final SummaryRemoteDataSource _remote;

  @override
  Future<SummaryDetail> getSummary(String videoId) async =>
      (await _remote.getSummary(videoId)).toEntity();

  @override
  Future<SummaryDetail> updateSummary(String videoId,
          {bool? isRead, bool? isBookmarked}) async =>
      (await _remote.patchSummary(videoId,
              isRead: isRead, isBookmarked: isBookmarked))
          .toEntity();

  @override
  Future<void> deleteSummary(String videoId) => _remote.deleteSummary(videoId);
}
