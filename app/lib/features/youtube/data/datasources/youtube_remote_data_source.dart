import '../../domain/entities/youtube.dart';

/// YouTube 채널 검색·영상 목록·채널 등록 (Edge Function `youtube`).
abstract interface class YoutubeRemoteDataSource {
  Future<List<ChannelSearchResult>> searchChannels(String query);

  /// [youtubeChannelId]는 UC로 시작하는 YouTube 채널 ID.
  Future<YoutubeVideoPage> channelVideos(
    String youtubeChannelId, {
    required YoutubeVideoFilter filter,
    String? pageToken,
  });

  /// 채널을 바로 등록한다. [autoCollect]가 false면 자동 수집 없이 등록.
  Future<AddChannelResult> addChannel(String youtubeChannelId,
      {required bool autoCollect});
}
