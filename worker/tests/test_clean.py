"""자막 정리 테스트."""

from ytsum.transcript.clean import clean_transcript


def test_효과음_태그를_제거한다():
    out = clean_transcript("[음악]\n안녕하세요 [박수] 여러분\n[Music]\n♪ la la ♪\n반갑습니다")
    assert "[" not in out and "♪" not in out
    assert "안녕하세요 여러분" in out and "반갑습니다" in out


def test_숫자_각주는_유지한다():
    assert "[1]" in clean_transcript("참고 문헌 [1] 에 나온다")


def test_공백과_빈_줄을_정리한다():
    assert clean_transcript("  가나   다 \n\n\n  라마  ") == "가나 다 라마"


def test_연속_중복_줄을_제거한다():
    assert clean_transcript("hello world\nhello world\nhello world\nnext") == "hello world next"


def test_롤링_자막을_합친다():
    text = (
        "오늘은 날씨가\n오늘은 날씨가 좋습니다\n오늘은 날씨가 좋습니다 그래서 산책을\n그래서 산책을"
    )
    assert clean_transcript(text) == "오늘은 날씨가 좋습니다 그래서 산책을"


def test_반복_어구를_줄인다():
    assert clean_transcript("네 네 네 네 알겠습니다") == "네 알겠습니다"
    # 두 번 반복은 강조일 수 있어 유지
    assert clean_transcript("정말 정말 좋다") == "정말 정말 좋다"


def test_긴_텍스트는_문단으로_나눈다():
    lines = [f"이것은 {i}번째 문장입니다." for i in range(200)]
    out = clean_transcript("\n".join(lines))
    assert out.count("\n\n") >= 3
    assert "0번째" in out and "199번째" in out


def test_빈_입력():
    assert clean_transcript("[음악]\n\n") == ""
