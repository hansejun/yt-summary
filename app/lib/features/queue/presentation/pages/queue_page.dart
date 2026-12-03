import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/queue.dart';
import '../queue_providers.dart';
import '../widgets/add_queue_sheet.dart';

/// 예약(대기열) 화면.
class QueuePage extends ConsumerWidget {
  const QueuePage({super.key});

  Future<void> _openAdd(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AddQueueSheet(
        onOpenSummary: (id) => context.push('/summary/$id'),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(queueControllerProvider);

    Future<void> refresh() async {
      ref.invalidate(queueControllerProvider);
      try {
        await ref.read(queueControllerProvider.future);
      } catch (_) {}
    }

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          AppPageHeader(
            title: '대기열',
            subtitle: '공유·예약한 영상과 채널',
            actions: [
              AppIconButton(
                icon: Icons.add_rounded,
                tooltip: '링크로 예약 추가',
                color: context.colors.accent,
                onPressed: () => _openAdd(context),
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: refresh,
              color: context.colors.accent,
              backgroundColor: context.colors.surfaceAlt,
              child: async.when(
                loading: () => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: List.generate(
                    4,
                    (_) => const Padding(
                      padding: EdgeInsets.only(bottom: AppSpacing.md),
                      child: _QueueSkeleton(),
                    ),
                  ),
                ),
                error: (e, _) => CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: ErrorState(error: e, onRetry: refresh),
                    ),
                  ],
                ),
                data: (list) => _QueueList(list: list),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueList extends ConsumerWidget {
  const _QueueList({required this.list});
  final QueueList list;

  Future<bool> _confirmCancel(BuildContext context, QueueItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('예약을 취소할까요?'),
        content: Text(item.title ?? item.url),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('유지')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('예약 취소', style: TextStyle(color: ctx.colors.danger)),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final pending = list.pendingCount;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
      children: [
        AppCard(
          color: pending > 0 ? c.accentSoft : c.surface,
          borderColor:
              pending > 0 ? c.accent.withValues(alpha: 0.35) : c.border,
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          child: Row(
            children: [
              Icon(
                pending > 0
                    ? Icons.schedule_send_rounded
                    : Icons.check_circle_outline_rounded,
                size: 20,
                color: pending > 0 ? c.accent : c.textTertiary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  pending > 0
                      ? '다음 ytsum sync 때 $pending개 처리 예정'
                      : '처리 대기 중인 예약이 없어요',
                  style: t.heading.copyWith(fontSize: 14.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (list.items.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.huge),
            child: EmptyState(
              icon: Icons.schedule_rounded,
              title: '대기열이 비어 있어요',
              message: '+ 버튼으로 링크를 붙여넣거나\nYouTube 공유 시트에서 예약하세요.',
            ),
          )
        else
          for (final item in list.items)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: _QueueTile(
                key: ValueKey(item.id),
                item: item,
                confirm: () => _confirmCancel(context, item),
                onCancelled: () async {
                  try {
                    await ref
                        .read(queueControllerProvider.notifier)
                        .cancel(item.id);
                    AppHaptics.light();
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(toFailure(e).message)));
                    }
                  }
                },
              ),
            ),
      ],
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    super.key,
    required this.item,
    required this.confirm,
    required this.onCancelled,
  });

  final QueueItem item;
  final Future<bool> Function() confirm;
  final VoidCallback onCancelled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;

    final (statusLabel, statusColor) = switch (item.status) {
      QueueStatus.pending => ('대기', c.warning),
      QueueStatus.processing => ('처리 중', c.accent),
      QueueStatus.done => ('완료', c.success),
      QueueStatus.failed => ('실패', c.danger),
    };

    final card = AppCard(
      onTap: item.canOpenSummary
          ? () => context.push('/summary/${item.videoId}')
          : null,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ThumbnailImage(
            url: item.thumbnailUrl,
            width: 88,
            height: 56,
            radius: AppRadii.sm,
            icon: item.kind == QueueKind.subscribe
                ? Icons.rss_feed_rounded
                : Icons.play_arrow_rounded,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title ?? item.url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.heading.copyWith(fontSize: 14.5, height: 1.3),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusChip(
                      label: statusLabel,
                      color: statusColor,
                      dot: item.status != QueueStatus.done,
                      icon: item.status == QueueStatus.done
                          ? Icons.check_rounded
                          : null,
                    ),
                    if (item.kind == QueueKind.subscribe)
                      StatusChip(
                          label: '채널 구독',
                          color: c.textSecondary,
                          icon: Icons.rss_feed_rounded),
                    Text(formatRelative(item.createdAt), style: t.caption),
                  ],
                ),
                if (item.status == QueueStatus.failed &&
                    item.error != null) ...[
                  const SizedBox(height: 6),
                  Text(item.error!,
                      style: t.caption.copyWith(color: c.danger, height: 1.4)),
                ],
              ],
            ),
          ),
          if (item.canOpenSummary)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 14),
              child: Icon(Icons.chevron_right_rounded, color: c.textTertiary),
            ),
        ],
      ),
    );

    if (!item.canCancel) return card;

    return Dismissible(
      key: ValueKey('dismiss-${item.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => confirm(),
      onDismissed: (_) => onCancelled(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.xl),
        decoration: BoxDecoration(
          color: c.danger.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: c.danger.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, color: c.danger, size: 20),
            const SizedBox(width: 6),
            Text('예약 취소',
                style: TextStyle(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                    fontSize: 13)),
          ],
        ),
      ),
      child: card,
    );
  }
}

class _QueueSkeleton extends StatelessWidget {
  const _QueueSkeleton();

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      padding: EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          SkeletonBox(width: 88, height: 56, radius: 8),
          SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(height: 14),
                SizedBox(height: 8),
                SkeletonBox(width: 70, height: 16, radius: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
