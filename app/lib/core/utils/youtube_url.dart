/// 공유 텍스트에서 찾아낸 YouTube 링크 정보.
enum YoutubeUrlKind { video, channel }

class YoutubeUrl {
  const YoutubeUrl({
    required this.kind,
    required this.url,
    this.videoId,
    this.channelRef,
  });

  final YoutubeUrlKind kind;

  /// 텍스트에서 추출한 원본 URL.
  final String url;

  /// kind == video 일 때 영상 ID.
  final String? videoId;

  /// kind == channel 일 때 `@handle` 또는 `UC...`.
  final String? channelRef;

  bool get isVideo => kind == YoutubeUrlKind.video;
  bool get isChannel => kind == YoutubeUrlKind.channel;
}

final _urlPattern = RegExp(r'(?:https?://)?(?:[\w-]+\.)*(?:youtube\.com|youtu\.be)[^\s<>"]*',
    caseSensitive: false);
final _idPattern = RegExp(r'^[A-Za-z0-9_-]{6,}$');

/// 텍스트에서 첫 번째 YouTube URL을 찾아 파싱한다. 없으면 null.
///
/// 지원: `youtu.be/{id}`, `/watch?v=`, `/live/{id}`, `/shorts/{id}`,
/// `m.youtube.com`, `/@handle`, `/channel/UC...`
YoutubeUrl? parseYoutubeUrl(String text) {
  for (final match in _urlPattern.allMatches(text)) {
    var raw = match.group(0)!;
    // 문장 끝 구두점 제거
    raw = raw.replaceAll(RegExp(r'[.,;)\]]+$'), '');
    final withScheme = raw.contains('://') ? raw : 'https://$raw';
    final uri = Uri.tryParse(withScheme);
    if (uri == null) continue;
    final host = uri.host.toLowerCase();
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();

    if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
      if (segs.isNotEmpty && _idPattern.hasMatch(segs.first)) {
        return YoutubeUrl(
            kind: YoutubeUrlKind.video, url: raw, videoId: segs.first);
      }
      continue;
    }
    if (!(host == 'youtube.com' || host.endsWith('.youtube.com'))) continue;

    if (segs.isEmpty) continue;
    final first = segs.first;
    if (first == 'watch') {
      final v = uri.queryParameters['v'];
      if (v != null && _idPattern.hasMatch(v)) {
        return YoutubeUrl(kind: YoutubeUrlKind.video, url: raw, videoId: v);
      }
    } else if ((first == 'live' || first == 'shorts' || first == 'embed') &&
        segs.length >= 2 &&
        _idPattern.hasMatch(segs[1])) {
      return YoutubeUrl(
          kind: YoutubeUrlKind.video, url: raw, videoId: segs[1]);
    } else if (first.startsWith('@')) {
      return YoutubeUrl(
          kind: YoutubeUrlKind.channel, url: raw, channelRef: first);
    } else if (first == 'channel' && segs.length >= 2) {
      return YoutubeUrl(
          kind: YoutubeUrlKind.channel, url: raw, channelRef: segs[1]);
    }
  }
  return null;
}
