import 'package:flutter/material.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/entities/youtube.dart';

/// 채널의 YouTube 영상 한 줄: 썸네일·제목·업로드일·상태와 요약 예약 버튼.
class YoutubeVideoTile extends StatelessWidget {
  const YoutubeVideoTile({
    super.key,
    required this.video,
    required this.busy,
    required this.onQueue,
    required this.onOpenSummary,
  });

  final YoutubeVideo video;

  /// 예약 요청 중
  final bool busy;
  final VoidCallback onQueue;
  final VoidCallback onOpenSummary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final meta = [
      if (video.publishedAt != null) formatUploaded(video.publishedAt),
      if (video.durationSec != null && video.durationSec! > 0)
        formatDuration(video.durationSec),
    ].join(' · ');
    return AppCard(
      key: ValueKey('yt-video-${video.youtubeVideoId}'),
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: video.state == YoutubeVideoState.summarized && video.videoId != null
          ? onOpenSummary
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ThumbnailImage(url: video.thumbnailUrl, width: 112, aspectRatio: 16 / 9),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(fontWeight: FontWeight.w600)),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(meta, style: t.caption),
                ],
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // 칩이 많으면 줄을 바꿔 버튼 자리를 침범하지 않게 한다
                    Expanded(
                      child: Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (video.membersOnly)
                            StatusChip(
                              key: ValueKey('yt-members-${video.youtubeVideoId}'),
                              label: '회원 전용',
                              color: c.accent,
                              icon: Icons.workspace_premium_rounded,
                            ),
                          if (_stateChip(context, video) case final chip?) chip,
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    _Action(
                      video: video,
                      busy: busy,
                      onQueue: onQueue,
                      onOpenSummary: onOpenSummary,
                      colors: c,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 영상 상태 칩 (새 영상이면 없음).
Widget? _stateChip(BuildContext context, YoutubeVideo video) {
  final c = context.colors;
  if (!video.available) {
    return StatusChip(label: '라이브 진행 전·중', color: c.warning, dot: true);
  }
  final (label, color) = switch (video.state) {
    YoutubeVideoState.summarized => ('요약됨', c.success),
    YoutubeVideoState.queued => ('대기 중', c.accent),
    YoutubeVideoState.processing => ('처리 중', c.accent),
    YoutubeVideoState.skipped => ('건너뜀', c.textTertiary),
    YoutubeVideoState.failed => ('실패', c.danger),
    YoutubeVideoState.fresh => ('', c.textTertiary),
  };
  if (label.isEmpty) return null;
  return StatusChip(label: label, color: color, dot: true);
}

class _Action extends StatelessWidget {
  const _Action({
    required this.video,
    required this.busy,
    required this.onQueue,
    required this.onOpenSummary,
    required this.colors,
  });

  final YoutubeVideo video;
  final bool busy;
  final VoidCallback onQueue;
  final VoidCallback onOpenSummary;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    if (busy) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (video.state == YoutubeVideoState.summarized && video.videoId != null) {
      return TextButton(
        key: ValueKey('yt-open-${video.youtubeVideoId}'),
        onPressed: onOpenSummary,
        child: const Text('요약 보기'),
      );
    }
    if (!video.available || !video.state.canQueue) return const SizedBox.shrink();
    return FilledButton.tonalIcon(
      key: ValueKey('yt-queue-${video.youtubeVideoId}'),
      onPressed: onQueue,
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
      label: Text(video.state == YoutubeVideoState.fresh ? '요약' : '다시 요약'),
    );
  }
}
