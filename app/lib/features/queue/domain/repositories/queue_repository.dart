import '../entities/queue.dart';

abstract interface class QueueRepository {
  /// 기본 조회 상태는 호출 측에서 지정한다.
  Future<QueueList> listQueue({Set<QueueStatus>? statuses});

  Future<EnqueueResult> enqueue({required String url, required QueueKind kind});

  /// pending만 취소 가능 (그 외 ConflictFailure).
  Future<void> cancel(String id);
}
