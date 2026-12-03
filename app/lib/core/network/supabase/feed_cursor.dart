import 'dart:convert';

/// 피드 키셋 커서 (`created_at desc, video_id desc` 정렬 기준 마지막 행).
///
/// 앱에는 불투명한 문자열(base64url JSON)로만 노출한다.
class FeedCursor {
  const FeedCursor({required this.createdAt, required this.videoId});

  /// PostgREST가 돌려준 `created_at` 원문 (마이크로초 정밀도 보존을 위해 문자열 그대로).
  final String createdAt;
  final String videoId;

  String encode() =>
      base64Url.encode(utf8.encode(jsonEncode({'c': createdAt, 'v': videoId})));

  /// 잘못된 커서면 null.
  static FeedCursor? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(utf8.decode(base64Url.decode(raw)));
      if (map is! Map) return null;
      final c = map['c'];
      final v = map['v'];
      if (c is! String || v is! String || c.isEmpty || v.isEmpty) return null;
      return FeedCursor(createdAt: c, videoId: v);
    } on FormatException {
      return null;
    }
  }

  /// PostgREST `or` 필터: 커서보다 "뒤"(더 오래된) 행.
  /// 값은 따옴표로 감싸 `+`, `:` 등이 필터 문법과 섞이지 않게 한다.
  String toOrFilter() {
    final c = createdAt.replaceAll('"', '');
    final v = videoId.replaceAll('"', '');
    return 'created_at.lt."$c",and(created_at.eq."$c",video_id.lt."$v")';
  }
}
