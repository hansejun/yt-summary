import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../domain/entities/channel.dart';

class ChannelsController extends AsyncNotifier<List<Channel>> {
  @override
  Future<List<Channel>> build() =>
      ref.watch(channelRepositoryProvider).listChannels();

  Future<void> setActive(String id, bool value) async {
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData([
      for (final c in current) c.id == id ? c.copyWith(isActive: value) : c,
    ]);
    try {
      await ref.read(channelRepositoryProvider).setActive(id, value);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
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
