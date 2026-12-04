"""메타데이터 파싱 테스트 (네트워크 없음, 손으로 만든 HTML 픽스처)."""

import json

import pytest

from ytsum.youtube.metadata import (
    MetadataError,
    extract_player_response,
    parse_oembed,
    parse_player_response,
)

PLAYER = {
    "playabilityStatus": {"status": "OK"},
    "videoDetails": {
        "videoId": "abcdefghijk",
        "title": "테스트 영상 {중괄호}",
        "lengthSeconds": "7265",
        "channelId": "UCuAXFkgsw1L7xaCfnd5JJOw",
        "isLiveContent": True,
        "shortDescription": "0:00 시작\n5:00 본론",
        "thumbnail": {"thumbnails": [{"url": "small"}, {"url": "big"}]},
        "author": "테스트 채널",
    },
    "microformat": {
        "playerMicroformatRenderer": {
            "publishDate": "2024-05-06T10:00:00-07:00",
            "liveBroadcastDetails": {"isLiveNow": False},
        }
    },
}
HTML = (
    "<html><script>var x = 1;</script><script>var ytInitialPlayerResponse = "
    + json.dumps(PLAYER, ensure_ascii=False)
    + ";var meta = document.createElement('div');</script></html>"
)


def test_HTML에서_playerResponse를_추출한다():
    data = extract_player_response(HTML)
    assert data is not None and data["videoDetails"]["title"] == "테스트 영상 {중괄호}"


def test_마커가_없으면_None():
    assert extract_player_response("<html></html>") is None


def test_메타데이터로_변환한다():
    meta = parse_player_response("abcdefghijk", extract_player_response(HTML))
    assert meta.title == "테스트 영상 {중괄호}"
    assert meta.channel_id == "UCuAXFkgsw1L7xaCfnd5JJOw"
    assert meta.channel_title == "테스트 채널"
    assert meta.duration_sec == 7265
    assert meta.is_live_archive is True
    assert meta.thumbnail_url == "big"
    assert meta.published_at == "2024-05-06T17:00:00Z"


def test_일반_영상은_라이브_아님():
    data = json.loads(json.dumps(PLAYER))
    data["videoDetails"]["isLiveContent"] = False
    del data["microformat"]["playerMicroformatRenderer"]["liveBroadcastDetails"]
    assert parse_player_response("abcdefghijk", data).is_live_archive is False


def test_진행중_라이브는_오류():
    data = json.loads(json.dumps(PLAYER))
    data["videoDetails"]["isLive"] = True
    with pytest.raises(MetadataError):
        parse_player_response("abcdefghijk", data)


def test_videoDetails가_없으면_오류():
    with pytest.raises(MetadataError, match="비공개"):
        parse_player_response("x", {"playabilityStatus": {"reason": "비공개 영상"}})


def test_oembed_변환():
    meta = parse_oembed("abcdefghijk", {"title": "T", "author_name": "A", "thumbnail_url": "u"})
    assert (meta.title, meta.channel_title, meta.thumbnail_url, meta.source) == (
        "T",
        "A",
        "u",
        "oembed",
    )


def test_다시보기_처리중인_라이브는_보류():
    from ytsum.youtube.metadata import LiveNotReadyError

    data = json.loads(json.dumps(PLAYER))
    data["videoDetails"]["isPostLiveDvr"] = True
    with pytest.raises(LiveNotReadyError, match="처리 중"):
        parse_player_response("abcdefghijk", data)
