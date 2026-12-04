/// 요약 문단을 읽기 좋게 나누는 도우미.
library;

/// 문장 끝(. ! ? 。 뒤에 공백) 기준으로 나눈다. `1.5`처럼 공백 없는 마침표는 나누지 않는다.
List<String> splitSentences(String text) {
  final t = text.trim();
  if (t.isEmpty) return const [];
  return t
      .split(RegExp(r'(?<=[.!?。])\s+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// 핵심 포인트를 "제목 문장 + 나머지 설명"으로 나눈다.
/// 문장이 하나뿐이거나 첫 문장이 너무 길면 제목 없이 전체를 설명으로 둔다.
({String? headline, String body}) splitHeadline(String text,
    {int maxHeadline = 90}) {
  final sentences = splitSentences(text);
  if (sentences.length < 2 || sentences.first.length > maxHeadline) {
    return (headline: null, body: text.trim());
  }
  return (headline: sentences.first, body: sentences.skip(1).join(' '));
}
