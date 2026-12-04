import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/utils/formatters.dart';
import '../../../feed/presentation/feed_providers.dart';
import '../../../feed/presentation/widgets/sort_button.dart';
import '../../../feed/presentation/widgets/summary_feed_list.dart';
import '../../domain/entities/channel.dart';
import '../channels_providers.dart';
import '../widgets/channel_avatar.dart';
import 'channels_page.dart';

/// 채널 상세: 수집 설정(자동 수집·라이브 포함), 이름 변경, 일반/라이브 요약 내부 탭.
class ChannelDetailPage extends ConsumerWidget {
  const ChannelDetailPage({super.key, required this.channelId});

  final String channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(channelsControllerProvider);
    final channel = ref.watch(channelByIdProvider(channelId));

    Widget scaffold({required Widget body, Channel? ch}) => Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Text(ch?.title ?? '채널'),
            actions: [
              if (ch != null)
                IconButton(
                  key: const ValueKey('channel-browse-youtube'),
                  tooltip: 'YouTube 영상 골라 요약',
                  icon: const Icon(Icons.video_library_outlined),
                  onPressed: () => context.push(Uri(
                    path: '/yt/${ch.youtubeChannelId}',
                    queryParameters: {'title': ch.title},
                  ).toString()),
                ),
              if (ch != null)
                PopupMenuButton<String>(
                  key: const ValueKey('channel-menu'),
                  icon: const Icon(Icons.more_horiz_rounded),
                  onSelected: (v) => switch (v) {
                    'rename' => _rename(context, ref, ch),
                    'delete' => _delete(context, ref, ch),
                    _ => null,
                  },
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'rename',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('이름 변경'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.delete_outline_rounded,
                            color: ctx.colors.danger),
                        title: Text('채널 삭제',
                            style: TextStyle(color: ctx.colors.danger)),
                      ),
                    ),
                  ],
                ),
              const SizedBox(width: 4),
            ],
          ),
          body: body,
        );

    if (channel == null) {
      return scaffold(
        body: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ErrorState(
              error: e,
              onRetry: () => ref.invalidate(channelsControllerProvider)),
          data: (_) => const EmptyState(
            icon: Icons.tv_off_rounded,
            title: '채널을 찾을 수 없어요',
            message: '삭제되었거나 목록이 바뀌었어요.',
          ),
        ),
      );
    }

    final sort = ref.watch(summarySortProvider);
    return DefaultTabController(
      length: 2,
      child: scaffold(
        ch: channel,
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
              child: _SettingsCard(channel: channel),
            ),
            const SizedBox(height: AppSpacing.sm),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Row(
                children: [
                  Expanded(
                    child: TabBar(
                      key: const ValueKey('channel-tabs'),
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      dividerColor: Colors.transparent,
                      labelColor: context.colors.accent,
                      unselectedLabelColor: context.colors.textSecondary,
                      indicatorColor: context.colors.accent,
                      labelStyle: const TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700),
                      tabs: [
                        Tab(text: '일반 영상 ${channel.videoSummaryCount}'),
                        Tab(text: '라이브 ${channel.liveSummaryCount}'),
                      ],
                    ),
                  ),
                  const SortButton(),
                ],
              ),
            ),
            Divider(height: 1, color: context.colors.border),
            Expanded(
              child: TabBarView(
                children: [
                  SummaryFeedList(
                    query: FeedQuery(
                        channelId: channel.id, live: false, sort: sort),
                    emptyIcon: Icons.video_library_outlined,
                    emptyTitle: '일반 영상 요약이 없어요',
                    emptyMessage: '새 영상이 올라오면 ytsum sync 때 요약돼요.',
                  ),
                  SummaryFeedList(
                    query:
                        FeedQuery(channelId: channel.id, live: true, sort: sort),
                    emptyIcon: Icons.sensors_rounded,
                    emptyTitle: '라이브 요약이 없어요',
                    emptyMessage: channel.includeLive
                        ? '라이브가 끝나면 다음 sync 때 요약돼요.'
                        : '위에서 "라이브도 대기열에 넣기"를 켜면\n라이브 다시보기도 요약돼요.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Channel ch) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(channel: ch),
    );
    if (name == null || !context.mounted) return;
    final ok = await runChannelAction(context,
        () => ref.read(channelsControllerProvider.notifier).rename(ch.id, name));
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(name.trim().isEmpty
              ? '원래 이름으로 되돌렸어요.'
              : '채널 이름을 바꿨어요.')));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Channel ch) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('채널을 삭제할까요?'),
        content: Text(
            '"${ch.title}" 구독이 해제됩니다. 이미 만들어진 요약은 피드에 그대로 남아요.'),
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
    if (ok != true || !context.mounted) return;
    final nav = Navigator.of(context);
    final done = await runChannelAction(context,
        () => ref.read(channelsControllerProvider.notifier).delete(ch.id));
    if (done) nav.maybePop();
  }
}

/// 채널 머리 정보 + 수집 토글 2개.
class _SettingsCard extends ConsumerWidget {
  const _SettingsCard({required this.channel});
  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final notifier = ref.read(channelsControllerProvider.notifier);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.xs),
      child: Column(
        children: [
          Row(
            children: [
              ChannelAvatar(channel: channel, size: 44),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(channel.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.heading),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (channel.hasCustomTitle &&
                            channel.originalTitle != null)
                          '원래 이름 ${channel.originalTitle}',
                        if (channel.handle != null) channel.handle!,
                        channel.lastCheckedAt == null
                            ? '아직 확인 전'
                            : '마지막 확인 ${formatRelative(channel.lastCheckedAt)}',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Divider(height: AppSpacing.md, color: c.border),
          _ToggleRow(
            key: const ValueKey('toggle-active'),
            icon: Icons.sync_rounded,
            title: '자동 수집',
            subtitle: 'ytsum sync 때 새 영상을 대기열에 넣어요',
            value: channel.isActive,
            onChanged: (v) => runChannelAction(
                context, () => notifier.setActive(channel.id, v)),
          ),
          _ToggleRow(
            key: const ValueKey('toggle-live'),
            icon: Icons.sensors_rounded,
            title: '라이브도 대기열에 넣기',
            subtitle: '끝난 라이브 다시보기도 자동으로 요약해요',
            value: channel.includeLive,
            onChanged: channel.isActive
                ? (v) => runChannelAction(
                    context, () => notifier.setIncludeLive(channel.id, v))
                : null,
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 20, color: enabled ? c.accent : c.textTertiary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: t.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: enabled ? c.text : c.textTertiary)),
                Text(subtitle, style: t.caption),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged == null
                ? null
                : (v) {
                    AppHaptics.selection();
                    onChanged!(v);
                  },
          ),
        ],
      ),
    );
  }
}

/// 채널 이름 변경. 빈 값 또는 "원래 이름"을 누르면 별칭을 지운다.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.channel});
  final Channel channel;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.channel.title);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.channel.originalTitle;
    return AlertDialog(
      title: const Text('채널 이름 변경'),
      content: TextField(
        key: const ValueKey('rename-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: original ?? '채널 이름',
          helperText: original == null ? null : 'YouTube 이름: $original',
        ),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        if (widget.channel.hasCustomTitle)
          TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('원래 이름으로')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소')),
        TextButton(
            key: const ValueKey('rename-save'),
            // 원래 이름과 같으면 별칭을 지운다
            onPressed: () => Navigator.pop(
                context,
                _controller.text.trim() == (original ?? '').trim()
                    ? ''
                    : _controller.text),
            child: const Text('저장')),
      ],
    );
  }
}
