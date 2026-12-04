import 'package:flutter/material.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/utils/formatters.dart';
import '../../../summary/domain/entities/summary.dart';

/// 피드/북마크 공용 요약 카드.
class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.item, required this.onTap});

  final SummaryListItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final duration = formatDuration(item.durationSec);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ThumbnailImage(
                    url: item.thumbnailUrl,
                    width: 112,
                    height: 70,
                  ),
                  if (duration.isNotEmpty)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(duration,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                height: 1.2)),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (!item.isRead) ...[
                          Container(
                            key: const ValueKey('unread-dot'),
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                                color: c.accent, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            item.channelTitle ?? '채널 없음',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(
                                color: c.textSecondary,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (item.isLiveArchive) ...[
                          const SizedBox(width: 6),
                          StatusChip(label: 'LIVE', color: c.danger, dot: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.heading.copyWith(
                        fontSize: 15,
                        height: 1.3,
                        color: item.isRead ? c.textSecondary : c.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            item.tldr,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: t.bodySecondary.copyWith(fontSize: 13.5, height: 1.45),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    if (item.publishedAt != null)
                      '${formatUploaded(item.publishedAt)} 업로드',
                    '${formatRelative(item.createdAt)} 요약',
                  ].join('  ·  '),
                  key: const ValueKey('card-dates'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.caption,
                ),
              ),
              if (item.enriched) ...[
                const SizedBox(width: 8),
                Icon(Icons.travel_explore_rounded, size: 13, color: c.accent),
              ],
              if (item.isBookmarked) ...[
                const SizedBox(width: 8),
                Icon(Icons.bookmark_rounded, size: 16, color: c.accent),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 카드 모양의 로딩 스켈레톤.
class SummaryCardSkeleton extends StatelessWidget {
  const SummaryCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const AppCard(
      padding: EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBox(width: 112, height: 70, radius: 12),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 80, height: 11),
                    SizedBox(height: 10),
                    SkeletonBox(height: 14),
                    SizedBox(height: 6),
                    SkeletonBox(width: 120, height: 14),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: AppSpacing.md),
          SkeletonBox(height: 12),
          SizedBox(height: 6),
          SkeletonBox(width: 200, height: 12),
        ],
      ),
    );
  }
}
