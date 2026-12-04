/// 초 단위 길이를 `1:02:03` / `12:34` 형태로.
String formatDuration(int? seconds) {
  if (seconds == null || seconds <= 0) return '';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// "방금 전", "3시간 전", "2일 전", "2026.11.03" 형태의 상대 시각.
String formatRelative(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final base = now ?? DateTime.now();
  final diff = base.difference(time);
  if (diff.inSeconds < 60) return '방금 전';
  if (diff.inMinutes < 60) return '${diff.inMinutes}분 전';
  if (diff.inHours < 24) return '${diff.inHours}시간 전';
  if (diff.inDays < 7) return '${diff.inDays}일 전';
  final l = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}.${two(l.month)}.${two(l.day)}';
}

/// `2026.11.03` 형태의 날짜 (현지 시각).
String formatDate(DateTime? time) {
  if (time == null) return '';
  final l = time.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}.${two(l.month)}.${two(l.day)}';
}

/// 업로드 날짜 표시: 일주일 이내면 "3일 전", 그 이상이면 "2026.11.03".
String formatUploaded(DateTime? time, {DateTime? now}) {
  if (time == null) return '';
  final base = now ?? DateTime.now();
  return base.difference(time).inDays < 7
      ? formatRelative(time, now: base)
      : formatDate(time);
}

/// 읽는 데 걸리는 대략적인 시간(분). 한국어 기준 분당 약 500자.
int estimateReadMinutes(int chars) => (chars / 500).ceil().clamp(1, 999);

/// 큰 수를 한국어 단위로: 950 → "950", 12300 → "1.2만", 7000000 → "700만", 120000000 → "1.2억".
String formatCount(int? n) {
  if (n == null) return '';
  String trim(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  if (n < 10000) return '$n';
  if (n < 100000000) {
    final man = n / 10000;
    return man >= 100 ? '${man.floor()}만' : '${trim(man)}만';
  }
  return '${trim(n / 100000000)}억';
}
