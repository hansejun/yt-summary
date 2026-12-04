import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/error/failure.dart';
import '../../../channels/domain/entities/channel.dart';
import '../../../channels/presentation/channels_providers.dart';
import '../../domain/entities/youtube.dart';
import '../youtube_providers.dart';

/// 채널 추가 방식 선택. 자동 수집이면 true, 영상만 고르기면 false, 닫으면 null.
Future<bool?> showAddChannelSheet(BuildContext context, String title) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final t = ctx.text;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('"$title" 추가', style: t.heading),
                const SizedBox(height: AppSpacing.sm),
                ListTile(
                  key: const ValueKey('add-auto'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('자동 수집으로 추가'),
                  subtitle: const Text(
                      '새 영상이 올라오면 sync 때 자동으로 요약해요.\n처음에는 최신 영상 1편만 요약해요.'),
                  onTap: () => Navigator.pop(ctx, true),
                ),
                ListTile(
                  key: const ValueKey('add-manual'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.touch_app_outlined),
                  title: const Text('영상만 골라서 요약'),
                  subtitle: const Text('자동 수집 없이 추가해요. 원하는 영상만 직접 요약해요.'),
                  onTap: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
          ),
        );
      },
    );

/// 채널 추가 흐름: 방식 선택 → 등록 → 결과 안내. 등록했으면 true.
Future<bool> runAddChannel(
  BuildContext context,
  WidgetRef ref, {
  required String youtubeChannelId,
  required String title,
}) async {
  final auto = await showAddChannelSheet(context, title);
  if (auto == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final r = await addYoutubeChannel(ref, youtubeChannelId, autoCollect: auto);
    messenger.showSnackBar(SnackBar(
      content: Text(switch (r.outcome) {
        AddChannelOutcome.added => auto
            ? '채널을 추가했어요 · 다음 sync부터 자동 수집해요'
            : '채널을 추가했어요 · 원하는 영상을 골라 요약하세요',
        AddChannelOutcome.activated => '자동 수집을 켰어요',
        AddChannelOutcome.exists => '이미 추가된 채널이에요',
      }),
    ));
    return true;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(toFailure(e).message)));
    return false;
  }
}

/// 앱에 등록된 채널 (YouTube 채널 ID 기준). 채널 목록이 바뀌면 함께 갱신된다.
final registeredChannelProvider =
    Provider.autoDispose.family<Channel?, String>((ref, youtubeChannelId) {
  final list = ref.watch(channelsControllerProvider).valueOrNull;
  if (list == null) return null;
  for (final c in list) {
    if (c.youtubeChannelId == youtubeChannelId) return c;
  }
  return null;
});
