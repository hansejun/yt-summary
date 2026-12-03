import '../models/channel_dto.dart';

abstract interface class ChannelRemoteDataSource {
  Future<List<ChannelDto>> listChannels();
  Future<ChannelDto> setActive(String id, bool isActive);
  Future<void> deleteChannel(String id);
}
