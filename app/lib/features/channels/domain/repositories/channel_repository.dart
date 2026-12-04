import '../entities/channel.dart';

abstract interface class ChannelRepository {
  Future<List<Channel>> listChannels();
  Future<Channel> setActive(String id, bool isActive);

  /// 채널 옵션 변경. [customTitle]이 빈 문자열이면 별칭을 지운다.
  Future<Channel> updateChannel(
    String id, {
    bool? isActive,
    bool? includeLive,
    String? customTitle,
  });

  /// 영상·요약은 남기고 채널 연결만 해제.
  Future<void> deleteChannel(String id);
}
