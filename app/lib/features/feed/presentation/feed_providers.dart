import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../../../core/config/app_config.dart';
import '../../summary/domain/entities/summary.dart';

/// 피드 조회 조건 (값 비교 가능).
class FeedQuery {
  const FeedQuery(
      {this.channelId, this.bookmarked = false, this.unread = false});

  final String? channelId;
  final bool bookmarked;
  final bool unread;

  @override
  bool operator ==(Object other) =>
      other is FeedQuery &&
      other.channelId == channelId &&
      other.bookmarked == bookmarked &&
      other.unread == unread;

  @override
  int get hashCode => Object.hash(channelId, bookmarked, unread);
}

class FeedState {
  const FeedState({
    required this.items,
    this.nextCursor,
    this.isLoadingMore = false,
    this.loadMoreFailed = false,
  });

  final List<SummaryListItem> items;
  final String? nextCursor;
  final bool isLoadingMore;
  final bool loadMoreFailed;

  bool get hasMore => nextCursor != null;

  FeedState copyWith({
    List<SummaryListItem>? items,
    String? nextCursor,
    bool clearCursor = false,
    bool? isLoadingMore,
    bool? loadMoreFailed,
  }) =>
      FeedState(
        items: items ?? this.items,
        nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
      );
}

/// 카드에 덧씌우는 읽음/북마크 상태 (상세 화면에서 변경 시 목록에 즉시 반영).
class SummaryFlags {
  const SummaryFlags({this.isRead, this.isBookmarked});
  final bool? isRead;
  final bool? isBookmarked;

  SummaryFlags merge({bool? isRead, bool? isBookmarked}) => SummaryFlags(
        isRead: isRead ?? this.isRead,
        isBookmarked: isBookmarked ?? this.isBookmarked,
      );
}

class SummaryFlagsNotifier extends Notifier<Map<String, SummaryFlags>> {
  @override
  Map<String, SummaryFlags> build() => const {};

  void apply(String videoId, {bool? isRead, bool? isBookmarked}) {
    final current = state[videoId] ?? const SummaryFlags();
    state = {
      ...state,
      videoId: current.merge(isRead: isRead, isBookmarked: isBookmarked),
    };
  }
}

final summaryFlagsProvider =
    NotifierProvider<SummaryFlagsNotifier, Map<String, SummaryFlags>>(
        SummaryFlagsNotifier.new);

/// 오버라이드가 적용된 항목.
SummaryListItem applyFlags(
    SummaryListItem item, Map<String, SummaryFlags> flags) {
  final f = flags[item.videoId];
  if (f == null) return item;
  return item.copyWith(isRead: f.isRead, isBookmarked: f.isBookmarked);
}

class FeedController extends FamilyAsyncNotifier<FeedState, FeedQuery> {
  @override
  Future<FeedState> build(FeedQuery arg) async {
    final page = await ref.watch(feedRepositoryProvider).listSummaries(
          limit: AppConfig.feedPageSize,
          channelId: arg.channelId,
          bookmarked: arg.bookmarked ? true : null,
          unread: arg.unread ? true : null,
        );
    return FeedState(items: page.items, nextCursor: page.nextCursor);
  }

  /// 다음 페이지 (next_cursor).
  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.isLoadingMore) return;
    state =
        AsyncData(current.copyWith(isLoadingMore: true, loadMoreFailed: false));
    try {
      final page = await ref.read(feedRepositoryProvider).listSummaries(
            limit: AppConfig.feedPageSize,
            cursor: current.nextCursor,
            channelId: arg.channelId,
            bookmarked: arg.bookmarked ? true : null,
            unread: arg.unread ? true : null,
          );
      final known = current.items.map((e) => e.videoId).toSet();
      state = AsyncData(FeedState(
        items: [
          ...current.items,
          ...page.items.where((e) => !known.contains(e.videoId)),
        ],
        nextCursor: page.nextCursor,
      ));
    } catch (_) {
      state = AsyncData(
          current.copyWith(isLoadingMore: false, loadMoreFailed: true));
    }
  }
}

final feedControllerProvider =
    AsyncNotifierProvider.family<FeedController, FeedState, FeedQuery>(
        FeedController.new);

/// 피드 채널 필터 선택 (null = 전체).
final feedChannelFilterProvider = StateProvider<String?>((ref) => null);
