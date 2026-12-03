"""긴 자막 분할 로직 테스트."""

from ytsum.summarize.chunking import (
    estimate_tokens,
    needs_split,
    parse_chapters,
    split_transcript,
)

DESC = "소개\n0:00 시작\n10:00 본론\n1:00:00 마무리\n링크 https://x"


def test_토큰_추정은_보수적():
    assert estimate_tokens("가" * 250) == 100
    assert needs_split("가" * 400_000) and not needs_split("가" * 100_000)


def test_챕터_파싱():
    chapters = parse_chapters(DESC)
    assert [(c.start_sec, c.title) for c in chapters] == [
        (0, "시작"),
        (600, "본론"),
        (3600, "마무리"),
    ]


def test_챕터_조건_미충족이면_빈_목록():
    assert parse_chapters("0:00 a\n1:00 b") == []  # 3개 미만
    assert parse_chapters("1:00 a\n2:00 b\n3:00 c") == []  # 0초 시작 아님
    assert parse_chapters("0:00 a\n5:00 b\n3:00 c") == []  # 비오름차순


def _paragraphs(n):
    return "\n\n".join(f"문단 {i} " + "내용 " * 40 for i in range(n))


def test_챕터_없으면_길이로_분할하고_겹침을_둔다():
    text = _paragraphs(200)
    chunks = split_transcript(text, target_tokens=1000, overlap_chars=100)
    assert len(chunks) > 1
    assert all(len(c.text) <= 2500 + 100 + 10 for c in chunks)
    assert [c.index for c in chunks] == list(range(len(chunks)))
    # 모든 문단이 어딘가에는 포함된다
    joined = "\n".join(c.text for c in chunks)
    assert all(f"문단 {i} " in joined for i in range(200))
    # 겹침: 두 번째 조각은 첫 조각의 끝부분으로 시작한다
    assert chunks[1].text[:20] in chunks[0].text


def test_짧으면_한_조각():
    assert len(split_transcript(_paragraphs(3))) == 1


def test_챕터_경계로_분할한다():
    text = _paragraphs(300)
    chunks = split_transcript(
        text, duration_sec=7200, description=DESC, target_tokens=15_000, overlap_chars=0
    )
    titles = [c.title for c in chunks]
    assert len(chunks) >= 2
    assert titles[0] and "시작" in titles[0]
    assert any("마무리" in (t or "") for t in titles)


def test_한_문단이_너무_길어도_강제_분할한다():
    text = "단어 " * 5000
    chunks = split_transcript(text, target_tokens=1000, overlap_chars=0)
    assert len(chunks) >= 2 and all(len(c.text) <= 2500 for c in chunks)
