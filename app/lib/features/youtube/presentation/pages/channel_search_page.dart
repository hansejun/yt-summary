import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/utils/formatters.dart';
import '../../../channels/presentation/widgets/channel_avatar.dart';
import '../../domain/entities/youtube.dart';
import '../widgets/add_channel_sheet.dart';
import '../youtube_providers.dart';

/// YouTube 채널 검색 → 바로 추가하거나 채널 영상을 둘러본다.
/// 검색은 하루 100회 한도가 있어 입력 중에는 호출하지 않고, 검색 버튼(완료)을 눌렀을 때만 호출한다.
class ChannelSearchPage extends ConsumerStatefulWidget {
  const ChannelSearchPage({super.key});

  @override
  ConsumerState<ChannelSearchPage> createState() => _ChannelSearchPageState();
}

class _ChannelSearchPageState extends ConsumerState<ChannelSearchPage> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _query = q);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleSpacing: 0,
        title: TextField(
          key: const ValueKey('channel-search-field'),
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: '채널 이름 또는 @핸들',
            border: InputBorder.none,
            filled: false,
            hintStyle: TextStyle(color: c.textTertiary),
          ),
        ),
        actions: [
          IconButton(
            key: const ValueKey('channel-search-submit'),
            icon: const Icon(Icons.search_rounded),
            onPressed: _submit,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _query.isEmpty
          ? const EmptyState(
              icon: Icons.travel_explore_rounded,
              title: 'YouTube 채널 검색',
              message: '채널을 찾아 바로 추가하거나\n채널 영상 중 원하는 것만 골라 요약할 수 있어요.',
            )
          : _Results(query: _query),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.query});
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(channelSearchProvider(query));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorState(
          error: e, onRetry: () => ref.invalidate(channelSearchProvider(query))),
      data: (items) => items.isEmpty
          ? EmptyState(
              icon: Icons.search_off_rounded,
              title: '"$query" 채널을 찾지 못했어요',
              message: '다른 이름이나 @핸들로 검색해 보세요.',
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (_, i) => _ResultTile(item: items[i]),
            ),
    );
  }
}

class _ResultTile extends ConsumerWidget {
  const _ResultTile({required this.item});
  final ChannelSearchResult item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = context.text;
    // 채널 목록(등록 즉시 갱신)을 우선하고, 아직 불러오기 전이면 검색 응답을 쓴다
    final local = ref.watch(registeredChannelProvider(item.youtubeChannelId));
    final registered = local != null
        ? RegisteredRef(id: local.id, isActive: local.isActive)
        : item.registered;
    final sub = [
      if (item.handle != null) item.handle!,
      if (item.subscriberCount != null) '구독자 ${formatCount(item.subscriberCount)}명',
    ].join(' · ');
    return AppCard(
      key: ValueKey('search-${item.youtubeChannelId}'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      onTap: () => context.push(
        Uri(path: '/yt/${item.youtubeChannelId}', queryParameters: {'title': item.title})
            .toString(),
      ),
      child: Row(
        children: [
          InitialAvatar(title: item.title, imageUrl: item.thumbnailUrl, size: 44),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.heading.copyWith(fontSize: 15)),
                if (sub.isNotEmpty)
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption),
                if (item.description != null) ...[
                  const SizedBox(height: 2),
                  Text(item.description!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.caption.copyWith(color: c.textTertiary)),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          if (registered != null)
            StatusChip(
              label: registered.isActive ? '자동 수집' : '추가됨',
              color: registered.isActive ? c.success : c.textTertiary,
              dot: true,
            )
          else
            IconButton.filledTonal(
              key: ValueKey('add-${item.youtubeChannelId}'),
              tooltip: '채널 추가',
              icon: const Icon(Icons.add_rounded),
              onPressed: () => runAddChannel(context, ref,
                  youtubeChannelId: item.youtubeChannelId, title: item.title),
            ),
        ],
      ),
    );
  }
}
