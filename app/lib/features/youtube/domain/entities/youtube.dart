/// YouTube Data API(Edge Function `youtube`)로 조회한 채널·영상.
library;

/// 이미 앱에 등록된 채널이면 그 정보.
class RegisteredRef {
  const RegisteredRef({required this.id, required this.isActive});
  final String id;
  final bool isActive;
}

class ChannelSearchResult {
  const ChannelSearchResult({
    required this.youtubeChannelId,
    required this.title,
    this.handle,
    this.description,
    this.thumbnailUrl,
    this.subscriberCount,
    this.videoCount,
    this.registered,
  });

  final String youtubeChannelId;
  final String title;
  final String? handle;
  final String? description;
  final String? thumbnailUrl;
  final int? subscriberCount;
  final int? videoCount;
  final RegisteredRef? registered;

  ChannelSearchResult withRegistered(RegisteredRef? r) => ChannelSearchResult(
        youtubeChannelId: youtubeChannelId,
        title: title,
        handle: handle,
        description: description,
        thumbnailUrl: thumbnailUrl,
        subscriberCount: subscriberCount,
        videoCount: videoCount,
        registered: r,
      );
}

class YoutubeChannelInfo {
  const YoutubeChannelInfo({
    required this.youtubeChannelId,
    required this.title,
    this.handle,
    this.thumbnailUrl,
    this.registered,
  });

  final String youtubeChannelId;
  final String title;
  final String? handle;
  final String? thumbnailUrl;
  final RegisteredRef? registered;
}

/// 채널 영상 목록 필터 (내부 탭).
enum YoutubeVideoFilter {
  video('일반 영상'),
  live('라이브');

  const YoutubeVideoFilter(this.label);
  final String label;
}

enum YoutubeVideoKind { video, live, short }

/// 앱 기준 처리 상태.
enum YoutubeVideoState {
  /// 아직 처리한 적 없음
  fresh,
  queued,
  processing,
  summarized,

  /// 자동 수집이 건너뛰었거나 요약을 지운 영상 (예약하면 다시 요약)
  skipped,
  failed;

  /// 지금 요약 예약을 할 수 있는 상태인지
  bool get canQueue =>
      this == fresh || this == skipped || this == failed;
}

class YoutubeVideo {
  const YoutubeVideo({
    required this.youtubeVideoId,
    required this.title,
    required this.url,
    this.thumbnailUrl,
    this.publishedAt,
    this.durationSec,
    required this.kind,
    required this.available,
    required this.state,
    this.videoId,
    this.membersOnly = false,
  });

  final String youtubeVideoId;
  final String title;
  final String url;
  final String? thumbnailUrl;
  final DateTime? publishedAt;
  final int? durationSec;
  final YoutubeVideoKind kind;

  /// 진행 중·예정 라이브는 false (아직 요약 불가)
  final bool available;
  final YoutubeVideoState state;

  /// 요약이 있으면 앱의 영상 id
  final String? videoId;

  /// 채널 멤버십 회원 전용 영상 (요약하려면 Mac의 Aside에 멤버십 계정 로그인 필요)
  final bool membersOnly;

  YoutubeVideo withState(YoutubeVideoState next) => YoutubeVideo(
        youtubeVideoId: youtubeVideoId,
        title: title,
        url: url,
        thumbnailUrl: thumbnailUrl,
        publishedAt: publishedAt,
        durationSec: durationSec,
        kind: kind,
        available: available,
        state: next,
        videoId: videoId,
        membersOnly: membersOnly,
      );
}

class YoutubeVideoPage {
  const YoutubeVideoPage({this.channel, required this.items, this.nextPageToken});

  /// 첫 페이지에만 채운다.
  final YoutubeChannelInfo? channel;
  final List<YoutubeVideo> items;
  final String? nextPageToken;
}

enum AddChannelOutcome { added, activated, exists }

class AddChannelResult {
  const AddChannelResult({required this.outcome, required this.channelId});
  final AddChannelOutcome outcome;

  /// 앱의 채널 id
  final String channelId;
}
