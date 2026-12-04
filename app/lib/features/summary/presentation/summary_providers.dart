import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../../channels/presentation/channels_providers.dart';
import '../../feed/presentation/feed_providers.dart';
import '../domain/entities/summary.dart';

/// 요약 상세. 열면 읽음 처리(PATCH is_read)한다.
class SummaryDetailController
    extends FamilyAsyncNotifier<SummaryDetail, String> {
  @override
  Future<SummaryDetail> build(String arg) async {
    final repo = ref.watch(summaryRepositoryProvider);
    var detail = await repo.getSummary(arg);
    if (!detail.isRead) {
      try {
        detail = await repo.updateSummary(arg, isRead: true);
      } catch (_) {
        // 읽음 처리 실패는 화면 표시에 영향을 주지 않는다.
        detail = detail.copyWith(isRead: true);
      }
    }
    ref.read(summaryFlagsProvider.notifier).apply(arg, isRead: true);
    return detail;
  }

  /// 북마크 토글 (낙관적 갱신, 실패 시 롤백 후 예외 전달).
  Future<void> toggleBookmark() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = !current.isBookmarked;
    state = AsyncData(current.copyWith(isBookmarked: next));
    ref.read(summaryFlagsProvider.notifier).apply(arg, isBookmarked: next);
    try {
      final updated = await ref
          .read(summaryRepositoryProvider)
          .updateSummary(arg, isBookmarked: next);
      state = AsyncData(updated);
    } catch (_) {
      state = AsyncData(current);
      ref
          .read(summaryFlagsProvider.notifier)
          .apply(arg, isBookmarked: current.isBookmarked);
      rethrow;
    } finally {
      // 북마크 탭은 구성원이 바뀌므로 다시 불러온다.
      for (final sort in SummarySort.values) {
        ref.invalidate(
            feedControllerProvider(FeedQuery(bookmarked: true, sort: sort)));
      }
    }
  }
}

/// 요약 삭제. 성공하면 목록에서 바로 숨기고 채널 요약 수를 다시 불러온다.
Future<void> deleteSummary(WidgetRef ref, String videoId) async {
  await ref.read(summaryRepositoryProvider).deleteSummary(videoId);
  ref.read(summaryFlagsProvider.notifier).apply(videoId, deleted: true);
  ref.invalidate(channelsControllerProvider);
}

final summaryDetailControllerProvider = AsyncNotifierProvider.family<
    SummaryDetailController,
    SummaryDetail,
    String>(SummaryDetailController.new);
