import '../models/channel_dto.dart';

abstract interface class ChannelRemoteDataSource {
  Future<List<ChannelDto>> listChannels();
  Future<ChannelDto> setActive(String id, bool isActive);

  /// 채널 옵션 변경. [customTitle]이 빈 문자열이면 별칭을 지우고 원래 이름으로 되돌린다.
  Future<ChannelDto> updateChannel(
    String id, {
    bool? isActive,
    bool? includeLive,
    String? customTitle,
  });
  Future<void> deleteChannel(String id);
}
