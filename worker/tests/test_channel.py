"""채널 식별 파싱 테스트 (네트워크 없음, 픽스처 HTML)."""

from pathlib import Path

import pytest

from ytsum.youtube.channel import ChannelResolveError, parse_channel_page

FIXTURES = Path(__file__).parent / "fixtures"


def test_채널_페이지에서_id_제목_아바타를_뽑는다():
    html = (FIXTURES / "channel_page.html").read_text(encoding="utf-8")
    ch = parse_channel_page(html, handle="@3blue1brown")
    assert ch.youtube_channel_id == "UCYO_jab_esuFRV4b17AJtAw"
    assert ch.title == "3Blue1Brown & Friends"  # HTML 엔티티 해제
    assert ch.thumbnail_url == "https://yt3.googleusercontent.com/avatar=s900-c-k"
    assert ch.handle == "@3blue1brown"


def test_메타_태그가_없으면_내장_JSON과_title로_대체한다():
    html = (FIXTURES / "channel_page_json_only.html").read_text(encoding="utf-8")
    ch = parse_channel_page(html)
    assert ch.youtube_channel_id == "UCabcdefghijklmnopqrstuv"
    assert ch.title == "어떤 채널"
    assert ch.thumbnail_url is None


def test_채널_id가_없으면_오류():
    with pytest.raises(ChannelResolveError):
        parse_channel_page("<html>동의 페이지</html>")
