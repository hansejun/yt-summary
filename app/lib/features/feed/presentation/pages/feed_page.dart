import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../channels/presentation/channels_providers.dart';
import '../feed_providers.dart';
import '../widgets/summary_feed_list.dart';

/// 홈: 최신 요약 카드 피드.
class FeedPage extends ConsumerWidget {
  const FeedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(feedChannelFilterProvider);
    final channels =
        ref.watch(channelsControllerProvider).valueOrNull ?? const [];
    final c = context.colors;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          AppPageHeader(
            title: '피드',
            subtitle: 'ytsum이 정리한 최신 요약',
            actions: [
              AppIconButton(
                icon: Icons.tv_rounded,
                tooltip: '채널 관리',
                onPressed: () => context.push('/channels'),
              ),
            ],
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              children: [
                _FilterChip(
                  label: '전체',
                  selected: selected == null,
                  onTap: () =>
                      ref.read(feedChannelFilterProvider.notifier).state = null,
                ),
                for (final ch in channels)
                  _FilterChip(
                    label: ch.title,
                    selected: selected == ch.id,
                    dimmed: !ch.isActive,
                    onTap: () => ref
                        .read(feedChannelFilterProvider.notifier)
                        .state = ch.id,
                  ),
              ],
            ),
          ),
          Divider(height: AppSpacing.md, color: c.bg, thickness: 0),
          Expanded(
            child: SummaryFeedList(
              query: FeedQuery(channelId: selected),
              emptyIcon: Icons.inbox_rounded,
              emptyTitle: '아직 요약이 없어요',
              emptyMessage: 'Mac에서 ytsum sync를 실행하면\n새 영상 요약이 여기에 나타나요.',
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dimmed = false,
  });

  final String label;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: GestureDetector(
        onTap: () {
          AppHaptics.selection();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : c.surface,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
                color: selected ? c.accent.withValues(alpha: 0.6) : c.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: selected
                  ? c.accent
                  : (dimmed ? c.textTertiary : c.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}
