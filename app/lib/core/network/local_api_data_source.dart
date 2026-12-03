import 'package:dio/dio.dart';

import '../../features/channels/data/models/channel_dto.dart';
import '../../features/queue/data/models/queue_dto.dart';
import '../../features/summary/data/models/summary_dto.dart';
import 'api_client.dart';
import 'app_backend.dart';

/// `ytsum serve` 로컬 API 구현 (docs/api.md 기준).
///
/// 나중에 Supabase 구현체를 추가하고 DI(backendProvider)만 교체하면 된다.
class LocalApiDataSource implements AppBackend {
  LocalApiDataSource(this._dio);
  final Dio _dio;

  Map<String, dynamic> _map(Response<dynamic> r) {
    final data = r.data;
    if (data is Map<String, dynamic>) return data;
    throw const FormatException('JSON 객체가 아닙니다');
  }

  // ---- summaries ----
  @override
  Future<SummaryPageDto> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
  }) =>
      guardApi(() async {
        final r = await _dio.get('/summaries', queryParameters: {
          'limit': limit,
          if (cursor != null) 'cursor': cursor,
          if (channelId != null) 'channel_id': channelId,
          if (bookmarked == true) 'bookmarked': 'true',
          if (unread == true) 'unread': 'true',
        });
        return SummaryPageDto.fromJson(_map(r));
      });

  @override
  Future<SummaryDetailDto> getSummary(String videoId) => guardApi(() async {
        final r = await _dio.get('/summaries/$videoId');
        return SummaryDetailDto.fromJson(_map(r));
      });

  @override
  Future<SummaryDetailDto> patchSummary(String videoId,
          {bool? isRead, bool? isBookmarked}) =>
      guardApi(() async {
        final r = await _dio.patch('/summaries/$videoId', data: {
          if (isRead != null) 'is_read': isRead,
          if (isBookmarked != null) 'is_bookmarked': isBookmarked,
        });
        return SummaryDetailDto.fromJson(_map(r));
      });

  // ---- queue ----
  @override
  Future<QueueListDto> listQueue({Set<String>? statuses}) => guardApi(() async {
        final r = await _dio.get('/queue', queryParameters: {
          if (statuses != null && statuses.isNotEmpty)
            'status': statuses.join(','),
        });
        return QueueListDto.fromJson(_map(r));
      });

  @override
  Future<EnqueueResultDto> enqueue({required String url, required String kind}) =>
      guardApi(() async {
        final r = await _dio.post('/queue', data: {'url': url, 'kind': kind});
        return EnqueueResultDto.fromJson(_map(r));
      });

  @override
  Future<void> cancel(String id) => guardApi(() async {
        await _dio.delete('/queue/$id');
      });

  // ---- channels ----
  @override
  Future<List<ChannelDto>> listChannels() => guardApi(() async {
        final r = await _dio.get('/channels');
        return ((_map(r)['items'] as List?) ?? const [])
            .map((e) => ChannelDto.fromJson(e as Map<String, dynamic>))
            .toList();
      });

  @override
  Future<ChannelDto> setActive(String id, bool isActive) => guardApi(() async {
        final r =
            await _dio.patch('/channels/$id', data: {'is_active': isActive});
        return ChannelDto.fromJson(_map(r));
      });

  @override
  Future<void> deleteChannel(String id) => guardApi(() async {
        await _dio.delete('/channels/$id');
      });
}
