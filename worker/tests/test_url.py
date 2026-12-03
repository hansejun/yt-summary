"""YouTube URL 파싱 테스트."""

import pytest

from ytsum.youtube.url import find_youtube_url, parse_youtube_url

VID = "dQw4w9WgXcQ"
CHAN = "UCuAXFkgsw1L7xaCfnd5JJOw"


@pytest.mark.parametrize(
    "url",
    [
        f"https://www.youtube.com/watch?v={VID}",
        f"https://youtube.com/watch?v={VID}&t=42s&si=abc",
        f"https://m.youtube.com/watch?v={VID}",
        f"https://youtu.be/{VID}",
        f"https://youtu.be/{VID}?si=xyz&t=10",
        f"https://www.youtube.com/live/{VID}?si=a",
        f"https://www.youtube.com/shorts/{VID}",
        f"https://www.youtube.com/embed/{VID}",
        f"youtube.com/watch?v={VID}",
        f"https://www.youtube.com/watch?feature=share&v={VID}",
    ],
)
def test_영상_URL을_파싱한다(url):
    parsed = parse_youtube_url(url)
    assert parsed is not None and parsed.kind == "video" and parsed.video_id == VID


def test_채널_URL을_파싱한다():
    by_id = parse_youtube_url(f"https://www.youtube.com/channel/{CHAN}")
    assert by_id and by_id.kind == "channel" and by_id.channel_id == CHAN
    by_handle = parse_youtube_url("https://www.youtube.com/@some.handle?si=1")
    assert by_handle and by_handle.handle == "@some.handle" and by_handle.channel_id is None


@pytest.mark.parametrize(
    "url",
    [
        "https://example.com/watch?v=" + VID,
        "https://www.youtube.com/",
        "https://youtu.be/short",
        "",
    ],
)
def test_잘못된_URL은_None(url):
    assert parse_youtube_url(url) is None


def test_공유_문구에서_첫_YouTube_URL을_찾는다():
    text = f"이 영상 좀 보세요 https://example.com/a 그리고 https://youtu.be/{VID}?si=abc 끝."
    parsed = find_youtube_url(text)
    assert parsed and parsed.video_id == VID


def test_URL_끝의_문장부호는_무시한다():
    parsed = find_youtube_url(f"(https://www.youtube.com/watch?v={VID}).")
    assert parsed and parsed.video_id == VID


def test_영상_ID_단독_입력도_허용한다():
    parsed = find_youtube_url(VID)
    assert parsed and parsed.video_id == VID


def test_URL이_없으면_None():
    assert find_youtube_url("안녕하세요 링크 없음") is None
