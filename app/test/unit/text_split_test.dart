import 'package:flutter_test/flutter_test.dart';
import 'package:yt_summary/core/utils/text_split.dart';

void main() {
  group('splitSentences', () {
    test('마침표 뒤 공백 기준으로 나눈다', () {
      expect(splitSentences('첫 문장입니다. 두 번째입니다! 세 번째?  네 번째'),
          ['첫 문장입니다.', '두 번째입니다!', '세 번째?', '네 번째']);
    });
    test('소수점은 나누지 않는다', () {
      expect(splitSentences('성장률은 1.5배입니다. 끝.'), ['성장률은 1.5배입니다.', '끝.']);
    });
    test('빈 문자열은 빈 목록', () {
      expect(splitSentences('   '), isEmpty);
    });
  });

  group('splitHeadline', () {
    test('두 문장 이상이면 첫 문장이 제목', () {
      final r = splitHeadline('가장 바쁜 1초를 기준으로 설계합니다. 평균은 거의 변하지 않기 때문입니다.');
      expect(r.headline, '가장 바쁜 1초를 기준으로 설계합니다.');
      expect(r.body, '평균은 거의 변하지 않기 때문입니다.');
    });
    test('한 문장이면 제목 없음', () {
      final r = splitHeadline('한 문장뿐입니다.');
      expect(r.headline, isNull);
      expect(r.body, '한 문장뿐입니다.');
    });
    test('첫 문장이 길면 제목 없음', () {
      final long = '${'가' * 100}. 다음.';
      expect(splitHeadline(long).headline, isNull);
    });
  });
}
