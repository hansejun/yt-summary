import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di.dart';
import '../domain/entities/queue.dart';

/// 화면에 보여줄 상태 전체 (완료 항목 포함).
const queueVisibleStatuses = {
  QueueStatus.pending,
  QueueStatus.processing,
  QueueStatus.done,
  QueueStatus.failed,
};

class QueueController extends AsyncNotifier<QueueList> {
  @override
  Future<QueueList> build() => ref
      .watch(queueRepositoryProvider)
      .listQueue(statuses: queueVisibleStatuses);

  /// 대기 중 항목 취소. 목록에서 먼저 제거하고 실패하면 복구한다.
  Future<void> cancel(String id) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final target = current.items.where((e) => e.id == id).firstOrNull;
    if (target == null) return;
    state = AsyncData(QueueList(
      items: current.items.where((e) => e.id != id).toList(),
      pendingCount: (current.pendingCount - 1).clamp(0, 1 << 30),
    ));
    try {
      await ref.read(queueRepositoryProvider).cancel(id);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }

  /// 예약 등록 후 목록 갱신.
  Future<EnqueueResult> enqueue(String url, QueueKind kind) async {
    final result =
        await ref.read(queueRepositoryProvider).enqueue(url: url, kind: kind);
    ref.invalidateSelf();
    return result;
  }
}

final queueControllerProvider =
    AsyncNotifierProvider<QueueController, QueueList>(QueueController.new);
