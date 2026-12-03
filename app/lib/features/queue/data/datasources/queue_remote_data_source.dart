import '../models/queue_dto.dart';

abstract interface class QueueRemoteDataSource {
  /// [statuses]: `pending`, `processing`, `done`, `failed` 문자열 집합. null이면 서버 기본값.
  Future<QueueListDto> listQueue({Set<String>? statuses});

  Future<EnqueueResultDto> enqueue({required String url, required String kind});

  Future<void> cancel(String id);
}
