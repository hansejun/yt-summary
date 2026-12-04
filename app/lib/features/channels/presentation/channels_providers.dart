import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../../feed/presentation/feed_providers.dart';
import '../domain/entities/channel.dart';

class ChannelsController extends AsyncNotifier<List<Channel>> {
  @override
  Future<List<Channel>> build() =>
      ref.watch(channelRepositoryProvider).listChannels();

  /// 낙관적으로 바꾸고 서버 결과로 확정한다. 실패하면 되돌리고 예외를 전달한다.
  Future<void> _update(
    String id,
    Channel Function(Channel) optimistic,
    Future<Channel> Function() request,
  ) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData([
      for (final c in current) c.id == id ? optimistic(c) : c,
    ]);
    try {
      final saved = await request();
      final now = state.valueOrNull ?? current;
      state = AsyncData([for (final c in now) c.id == id ? saved : c]);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }

  Future<void> setActive(String id, bool value) => _update(
        id,
        (c) => c.copyWith(isActive: value),
        () => ref.read(channelRepositoryProvider).updateChannel(id, isActive: value),
      );

  /// 라이브 다시보기도 자동 대기열에 넣을지.
  Future<void> setIncludeLive(String id, bool value) => _update(
        id,
        (c) => c.copyWith(includeLive: value),
        () => ref
            .read(channelRepositoryProvider)
            .updateChannel(id, includeLive: value),
      );

  /// 채널 이름 변경. 빈 문자열이면 원래 이름으로 되돌린다.
  Future<void> rename(String id, String name) async {
    final trimmed = name.trim();
    await _update(
      id,
      (c) => trimmed.isEmpty
          ? c.copyWith(clearCustomTitle: true)
          : c.copyWith(customTitle: trimmed),
      () => ref
          .read(channelRepositoryProvider)
          .updateChannel(id, customTitle: trimmed),
    );
    // 요약 카드의 채널명도 바뀌므로 목록을 다시 불러온다.
    ref.invalidate(feedControllerProvider);
  }

  Future<void> delete(String id) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(current.where((c) => c.id != id).toList());
    try {
      await ref.read(channelRepositoryProvider).deleteChannel(id);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }
}

final channelsControllerProvider =
    AsyncNotifierProvider<ChannelsController, List<Channel>>(
        ChannelsController.new);

/// id로 채널 하나 (목록에 없으면 null).
final channelByIdProvider = Provider.family<Channel?, String>((ref, id) {
  final list = ref.watch(channelsControllerProvider).valueOrNull;
  if (list == null) return null;
  for (final c in list) {
    if (c.id == id) return c;
  }
  return null;
});
