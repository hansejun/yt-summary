"""L2 저장소 기능: 채널·대기열·요약 목록(커서)·읽음/북마크."""

import pytest

from ytsum.db.models import DuplicateShareRequestError, InvalidCursorError
from ytsum.summarize.models import SummaryResult


def _result(tldr="요약"):
    return SummaryResult.model_validate(
        {
            "tldr": tldr, "key_points": ["a"], "sections": [{"title": "t", "body": "b"}],
            "keywords": ["k"], "content_type": "talk", "gaps": [], "confidence": 0.9,
        }
    )  # fmt: skip


def _summarized(repo, vid, *, channel_id=None, created_at="2026-12-01T00:00:00.000Z"):
    video_id = repo.upsert_video(
        youtube_video_id=vid, title=f"영상 {vid}", source="cli", channel_id=channel_id
    )
    repo.save_summary(video_id, _result(f"요약 {vid}"), model="m", processing_sec=1)
    repo.update_video_status(video_id, "done")
    repo.conn.execute(
        "UPDATE summaries SET created_at = %s WHERE video_id = %s", (created_at, video_id)
    )
    return video_id


def test_채널_upsert_조회_토글_삭제(repo):
    ch = repo.upsert_channel(youtube_channel_id="UC1", title="A", handle="@a")
    again = repo.upsert_channel(youtube_channel_id="UC1", title="A2", thumbnail_url="http://x")
    assert again.id == ch.id and again.title == "A2" and again.handle == "@a"  # handle 유지
    assert repo.find_channel("@A").id == ch.id  # 대소문자 무시
    assert repo.find_channel("a").id == ch.id  # @ 생략
    assert repo.find_channel("UC1").id == ch.id and repo.find_channel(ch.id).id == ch.id
    assert repo.find_channel("없음") is None

    vid = _summarized(repo, "vvvvvvvvv01", channel_id=ch.id)
    assert repo.list_channels()[0].summary_count == 1
    assert repo.set_channel_active(ch.id, False).is_active is False
    assert repo.list_channels(active_only=True) == []

    assert repo.delete_channel(ch.id) is True and repo.delete_channel(ch.id) is False
    video = repo.get_video_by_youtube_id("vvvvvvvvv01")
    assert video.channel_id is None and repo.get_summary_detail(vid) is not None


def test_대기열_생성_조회_상태전이_삭제(repo):
    a = repo.create_share_request(
        kind="summarize", url="u1", youtube_video_id="vvvvvvvvv01", title="A"
    )
    assert a.status == "pending" and a.handled_at is None
    # 같은 영상의 진행 중 요약 예약은 하나만
    with pytest.raises(DuplicateShareRequestError):
        repo.create_share_request(kind="summarize", url="u1", youtube_video_id="vvvvvvvvv01")
    assert (
        repo.find_active_share_request(kind="summarize", youtube_video_id="vvvvvvvvv01").id == a.id
    )

    repo.update_share_request(a.id, "processing")
    assert repo.get_share_request(a.id).status == "processing"
    vid = repo.upsert_video(youtube_video_id="vvvvvvvvv01", title="A", source="share")
    repo.update_share_request(a.id, "done", video_id=vid)
    done = repo.get_share_request(a.id)
    assert done.status == "done" and done.video_id == vid and done.handled_at
    # 완료 후에는 같은 영상 재예약 가능, pending이 아니면 삭제 불가
    b = repo.create_share_request(kind="summarize", url="u1", youtube_video_id="vvvvvvvvv01")
    assert repo.delete_pending_share_request(a.id) is False
    assert repo.delete_pending_share_request(b.id) is True
    assert repo.get_share_request(b.id) is None


def test_대기열_목록_순서와_실패_되돌리기(repo):
    first = repo.create_share_request(kind="summarize", url="u1", youtube_video_id="vvvvvvvvv01")
    second = repo.create_share_request(kind="subscribe", url="u2")
    repo.conn.execute(
        "UPDATE share_requests SET created_at = '2026-12-01T00:00:00.000Z' WHERE id = %s",
        (first.id,),
    )
    repo.conn.execute(
        "UPDATE share_requests SET created_at = '2026-12-02T00:00:00.000Z' WHERE id = %s",
        (second.id,),
    )
    assert [r.id for r in repo.list_share_requests()] == [second.id, first.id]  # 최신순
    assert [r.id for r in repo.list_share_requests(["pending"], oldest_first=True)] == [
        first.id,
        second.id,
    ]
    assert repo.count_share_requests("pending") == 2

    repo.update_share_request(first.id, "failed", error="boom")
    # 실패 중에 같은 영상이 다시 예약되면, 되돌릴 때 중복이 되므로 실패 건은 삭제된다
    repo.create_share_request(kind="summarize", url="u1", youtube_video_id="vvvvvvvvv01")
    assert repo.reset_failed_share_requests() == 0
    assert repo.get_share_request(first.id) is None


def test_영상_상태별_조회와_pending_순서(repo):
    repo.upsert_video(
        youtube_video_id="rss00000001",
        title="r-new",
        source="rss",
        published_at="2026-12-02T00:00:00Z",
    )
    repo.upsert_video(
        youtube_video_id="rss00000002",
        title="r-old",
        source="rss",
        published_at="2026-11-01T00:00:00Z",
    )
    repo.upsert_video(youtube_video_id="shr00000001", title="share", source="share")
    repo.upsert_video(youtube_video_id="skp00000001", title="skip", source="rss", status="skipped")
    titles = [v.title for v in repo.list_pending_videos()]
    assert titles == ["share", "r-old", "r-new"]  # 공유 먼저, RSS는 게시일 오래된 순
    assert [v.title for v in repo.list_videos_by_status(["skipped"])] == ["skip"]

    v = repo.get_video_by_youtube_id("skp00000001")
    repo.requeue_video(v.id, source="share")
    assert repo.get_video_by_youtube_id("skp00000001").status == "pending"
    assert repo.get_video_by_youtube_id("skp00000001").source == "share"


def test_실패_영상과_멈춘_영상_되돌리기(repo, backdate):
    f = repo.upsert_video(youtube_video_id="fail0000001", title="f", source="cli")
    repo.update_video_status(f, "failed", "에러")
    s = repo.upsert_video(youtube_video_id="stuck000001", title="s", source="cli")
    repo.update_video_status(s, "summarizing")
    assert repo.reset_stuck_videos() == 0  # 방금 갱신 → 멈춘 게 아님
    backdate("videos", "updated_at", "2020-01-01T00:00:00Z", "id = %s", (s,))
    assert repo.reset_failed_videos() == 1 and repo.reset_stuck_videos() == 1
    assert {v.status for v in repo.list_videos_by_status(["pending"])} == {"pending"}
    assert len(repo.list_pending_videos()) == 2


def test_요약_목록_커서_페이지네이션과_필터(repo):
    ch = repo.upsert_channel(youtube_channel_id="UC1", title="채널")
    ids = [
        _summarized(repo, f"vvvvvvvvv0{i}", channel_id=ch.id if i % 2 else None,
                    created_at=f"2026-12-0{i}T00:00:00.000Z")
        for i in range(1, 6)
    ]  # fmt: skip
    page1 = repo.list_summaries(limit=2)
    assert [i.youtube_video_id for i in page1.items] == ["vvvvvvvvv05", "vvvvvvvvv04"]
    assert page1.next_cursor
    page2 = repo.list_summaries(limit=2, cursor=page1.next_cursor)
    assert [i.youtube_video_id for i in page2.items] == ["vvvvvvvvv03", "vvvvvvvvv02"]
    page3 = repo.list_summaries(limit=2, cursor=page2.next_cursor)
    assert [i.youtube_video_id for i in page3.items] == [
        "vvvvvvvvv01"
    ] and page3.next_cursor is None

    only_ch = repo.list_summaries(channel_id=ch.id)
    assert {i.youtube_video_id for i in only_ch.items} == {
        "vvvvvvvvv01",
        "vvvvvvvvv03",
        "vvvvvvvvv05",
    }
    assert only_ch.items[0].channel_title == "채널"

    repo.update_summary_flags(ids[0], is_bookmarked=True)
    repo.update_summary_flags(ids[1], is_read=True)
    assert [i.video_id for i in repo.list_summaries(bookmarked=True).items] == [ids[0]]
    assert ids[1] not in [i.video_id for i in repo.list_summaries(unread=True).items]
    with pytest.raises(InvalidCursorError):
        repo.list_summaries(cursor="!!!잘못")


def test_요약_상세와_플래그_갱신(repo):
    vid = _summarized(repo, "vvvvvvvvv01")
    repo.conn.execute("UPDATE videos SET description = '설명란' WHERE id = %s", (vid,))
    d = repo.get_summary_detail(vid)
    assert d.key_points == ["a"] and d.sections[0].enriched is False and d.sources == []
    assert d.description == "설명란" and d.youtube_url.endswith("watch?v=vvvvvvvvv01")
    assert d.channel_title is None and d.confidence == 0.9
    d = repo.update_summary_flags(vid, is_read=True)  # is_bookmarked 미지정 → 유지
    assert d.is_read is True and d.is_bookmarked is False
    d = repo.update_summary_flags(vid, is_bookmarked=True)
    assert d.is_read is True and d.is_bookmarked is True
    missing = "00000000-0000-0000-0000-000000000000"
    assert repo.get_summary_detail(missing) is None
    assert repo.update_summary_flags(missing, is_read=True) is None


def test_보충_저장은_섹션_출처_플래그를_갱신한다(repo):
    vid = _summarized(repo, "vvvvvvvvv01")
    repo.save_enrichment(
        vid,
        tldr="새 요약",
        key_points=["x"],
        sections=[{"title": "t", "body": "보강", "enriched": True}],
        keywords=["k"],
        sources=[{"title": "문서", "url": "https://example.com"}],
        confidence=0.95,
    )
    d = repo.get_summary_detail(vid)
    assert d.enriched and d.sections[0].enriched and d.sources[0].url == "https://example.com"
    assert d.confidence == 0.95 and d.tldr == "새 요약"


def test_같은_시각의_요약도_커서로_빠짐없이_넘긴다(repo):
    same = "2026-12-01T00:00:00.123456Z"
    ids = [_summarized(repo, f"vvvvvvvvv0{i}", created_at=same) for i in range(1, 5)]
    seen: list[str] = []
    cursor = None
    while True:
        page = repo.list_summaries(limit=3, cursor=cursor)
        seen += [i.video_id for i in page.items]
        cursor = page.next_cursor
        if not cursor:
            break
    assert sorted(seen) == sorted(ids) and len(seen) == 4


def test_형식이_틀린_커서는_InvalidCursorError(repo):
    import base64

    bad = base64.urlsafe_b64encode(b"not-a-date|not-a-uuid").decode()
    with pytest.raises(InvalidCursorError):
        repo.list_summaries(cursor=bad)
