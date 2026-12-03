import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/channel.dart';
import '../channels_providers.dart';

/// 채널 관리: 활성 토글 / 삭제.
class ChannelsPage extends ConsumerWidget {
  const ChannelsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(channelsControllerProvider);

    Future<void> refresh() async {
      ref.invalidate(channelsControllerProvider);
      try {
        await ref.read(channelsControllerProvider.future);
      } catch (_) {}
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('채널 관리'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: async.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: List.generate(
              3,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: AppSpacing.md),
                child: AppCard(child: SkeletonBox(height: 40, radius: 10)),
              ),
            ),
          ),
          error: (e, _) => CustomScrollView(slivers: [
            SliverFillRemaining(
                hasScrollBody: false,
                child: ErrorState(error: e, onRetry: refresh)),
          ]),
          data: (channels) => channels.isEmpty
              ? CustomScrollView(slivers: const [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.tv_off_rounded,
                      title: '등록된 채널이 없어요',
                      message: '대기열에서 "채널 구독"으로 추가할 수 있어요.',
                    ),
                  ),
                ])
              : ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  itemCount: channels.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, i) =>
                      _ChannelTile(channel: channels[i]),
                ),
        ),
      ),
    );
  }
}

class _ChannelTile extends ConsumerWidget {
  const _ChannelTile({required this.channel});
  final Channel channel;

  Future<void> _run(BuildContext context, Future<void> Function() body) async {
    try {
      await body();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('채널을 삭제할까요?'),
        content:
            Text('"${channel.title}" 채널 연결만 해제되며, 이미 만들어진 영상과 요약은 그대로 남습니다.'),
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
    if (ok == true && context.mounted) {
      await _run(
          context,
          () =>
              ref.read(channelsControllerProvider.notifier).delete(channel.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final sub = <String>[
      if (channel.handle != null) channel.handle!,
      '요약 ${channel.summaryCount}개',
    ].join(' · ');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: channel.isActive ? AppAccent.gradient : null,
              color: channel.isActive ? null : c.surfaceAlt,
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
            child: Text(
              channel.title.isEmpty ? '?' : channel.title.characters.first,
              style: TextStyle(
                  color: channel.isActive ? Colors.white : c.textTertiary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(channel.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.heading.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                Text(sub, style: t.caption),
                Text(
                  channel.lastCheckedAt == null
                      ? '아직 확인 전'
                      : '마지막 확인 ${formatRelative(channel.lastCheckedAt)}',
                  style: t.caption.copyWith(fontSize: 11.5),
                ),
              ],
            ),
          ),
          Switch(
            value: channel.isActive,
            onChanged: (v) {
              AppHaptics.selection();
              _run(
                  context,
                  () => ref
                      .read(channelsControllerProvider.notifier)
                      .setActive(channel.id, v));
            },
          ),
          IconButton(
            tooltip: '채널 삭제',
            onPressed: () => _confirmDelete(context, ref),
            icon: Icon(Icons.delete_outline_rounded,
                size: 20, color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}
