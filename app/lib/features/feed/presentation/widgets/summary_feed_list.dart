import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../../summary/presentation/summary_providers.dart';
import '../feed_providers.dart';
import 'summary_card.dart';

/// 요약 삭제 확인 대화상자. 삭제하면 true.
Future<bool> confirmDeleteSummary(BuildContext context, String title) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('요약을 삭제할까요?'),
      content: Text('"$title" 요약이 삭제됩니다.\n'
          '자동 수집으로 다시 요약되지 않으며, 다시 공유하면 새로 요약할 수 있어요.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('삭제', style: TextStyle(color: ctx.colors.danger))),
      ],
    ),
  );
  return ok == true;
}

/// 요약 카드 목록 (당겨서 새로고침 + 무한 스크롤 + 로딩/빈/오류 상태).
/// 피드와 북마크 탭이 공용으로 사용한다.
class SummaryFeedList extends ConsumerStatefulWidget {
  const SummaryFeedList({
    super.key,
    required this.query,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptyMessage,
  });

  final FeedQuery query;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptyMessage;

  @override
  ConsumerState<SummaryFeedList> createState() => _SummaryFeedListState();
}

class _SummaryFeedListState extends ConsumerState<SummaryFeedList> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 480) {
      ref.read(feedControllerProvider(widget.query).notifier).loadMore();
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(feedControllerProvider(widget.query));
    try {
      await ref.read(feedControllerProvider(widget.query).future);
    } catch (_) {
      // 오류는 상태 화면에서 보여준다.
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(feedControllerProvider(widget.query));
    final flags = ref.watch(summaryFlagsProvider);

    final List<Widget> slivers = async.when(
      loading: () => [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
          sliver: SliverList.separated(
            itemCount: 5,
            separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.md),
            itemBuilder: (_, __) => const SummaryCardSkeleton(),
          ),
        ),
      ],
      error: (e, _) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: ErrorState(error: e, onRetry: _refresh),
        ),
      ],
      data: (state) {
        final items = visibleItems(state.items, flags);
        if (items.isEmpty) {
          return [
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: widget.emptyIcon,
                title: widget.emptyTitle,
                message: widget.emptyMessage,
              ),
            ),
          ];
        }
        return [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, i) {
                final item = applyFlags(items[i], flags);
                return Dismissible(
                  key: ValueKey('dismiss-${item.videoId}'),
                  direction: DismissDirection.endToStart,
                  background: _deleteBackground(context),
                  confirmDismiss: (_) => _delete(item.videoId, item.title),
                  child: SummaryCard(
                    key: ValueKey(item.videoId),
                    item: item,
                    onTap: () => context.push('/summary/${item.videoId}'),
                  ),
                );
              },
            ),
          ),
          SliverToBoxAdapter(child: _footer(state)),
        ];
      },
    );

    return RefreshIndicator(
      onRefresh: _refresh,
      color: context.colors.accent,
      backgroundColor: context.colors.surfaceAlt,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: slivers,
      ),
    );
  }

  /// 밀어서 삭제: 확인 후 서버에서 지운다. 실패하면 카드를 되돌린다.
  Future<bool> _delete(String videoId, String title) async {
    if (!await confirmDeleteSummary(context, title)) return false;
    try {
      await deleteSummary(ref, videoId);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('요약을 삭제했어요.')));
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
      }
      return false;
    }
  }

  Widget _deleteBackground(BuildContext context) {
    final c = context.colors;
    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: AppSpacing.xl),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.delete_outline_rounded, color: c.danger),
          const SizedBox(width: 6),
          Text('삭제',
              style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _footer(FeedState state) {
    if (state.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.only(bottom: AppSpacing.xl),
        child: Center(
          child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    if (state.loadMoreFailed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Center(
          child: TextButton.icon(
            onPressed: () => ref
                .read(feedControllerProvider(widget.query).notifier)
                .loadMore(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('불러오기 실패 · 다시 시도'),
          ),
        ),
      );
    }
    return const SizedBox(height: AppSpacing.md);
  }
}
