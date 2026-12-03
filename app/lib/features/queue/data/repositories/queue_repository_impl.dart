import '../../domain/entities/queue.dart';
import '../../domain/repositories/queue_repository.dart';
import '../datasources/queue_remote_data_source.dart';

class QueueRepositoryImpl implements QueueRepository {
  QueueRepositoryImpl(this._remote);
  final QueueRemoteDataSource _remote;

  @override
  Future<QueueList> listQueue({Set<QueueStatus>? statuses}) async =>
      (await _remote.listQueue(statuses: statuses?.map((e) => e.name).toSet()))
          .toEntity();

  @override
  Future<EnqueueResult> enqueue(
          {required String url, required QueueKind kind}) async =>
      (await _remote.enqueue(url: url, kind: kind.name)).toEntity();

  @override
  Future<void> cancel(String id) => _remote.cancel(id);
}
