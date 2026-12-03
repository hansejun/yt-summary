import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../feed_providers.dart';
import 'summary_card.dart';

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
        if (state.items.isEmpty) {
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
              itemCount: state.items.length,
              separatorBuilder: (_, __) =>
                  const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, i) {
                final item = applyFlags(state.items[i], flags);
                return SummaryCard(
                  key: ValueKey(item.videoId),
                  item: item,
                  onTap: () => context.push('/summary/${item.videoId}'),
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
