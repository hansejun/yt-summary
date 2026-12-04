import 'dart:convert';

/// 피드 키셋 커서 (`<정렬 컬럼> desc, video_id desc` 기준 마지막 행).
///
/// 앱에는 불투명한 문자열(base64url JSON)로만 노출한다.
class FeedCursor {
  const FeedCursor({
    required this.createdAt,
    required this.videoId,
    this.column = createdAtColumn,
  });

  static const createdAtColumn = 'created_at';
  static const uploadedColumn = 'uploaded_sort_at';
  static const _columns = {createdAtColumn, uploadedColumn};

  /// 정렬 컬럼 값 원문 (마이크로초 정밀도 보존을 위해 문자열 그대로).
  /// 이름은 호환을 위해 유지하며, [column]이 업로드순이면 `uploaded_sort_at` 값이다.
  final String createdAt;
  final String videoId;

  /// 정렬 컬럼 (`created_at` = 요약순, `uploaded_sort_at` = 업로드순).
  final String column;

  String encode() => base64Url.encode(utf8.encode(jsonEncode({
        'c': createdAt,
        'v': videoId,
        if (column != createdAtColumn) 's': column,
      })));

  /// 잘못된 커서면 null.
  static FeedCursor? tryDecode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(utf8.decode(base64Url.decode(raw)));
      if (map is! Map) return null;
      final c = map['c'];
      final v = map['v'];
      final s = map['s'] ?? createdAtColumn;
      if (c is! String || v is! String || c.isEmpty || v.isEmpty) return null;
      if (s is! String || !_columns.contains(s)) return null;
      return FeedCursor(createdAt: c, videoId: v, column: s);
    } on FormatException {
      return null;
    }
  }

  /// PostgREST `or` 필터: 커서보다 "뒤"(더 오래된) 행.
  /// 값은 따옴표로 감싸 `+`, `:` 등이 필터 문법과 섞이지 않게 한다.
  String toOrFilter() {
    final c = createdAt.replaceAll('"', '');
    final v = videoId.replaceAll('"', '');
    return '$column.lt."$c",and($column.eq."$c",video_id.lt."$v")';
  }
}
