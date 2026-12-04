import '../../domain/entities/channel.dart';
import '../../domain/repositories/channel_repository.dart';
import '../datasources/channel_remote_data_source.dart';

class ChannelRepositoryImpl implements ChannelRepository {
  ChannelRepositoryImpl(this._remote);
  final ChannelRemoteDataSource _remote;

  @override
  Future<List<Channel>> listChannels() async =>
      (await _remote.listChannels()).map((e) => e.toEntity()).toList();

  @override
  Future<Channel> setActive(String id, bool isActive) async =>
      (await _remote.setActive(id, isActive)).toEntity();

  @override
  Future<Channel> updateChannel(
    String id, {
    bool? isActive,
    bool? includeLive,
    String? customTitle,
  }) async =>
      (await _remote.updateChannel(id,
              isActive: isActive,
              includeLive: includeLive,
              customTitle: customTitle))
          .toEntity();

  @override
  Future<void> deleteChannel(String id) => _remote.deleteChannel(id);
}
