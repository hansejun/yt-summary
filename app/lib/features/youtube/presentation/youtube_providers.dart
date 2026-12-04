import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../../channels/presentation/channels_providers.dart';
import '../../queue/domain/entities/queue.dart';
import '../../queue/presentation/queue_providers.dart';
import '../domain/entities/youtube.dart';

/// 채널 검색 결과. 검색어가 같으면 다시 호출하지 않는다 (YouTube 검색 할당량 절약).
final channelSearchProvider = FutureProvider.autoDispose
    .family<List<ChannelSearchResult>, String>((ref, query) async {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return ref.watch(youtubeDataSourceProvider).searchChannels(q);
});

/// 채널 영상 목록 키.
class YoutubeVideosKey {
  const YoutubeVideosKey(this.youtubeChannelId, this.filter);
  final String youtubeChannelId;
  final YoutubeVideoFilter filter;

  @override
  bool operator ==(Object other) =>
      other is YoutubeVideosKey &&
      other.youtubeChannelId == youtubeChannelId &&
      other.filter == filter;

  @override
  int get hashCode => Object.hash(youtubeChannelId, filter);
}

class YoutubeVideosState {
  const YoutubeVideosState({
    required this.items,
    this.channel,
    this.nextPageToken,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<YoutubeVideo> items;
  final YoutubeChannelInfo? channel;
  final String? nextPageToken;
  final bool loadingMore;
  final Object? loadMoreError;

  bool get hasMore => nextPageToken != null;

  YoutubeVideosState copyWith({
    List<YoutubeVideo>? items,
    YoutubeChannelInfo? channel,
    String? nextPageToken,
    bool clearNext = false,
    bool? loadingMore,
    Object? loadMoreError,
    bool clearError = false,
  }) =>
      YoutubeVideosState(
        items: items ?? this.items,
        channel: channel ?? this.channel,
        nextPageToken: clearNext ? null : (nextPageToken ?? this.nextPageToken),
        loadingMore: loadingMore ?? this.loadingMore,
        loadMoreError: clearError ? null : (loadMoreError ?? this.loadMoreError),
      );
}

/// 채널의 YouTube 영상 목록 (페이지 단위로 더 불러오기, 예약 시 상태 갱신).
class YoutubeVideosController
    extends AutoDisposeFamilyAsyncNotifier<YoutubeVideosState, YoutubeVideosKey> {
  @override
  Future<YoutubeVideosState> build(YoutubeVideosKey arg) async {
    final page = await ref
        .watch(youtubeDataSourceProvider)
        .channelVideos(arg.youtubeChannelId, filter: arg.filter);
    return YoutubeVideosState(
      items: page.items,
      channel: page.channel,
      nextPageToken: page.nextPageToken,
    );
  }

  Future<void> loadMore() async {
    final s = state.valueOrNull;
    if (s == null || !s.hasMore || s.loadingMore) return;
    state = AsyncData(s.copyWith(loadingMore: true, clearError: true));
    try {
      final page = await ref.read(youtubeDataSourceProvider).channelVideos(
            arg.youtubeChannelId,
            filter: arg.filter,
            pageToken: s.nextPageToken,
          );
      final seen = s.items.map((e) => e.youtubeVideoId).toSet();
      state = AsyncData(s.copyWith(
        items: [...s.items, ...page.items.where((e) => !seen.contains(e.youtubeVideoId))],
        nextPageToken: page.nextPageToken,
        clearNext: page.nextPageToken == null,
        loadingMore: false,
      ));
    } catch (e) {
      state = AsyncData(s.copyWith(loadingMore: false, loadMoreError: e));
    }
  }

  void markState(String youtubeVideoId, YoutubeVideoState next) {
    final s = state.valueOrNull;
    if (s == null) return;
    state = AsyncData(s.copyWith(items: [
      for (final v in s.items)
        v.youtubeVideoId == youtubeVideoId ? v.withState(next) : v,
    ]));
  }

  void markRegistered(RegisteredRef ref) {
    final s = state.valueOrNull;
    final ch = s?.channel;
    if (s == null || ch == null) return;
    state = AsyncData(s.copyWith(
      channel: YoutubeChannelInfo(
        youtubeChannelId: ch.youtubeChannelId,
        title: ch.title,
        handle: ch.handle,
        thumbnailUrl: ch.thumbnailUrl,
        registered: ref,
      ),
    ));
  }
}

final youtubeVideosProvider = AsyncNotifierProvider.autoDispose
    .family<YoutubeVideosController, YoutubeVideosState, YoutubeVideosKey>(
        YoutubeVideosController.new);

/// 채널 등록 후 채널 목록을 새로 고친다.
Future<AddChannelResult> addYoutubeChannel(
  WidgetRef ref,
  String youtubeChannelId, {
  required bool autoCollect,
}) async {
  final result = await ref
      .read(youtubeDataSourceProvider)
      .addChannel(youtubeChannelId, autoCollect: autoCollect);
  ref.invalidate(channelsControllerProvider);
  return result;
}

/// 영상 하나를 요약 예약한다.
///
/// 채널이 아직 등록되지 않았으면 먼저 **자동 수집 없이** 등록해, 요약이 채널에 묶이게 한다.
/// 반환: 예약 결과.
Future<EnqueueResult> queueYoutubeVideo(
  WidgetRef ref, {
  required String youtubeChannelId,
  required bool channelRegistered,
  required YoutubeVideo video,
}) async {
  if (!channelRegistered) {
    await addYoutubeChannel(ref, youtubeChannelId, autoCollect: false);
  }
  return ref
      .read(queueControllerProvider.notifier)
      .enqueue(video.url, QueueKind.summarize);
}

/// 예약 결과 → 목록에 표시할 상태.
YoutubeVideoState stateAfterEnqueue(EnqueueOutcome outcome) => switch (outcome) {
      EnqueueOutcome.alreadySummarized => YoutubeVideoState.summarized,
      _ => YoutubeVideoState.queued,
    };
