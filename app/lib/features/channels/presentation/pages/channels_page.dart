import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../domain/entities/channel.dart';
import '../channels_providers.dart';
import '../widgets/channel_avatar.dart';

/// 채널 탭: 구독 채널 목록. 누르면 채널 상세(일반/라이브 요약, 설정)로 이동한다.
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

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          AppPageHeader(
            title: '채널',
            subtitle: '구독 채널과 자동 수집 설정',
            actions: [
              AppIconButton(
                key: const ValueKey('channels-search'),
                icon: Icons.search_rounded,
                tooltip: 'YouTube 채널 검색',
                onPressed: () => context.push('/channels/search'),
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: refresh,
              color: context.colors.accent,
              child: async.when(
                loading: () => ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: List.generate(
                    3,
                    (_) => const Padding(
                      padding: EdgeInsets.only(bottom: AppSpacing.md),
                      child:
                          AppCard(child: SkeletonBox(height: 40, radius: 10)),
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
                            title: '구독 중인 채널이 없어요',
                            message:
                                '오른쪽 위 검색으로 YouTube 채널을 찾아 추가하거나\n채널 페이지를 공유해 "이 채널 구독"을 누르세요.',
                          ),
                        ),
                      ])
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(AppSpacing.lg,
                            AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
                        itemCount: channels.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(height: AppSpacing.md),
                        itemBuilder: (context, i) =>
                            _ChannelTile(channel: channels[i]),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelTile extends ConsumerWidget {
  const _ChannelTile({required this.channel});
  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final counts = <String>[
      '요약 ${channel.videoSummaryCount}',
      if (channel.liveSummaryCount > 0) '라이브 ${channel.liveSummaryCount}',
    ].join(' · ');
    return AppCard(
      key: ValueKey('channel-${channel.id}'),
      onTap: () => context.push('/channel/${channel.id}'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      child: Row(
        children: [
          ChannelAvatar(channel: channel),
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
                Text(
                  [
                    if (channel.handle != null) channel.handle!,
                    counts,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusChip(
                      label: channel.isActive ? '자동 수집' : '수집 중지',
                      color: channel.isActive ? c.success : c.textTertiary,
                      dot: true,
                    ),
                    if (channel.includeLive)
                      StatusChip(label: '라이브 포함', color: c.danger, dot: true),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.textTertiary),
        ],
      ),
    );
  }
}

/// 채널 작업 공통: 실패하면 스낵바로 알린다.
Future<bool> runChannelAction(
    BuildContext context, Future<void> Function() body) async {
  try {
    await body();
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
    }
    return false;
  }
}
