import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../summary/domain/entities/summary.dart';
import '../feed_providers.dart';

/// 정렬 전환 버튼 (요약한 순 ↔ 업로드 순). 현재 정렬을 글자로 보여 준다.
class SortButton extends ConsumerWidget {
  const SortButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final sort = ref.watch(summarySortProvider);
    return PopupMenuButton<SummarySort>(
      key: const ValueKey('sort-button'),
      tooltip: '정렬',
      initialValue: sort,
      position: PopupMenuPosition.under,
      onSelected: (v) {
        AppHaptics.selection();
        ref.read(summarySortProvider.notifier).state = v;
      },
      itemBuilder: (_) => [
        for (final s in SummarySort.values)
          PopupMenuItem(
            value: s,
            child: Row(
              children: [
                Icon(
                  s == SummarySort.summarized
                      ? Icons.auto_awesome_rounded
                      : Icons.upload_rounded,
                  size: 18,
                  color: s == sort ? c.accent : c.textSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text('${s.label} 최신',
                    style: TextStyle(
                        color: s == sort ? c.accent : c.text,
                        fontWeight:
                            s == sort ? FontWeight.w700 : FontWeight.w500)),
              ],
            ),
          ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.swap_vert_rounded, size: 17, color: c.textSecondary),
            const SizedBox(width: 4),
            Text(sort.label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary)),
          ],
        ),
      ),
    );
  }
}
