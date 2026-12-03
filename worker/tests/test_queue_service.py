"""POST /queue 규칙 (docs/api.md) 테스트. oEmbed는 가짜."""

import pytest

from ytsum.services.queue import NotAVideoUrlError, NoYoutubeUrlError, QueueError, enqueue
from ytsum.summarize.models import SummaryResult
from ytsum.youtube.oembed import OembedPreview

VID = "jNQXAC9IVRw"
SHARE = f"이 영상 봐 https://youtu.be/{VID}?si=abc"


def preview(video_id):
    return OembedPreview(
        title="미리보기 제목", thumbnail_url="http://t/x.jpg", author_name="채널명"
    )


def no_preview(video_id):
    return None


def test_공유_문구에서_URL을_찾아_등록(repo):
    res = enqueue(repo, SHARE, "summarize", preview=preview)
    assert res.result == "queued" and res.item.kind == "summarize"
    assert res.item.youtube_video_id == VID and res.item.title == "미리보기 제목"
    assert res.item.thumbnail_url == "http://t/x.jpg"
    assert res.item.url == f"https://www.youtube.com/watch?v={VID}"  # si 파라미터 제거


def test_미리보기_실패해도_등록은_성공(repo):
    res = enqueue(repo, SHARE, "summarize", preview=no_preview)
    assert res.result == "queued" and res.item.title is None


def test_중복_예약은_already_queued(repo):
    first = enqueue(repo, SHARE, "summarize", preview=no_preview)
    again = enqueue(repo, f"https://www.youtube.com/watch?v={VID}", "summarize", preview=no_preview)
    assert again.result == "already_queued" and again.item.id == first.item.id
    assert len(repo.list_share_requests()) == 1


def test_이미_요약된_영상은_already_summarized(repo):
    vid = repo.upsert_video(youtube_video_id=VID, title="이미 있음", source="cli")
    repo.save_summary(
        vid,
        SummaryResult.model_validate(
            {
                "tldr": "t",
                "key_points": [],
                "sections": [],
                "keywords": [],
                "content_type": "talk",
                "gaps": [],
                "confidence": 0.9,
            }
        ),
        model="m",
        processing_sec=1,
    )
    repo.update_video_status(vid, "done")
    res = enqueue(repo, SHARE, "summarize", preview=preview)
    assert res.result == "already_summarized" and res.video_id == vid and res.item is None
    assert repo.list_share_requests() == []


def test_failed나_skipped_영상은_다시_예약할_수_있다(repo):
    vid = repo.upsert_video(youtube_video_id=VID, title="x", source="rss", status="skipped")
    assert vid
    assert enqueue(repo, SHARE, "summarize", preview=no_preview).result == "queued"


def test_URL이_없으면_오류(repo):
    with pytest.raises(NoYoutubeUrlError):
        enqueue(repo, "그냥 텍스트 https://example.com", "summarize")


def test_요약_예약에_채널_URL이면_오류(repo):
    with pytest.raises(NotAVideoUrlError, match="영상 URL이 아닙니다"):
        enqueue(repo, "https://www.youtube.com/@3blue1brown", "summarize")
    assert issubclass(NotAVideoUrlError, QueueError)


def test_구독_채널_URL(repo):
    res = enqueue(repo, "https://www.youtube.com/@3blue1brown", "subscribe")
    assert res.result == "queued" and res.item.kind == "subscribe"
    assert res.item.youtube_video_id is None and res.item.title == "@3blue1brown"
    again = enqueue(repo, "youtube.com/@3blue1brown", "subscribe")
    assert again.result == "already_queued" and again.item.id == res.item.id


def test_구독에_영상_URL이면_영상의_채널을_구독_대상으로(repo):
    res = enqueue(repo, SHARE, "subscribe", preview=preview)
    assert res.result == "queued" and res.item.kind == "subscribe"
    assert res.item.youtube_video_id == VID and res.item.title == "채널명"  # 채널명 미리보기
    # 같은 채널의 영상이 DB에 있고 그 채널이 이미 구독 중이면 예약하지 않는다
    ch = repo.upsert_channel(youtube_channel_id="UC" + "a" * 22, title="구독중")
    repo.upsert_video(youtube_video_id="otherVid001", title="x", source="rss", channel_id=ch.id)
    res = enqueue(repo, "https://youtu.be/otherVid001", "subscribe", preview=preview)
    assert res.result == "already_queued" and res.item is None and "구독 중" in res.message


def test_이미_구독한_채널_URL은_예약하지_않는다(repo):
    repo.upsert_channel(youtube_channel_id="UC" + "a" * 22, title="구독중", handle="@abc")
    assert enqueue(repo, "https://www.youtube.com/@ABC", "subscribe").item is None
    assert enqueue(repo, f"https://www.youtube.com/channel/UC{'a' * 22}", "subscribe").item is None
