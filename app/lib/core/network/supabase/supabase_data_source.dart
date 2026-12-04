import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../features/channels/data/models/channel_dto.dart';
import '../../../features/queue/data/models/queue_dto.dart';
import '../../../features/summary/data/models/summary_dto.dart';
import '../../../features/summary/domain/entities/summary.dart';
import '../../../features/youtube/data/models/youtube_dto.dart';
import '../../../features/youtube/domain/entities/youtube.dart';
import '../../error/failure.dart';
import '../app_backend.dart';
import 'feed_cursor.dart';
import 'supabase_errors.dart';

/// Supabase(Postgres + Edge Function) 구현. docs/api.md의 계약을 그대로 만족한다.
///
/// 읽기·수정은 RLS가 적용된 `summary_feed` / `channel_list` 뷰와 테이블을 직접 조회하고,
/// 예약 추가는 Edge Function `intake`, YouTube 검색·영상 목록·채널 등록은 `youtube`를 호출한다.
class SupabaseDataSource implements AppBackend {
  SupabaseDataSource(this._client);
  final SupabaseClient _client;

  static const _listColumns = 'video_id,youtube_video_id,title,channel_title,'
      'thumbnail_url,duration_sec,published_at,is_live_archive,tldr,'
      'content_type,enriched,is_read,is_bookmarked,created_at,uploaded_sort_at';

  // ---- summaries ----
  @override
  Future<SummaryPageDto> listSummaries({
    int limit = 20,
    String? cursor,
    String? channelId,
    bool? bookmarked,
    bool? unread,
    SummarySort sort = SummarySort.summarized,
    bool? live,
  }) =>
      guardSupabase(() async {
        final size = limit.clamp(1, 50);
        final column = sortColumn(sort);
        var q = _client.from('summary_feed').select(_listColumns);
        if (channelId != null) q = q.eq('channel_id', channelId);
        if (bookmarked == true) q = q.eq('is_bookmarked', true);
        if (unread == true) q = q.eq('is_read', false);
        if (live != null) q = q.eq('is_live_archive', live);
        final decoded = FeedCursor.tryDecode(cursor);
        if (cursor != null && decoded == null) {
          throw const InvalidRequestFailure('페이지 커서가 올바르지 않습니다.');
        }
        if (decoded != null && decoded.column != column) {
          throw const InvalidRequestFailure('정렬이 바뀌어 커서를 쓸 수 없습니다.');
        }
        if (decoded != null) q = q.or(decoded.toOrFilter());
        final rows = await q
            .order(column, ascending: false)
            .order('video_id', ascending: false)
            .limit(size + 1);
        return mapSummaryPage(rows, size, column: column);
      });

  @override
  Future<SummaryDetailDto> getSummary(String videoId) =>
      guardSupabase(() => _fetchDetail(videoId));

  Future<SummaryDetailDto> _fetchDetail(String videoId) async {
    final row = await _client
        .from('summary_feed')
        .select()
        .eq('video_id', videoId)
        .maybeSingle();
    if (row == null) throw const NotFoundFailure('요약을 찾을 수 없습니다.');
    return SummaryDetailDto.fromJson(row);
  }

  @override
  Future<SummaryDetailDto> patchSummary(String videoId,
          {bool? isRead, bool? isBookmarked}) =>
      guardSupabase(() async {
        final patch = <String, dynamic>{
          if (isRead != null) 'is_read': isRead,
          if (isBookmarked != null) 'is_bookmarked': isBookmarked,
        };
        if (patch.isNotEmpty) {
          final updated = await _client
              .from('summaries')
              .update(patch)
              .eq('video_id', videoId)
              .select('video_id');
          if (updated.isEmpty) {
            throw const NotFoundFailure('요약을 찾을 수 없습니다.');
          }
        }
        return _fetchDetail(videoId);
      });

  @override
  Future<void> deleteSummary(String videoId) => guardSupabase(() async {
        final deleted = await _client
            .from('summaries')
            .delete()
            .eq('video_id', videoId)
            .select('video_id');
        if (deleted.isEmpty) throw const NotFoundFailure('요약을 찾을 수 없습니다.');
      });

  // ---- queue ----
  @override
  Future<QueueListDto> listQueue({Set<String>? statuses}) =>
      guardSupabase(() async {
        final wanted = (statuses == null || statuses.isEmpty)
            ? const {'pending', 'processing', 'failed'}
            : statuses;
        final rows = await _client
            .from('share_requests')
            .select()
            .inFilter('status', wanted.toList())
            .order('created_at', ascending: false);
        final pending = await _client
            .from('share_requests')
            .select('id')
            .eq('status', 'pending');
        return QueueListDto(
          items: rows.map(QueueItemDto.fromJson).toList(),
          pendingCount: pending.length,
        );
      });

  @override
  Future<EnqueueResultDto> enqueue(
          {required String url, required String kind}) =>
      guardSupabase(() async {
        final token = _client.auth.currentSession?.accessToken;
        if (token == null) throw const UnauthorizedFailure();
        final res = await _client.functions.invoke(
          'intake',
          method: HttpMethod.post,
          headers: {'Authorization': 'Bearer $token'},
          body: {'url': url, 'kind': kind},
        );
        var data = res.data;
        if (data is String) data = jsonDecode(data);
        if (data is! Map<String, dynamic>) {
          throw const FormatException('JSON 객체가 아닙니다');
        }
        return EnqueueResultDto.fromJson(data);
      });

  @override
  Future<void> cancel(String id) => guardSupabase(() async {
        final deleted = await _client
            .from('share_requests')
            .delete()
            .eq('id', id)
            .eq('status', 'pending')
            .select('id');
        if (deleted.isEmpty) {
          throw const ConflictFailure('대기 중인 예약만 취소할 수 있어요.');
        }
      });

  // ---- channels ----
  @override
  Future<List<ChannelDto>> listChannels() => guardSupabase(() async {
        final rows = await _client
            .from('channel_list')
            .select()
            .order('title', ascending: true);
        return rows.map(ChannelDto.fromJson).toList();
      });

  @override
  Future<ChannelDto> setActive(String id, bool isActive) =>
      updateChannel(id, isActive: isActive);

  @override
  Future<ChannelDto> updateChannel(
    String id, {
    bool? isActive,
    bool? includeLive,
    String? customTitle,
  }) =>
      guardSupabase(() async {
        final patch = channelPatch(
            isActive: isActive,
            includeLive: includeLive,
            customTitle: customTitle);
        if (patch.isNotEmpty) {
          final updated = await _client
              .from('channels')
              .update(patch)
              .eq('id', id)
              .select('id');
          if (updated.isEmpty) {
            throw const NotFoundFailure('채널을 찾을 수 없습니다.');
          }
        }
        final row = await _client
            .from('channel_list')
            .select()
            .eq('id', id)
            .maybeSingle();
        if (row == null) throw const NotFoundFailure('채널을 찾을 수 없습니다.');
        return ChannelDto.fromJson(row);
      });

  @override
  Future<void> deleteChannel(String id) => guardSupabase(() async {
        final deleted =
            await _client.from('channels').delete().eq('id', id).select('id');
        if (deleted.isEmpty) throw const NotFoundFailure('채널을 찾을 수 없습니다.');
      });

  // ---- YouTube (Edge Function `youtube`) ----
  Future<Map<String, dynamic>> _youtube(Map<String, dynamic> body) async {
    final token = _client.auth.currentSession?.accessToken;
    if (token == null) throw const UnauthorizedFailure();
    final res = await _client.functions.invoke(
      'youtube',
      method: HttpMethod.post,
      headers: {'Authorization': 'Bearer $token'},
      body: body,
    );
    var data = res.data;
    if (data is String) data = jsonDecode(data);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('JSON 객체가 아닙니다');
    }
    return data;
  }

  @override
  Future<List<ChannelSearchResult>> searchChannels(String query) =>
      guardSupabase(() async => channelSearchFromJson(
          await _youtube({'action': 'search_channels', 'q': query})));

  @override
  Future<YoutubeVideoPage> channelVideos(
    String youtubeChannelId, {
    required YoutubeVideoFilter filter,
    String? pageToken,
  }) =>
      guardSupabase(() async => youtubeVideoPageFromJson(await _youtube({
            'action': 'channel_videos',
            'channel_id': youtubeChannelId,
            'filter': filter.name,
            if (pageToken != null) 'page_token': pageToken,
          })));

  @override
  Future<AddChannelResult> addChannel(String youtubeChannelId,
          {required bool autoCollect}) =>
      guardSupabase(() async => addChannelResultFromJson(await _youtube({
            'action': 'add_channel',
            'channel_id': youtubeChannelId,
            'auto_collect': autoCollect,
          })));
}

/// 정렬 → `summary_feed` 정렬 컬럼.
String sortColumn(SummarySort sort) => switch (sort) {
      SummarySort.summarized => FeedCursor.createdAtColumn,
      SummarySort.uploaded => FeedCursor.uploadedColumn,
    };

/// 채널 수정 값. 별칭은 앞뒤 공백을 지우고, 비어 있으면 null(원래 이름)로 되돌린다.
Map<String, dynamic> channelPatch({
  bool? isActive,
  bool? includeLive,
  String? customTitle,
}) {
  final title = customTitle?.trim();
  if (title != null && title.length > 80) {
    throw const InvalidRequestFailure('채널 이름은 80자 이하로 입력하세요.');
  }
  return {
    if (isActive != null) 'is_active': isActive,
    if (includeLive != null) 'include_live': includeLive,
    if (customTitle != null) 'custom_title': title!.isEmpty ? null : title,
  };
}

/// `limit + 1`개를 조회한 행에서 한 페이지와 다음 커서를 만든다.
SummaryPageDto mapSummaryPage(List<Map<String, dynamic>> rows, int size,
    {String column = FeedCursor.createdAtColumn}) {
  final hasMore = rows.length > size;
  final page = hasMore ? rows.sublist(0, size) : rows;
  String? next;
  if (hasMore) {
    final last = page.last;
    next = FeedCursor(
      createdAt: last[column] as String,
      videoId: last['video_id'] as String,
      column: column,
    ).encode();
  }
  return SummaryPageDto(
    items: page.map(SummaryListItemDto.fromJson).toList(),
    nextCursor: next,
  );
}
