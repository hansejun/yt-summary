import '../../../summary/data/datasources/summary_remote_data_source.dart';
import '../../../summary/domain/entities/summary.dart';
import '../../domain/repositories/feed_repository.dart';

class FeedRepositoryImpl implements FeedRepository {
  FeedRepositoryImpl(this._remote);
  final SummaryRemoteDataSource _remote;

  @override
  Future<SummaryPage> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
    SummarySort sort = SummarySort.summarized,
    bool? live,
  }) async =>
      (await _remote.listSummaries(
        limit: limit,
        cursor: cursor,
        channelId: channelId,
        bookmarked: bookmarked,
        unread: unread,
        sort: sort,
        live: live,
      ))
          .toEntity();
}
