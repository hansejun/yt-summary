import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../../channels/presentation/widgets/channel_avatar.dart';
import '../../../queue/domain/entities/queue.dart';
import '../../../queue/presentation/widgets/add_queue_sheet.dart';
import '../../domain/entities/youtube.dart';
import '../widgets/add_channel_sheet.dart';
import '../widgets/youtube_video_tile.dart';
import '../youtube_providers.dart';

/// 채널의 YouTube 영상(일반/라이브)을 보고 원하는 영상만 골라 요약 예약한다.
/// 등록되지 않은 채널이면 채널을 추가할 수 있고, 영상만 예약하면 자동 수집 없이 등록된다.
class YoutubeChannelPage extends ConsumerWidget {
  const YoutubeChannelPage({
    super.key,
    required this.youtubeChannelId,
    this.initialTitle,
  });

  final String youtubeChannelId;
  final String? initialTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 채널 정보는 첫 페이지 응답에 함께 온다 (일반 영상 탭 기준)
    final info = ref
        .watch(youtubeVideosProvider(
            YoutubeVideosKey(youtubeChannelId, YoutubeVideoFilter.video)))
        .valueOrNull
        ?.channel;
    final title = info?.title ?? initialTitle ?? '채널';
    return DefaultTabController(
      length: YoutubeVideoFilter.values.length,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(title),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
              child: _ChannelHeader(
                youtubeChannelId: youtubeChannelId,
                title: title,
                info: info,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TabBar(
              key: const ValueKey('yt-tabs'),
              dividerColor: context.colors.border,
              labelColor: context.colors.accent,
              unselectedLabelColor: context.colors.textSecondary,
              indicatorColor: context.colors.accent,
              labelStyle:
                  const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              tabs: [
                for (final f in YoutubeVideoFilter.values) Tab(text: f.label),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final f in YoutubeVideoFilter.values)
                    YoutubeVideoList(
                      key: PageStorageKey('yt-list-${f.name}'),
                      youtubeChannelId: youtubeChannelId,
                      filter: f,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelHeader extends ConsumerWidget {
  const _ChannelHeader({
    required this.youtubeChannelId,
    required this.title,
    required this.info,
  });

  final String youtubeChannelId;
  final String title;
  final YoutubeChannelInfo? info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    final local = ref.watch(registeredChannelProvider(youtubeChannelId));
    final registered = local != null
        ? RegisteredRef(id: local.id, isActive: local.isActive)
        : info?.registered;
    final status = registered == null
        ? '추가하지 않은 채널 · 영상을 요약하면 자동 수집 없이 추가돼요'
        : registered.isActive
            ? '자동 수집 중'
            : '추가됨 · 자동 수집 꺼짐';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.md, AppSpacing.md),
      child: Row(
        children: [
          InitialAvatar(
            title: title,
            imageUrl: info?.thumbnailUrl,
            highlighted: registered?.isActive ?? false,
            size: 44,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [title, if (info?.handle != null) info!.handle!].join('  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.heading.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(status,
                    key: const ValueKey('yt-channel-status'),
                    maxLines: 2,
                    style: t.caption.copyWith(
                        color: registered?.isActive == true
                            ? c.success
                            : c.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (registered == null)
            FilledButton(
              key: const ValueKey('yt-add-channel'),
              onPressed: () => runAddChannel(context, ref,
                  youtubeChannelId: youtubeChannelId, title: title),
              child: const Text('추가'),
            )
          else
            OutlinedButton(
              key: const ValueKey('yt-open-channel'),
              onPressed: () => context.push('/channel/${registered.id}'),
              child: const Text('설정'),
            ),
        ],
      ),
    );
  }
}

/// 한 필터(일반/라이브)의 영상 목록. 끝에서 "더 보기"로 다음 페이지를 불러온다
/// (YouTube API 할당량을 아끼려고 자동 무한 스크롤은 하지 않는다).
class YoutubeVideoList extends ConsumerStatefulWidget {
  const YoutubeVideoList({
    super.key,
    required this.youtubeChannelId,
    required this.filter,
  });

  final String youtubeChannelId;
  final YoutubeVideoFilter filter;

  @override
  ConsumerState<YoutubeVideoList> createState() => _YoutubeVideoListState();
}

class _YoutubeVideoListState extends ConsumerState<YoutubeVideoList>
    with AutomaticKeepAliveClientMixin {
  final Set<String> _busy = {};

  YoutubeVideosKey get _key =>
      YoutubeVideosKey(widget.youtubeChannelId, widget.filter);

  @override
  bool get wantKeepAlive => true;

  Future<void> _queue(YoutubeVideo video) async {
    final messenger = ScaffoldMessenger.of(context);
    final registered =
        ref.read(registeredChannelProvider(widget.youtubeChannelId)) != null ||
            ref.read(youtubeVideosProvider(_key)).valueOrNull?.channel?.registered !=
                null;
    setState(() => _busy.add(video.youtubeVideoId));
    try {
      final r = await queueYoutubeVideo(
        ref,
        youtubeChannelId: widget.youtubeChannelId,
        channelRegistered: registered,
        video: video,
      );
      ref
          .read(youtubeVideosProvider(_key).notifier)
          .markState(video.youtubeVideoId, stateAfterEnqueue(r.outcome));
      final msg = enqueueResultMessage(r, QueueKind.summarize);
      messenger.showSnackBar(SnackBar(
        content: Text(registered ? msg : '$msg\n채널은 자동 수집 없이 추가했어요'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(toFailure(e).message)));
    } finally {
      if (mounted) setState(() => _busy.remove(video.youtubeVideoId));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final async = ref.watch(youtubeVideosProvider(_key));
    Future<void> refresh() async {
      ref.invalidate(youtubeVideosProvider(_key));
      try {
        await ref.read(youtubeVideosProvider(_key).future);
      } catch (_) {}
    }

    return RefreshIndicator(
      onRefresh: refresh,
      color: context.colors.accent,
      child: async.when(
        loading: () => ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: List.generate(
            4,
            (_) => const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: AppCard(child: SkeletonBox(height: 56, radius: 10)),
            ),
          ),
        ),
        error: (e, _) => CustomScrollView(slivers: [
          SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorState(error: e, onRetry: refresh)),
        ]),
        data: (s) {
          if (s.items.isEmpty && !s.hasMore) {
            return CustomScrollView(slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: widget.filter == YoutubeVideoFilter.live
                      ? Icons.sensors_off_rounded
                      : Icons.video_library_outlined,
                  title: widget.filter == YoutubeVideoFilter.live
                      ? '라이브 다시보기가 없어요'
                      : '일반 영상이 없어요',
                ),
              ),
            ]);
          }
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
            itemCount: s.items.length + 1,
            separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (context, i) {
              if (i == s.items.length) return _Footer(state: s, videosKey: _key);
              final v = s.items[i];
              return YoutubeVideoTile(
                video: v,
                busy: _busy.contains(v.youtubeVideoId),
                onQueue: () => _queue(v),
                onOpenSummary: () => context.push('/summary/${v.videoId}'),
              );
            },
          );
        },
      ),
    );
  }
}

class _Footer extends ConsumerWidget {
  const _Footer({required this.state, required this.videosKey});
  final YoutubeVideosState state;
  final YoutubeVideosKey videosKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.lg),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!state.hasMore) return const SizedBox(height: AppSpacing.md);
    return Column(
      children: [
        if (state.loadMoreError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Text(toFailure(state.loadMoreError!).message,
                style: context.text.caption.copyWith(color: context.colors.danger)),
          ),
        TextButton.icon(
          key: const ValueKey('yt-load-more'),
          onPressed: () =>
              ref.read(youtubeVideosProvider(videosKey).notifier).loadMore(),
          icon: const Icon(Icons.expand_more_rounded),
          label: const Text('더 보기'),
        ),
      ],
    );
  }
}
