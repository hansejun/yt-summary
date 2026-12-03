import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/utils/formatters.dart';
import 'package:yt_summary/core/utils/youtube_url.dart';

void main() {
  group('parseYoutubeUrl', () {
    final cases = <String, String>{
      'https://youtu.be/dQw4w9WgXcQ': 'dQw4w9WgXcQ',
      'https://youtu.be/dQw4w9WgXcQ?si=abc': 'dQw4w9WgXcQ',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=30s': 'dQw4w9WgXcQ',
      'https://m.youtube.com/watch?v=dQw4w9WgXcQ': 'dQw4w9WgXcQ',
      'https://www.youtube.com/live/5qap5aO4i9A?feature=share': '5qap5aO4i9A',
      'https://www.youtube.com/shorts/abcDEF12345': 'abcDEF12345',
      'youtube.com/watch?v=dQw4w9WgXcQ': 'dQw4w9WgXcQ',
    };
    cases.forEach((input, id) {
      test('영상: $input', () {
        final r = parseYoutubeUrl(input);
        expect(r, isNotNull);
        expect(r!.isVideo, isTrue);
        expect(r.videoId, id);
      });
    });

    test('공유 시트 텍스트에서 첫 번째 URL을 찾는다', () {
      final r = parseYoutubeUrl(
          '이 영상 좋아요! https://youtu.be/dQw4w9WgXcQ?si=xyz 꼭 보세요 https://youtu.be/other12345');
      expect(r!.videoId, 'dQw4w9WgXcQ');
    });

    test('채널: @handle, /channel/UC...', () {
      final a = parseYoutubeUrl('https://www.youtube.com/@fireship')!;
      expect(a.isChannel, isTrue);
      expect(a.channelRef, '@fireship');
      final b = parseYoutubeUrl(
          'https://www.youtube.com/channel/UCsBjURrPoezykLs9EqgamOA')!;
      expect(b.channelRef, 'UCsBjURrPoezykLs9EqgamOA');
    });

    test('YouTube URL이 없으면 null', () {
      expect(parseYoutubeUrl('안녕하세요'), isNull);
      expect(parseYoutubeUrl('https://example.com/watch?v=abc'), isNull);
      expect(parseYoutubeUrl('https://www.youtube.com/'), isNull);
    });
  });

  group('formatters', () {
    test('formatDuration', () {
      expect(formatDuration(null), '');
      expect(formatDuration(65), '1:05');
      expect(formatDuration(3600), '1:00:00');
      expect(formatDuration(10860), '3:01:00');
    });

    test('formatRelative', () {
      final now = DateTime.utc(2026, 12, 3, 12);
      expect(
          formatRelative(now.subtract(const Duration(seconds: 10)), now: now),
          '방금 전');
      expect(formatRelative(now.subtract(const Duration(minutes: 5)), now: now),
          '5분 전');
      expect(formatRelative(now.subtract(const Duration(hours: 3)), now: now),
          '3시간 전');
      expect(formatRelative(now.subtract(const Duration(days: 2)), now: now),
          '2일 전');
    });
  });
}
