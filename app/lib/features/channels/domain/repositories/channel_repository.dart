import '../entities/channel.dart';

abstract interface class ChannelRepository {
  Future<List<Channel>> listChannels();
  Future<Channel> setActive(String id, bool isActive);

  /// 영상·요약은 남기고 채널 연결만 해제.
  Future<void> deleteChannel(String id);
}
