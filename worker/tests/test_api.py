"""L4 로컬 API (docs/api.md) 테스트. 임시 DB + TestClient, 네트워크 없음."""

from contextlib import closing, contextmanager

import pytest
from fastapi.testclient import TestClient

from ytsum.api.app import create_app
from ytsum.api.auth import load_or_create_token
from ytsum.config import Settings
from ytsum.db.repository import SqliteRepository
from ytsum.db.sqlite import connect
from ytsum.summarize.models import SummaryResult
from ytsum.youtube.oembed import OembedPreview

TOKEN = "test-token"
AUTH = {"Authorization": f"Bearer {TOKEN}"}

LIST_ITEM_FIELDS = {
    "video_id", "youtube_video_id", "title", "channel_title", "thumbnail_url", "duration_sec",
    "published_at", "is_live_archive", "tldr", "content_type", "enriched", "is_read",
    "is_bookmarked", "created_at",
}  # fmt: skip
DETAIL_FIELDS = LIST_ITEM_FIELDS | {
    "key_points", "sections", "keywords", "sources", "confidence", "description", "youtube_url",
}  # fmt: skip
QUEUE_FIELDS = {
    "id", "kind", "url", "youtube_video_id", "title", "thumbnail_url", "status", "video_id",
    "error", "created_at", "handled_at",
}  # fmt: skip
CHANNEL_FIELDS = {
    "id", "youtube_channel_id", "title", "handle", "thumbnail_url", "is_active",
    "last_checked_at", "summary_count",
}  # fmt: skip


def _result(tldr):
    return SummaryResult.model_validate(
        {
            "tldr": tldr, "key_points": ["핵심"], "sections": [{"title": "t", "body": "b"}],
            "keywords": ["k"], "content_type": "talk", "gaps": [], "confidence": 0.9,
        }
    )  # fmt: skip


@pytest.fixture
def db_path(tmp_path):
    path = tmp_path / "api.db"
    with closing(connect(path)) as conn:
        repo = SqliteRepository(conn)
        ch = repo.upsert_channel(youtube_channel_id="UC1", title="채널1", handle="@one")
        repo.upsert_channel(youtube_channel_id="UC2", title="채널2")
        for i in range(5):
            vid = repo.upsert_video(
                youtube_video_id=f"vid{i:08d}",
                title=f"영상 {i}",
                source="cli",
                description="설명",
                channel_id=ch.id if i < 3 else None,
                duration_sec=600,
            )
            repo.save_summary(vid, _result(f"요약 {i}"), model="m", processing_sec=1)
            if i == 0:  # 보충된 요약 (sources/enriched)
                repo.save_enrichment(
                    vid,
                    tldr="보충 요약",
                    key_points=["핵심"],
                    sections=[{"title": "t", "body": "b", "enriched": True}],
                    keywords=["k"],
                    sources=[{"title": "문서", "url": "https://example.com"}],
                    confidence=0.8,
                )
            repo.update_video_status(vid, "done")
            conn.execute(
                "UPDATE summaries SET created_at = ? WHERE video_id = ?",
                (f"2026-12-0{i + 1}T00:00:00.000Z", vid),
            )
        conn.commit()
    return path


@pytest.fixture
def client(db_path, tmp_path):
    previews: list[str] = []

    def fake_preview(video_id):
        previews.append(video_id)
        return OembedPreview(title=f"미리보기 {video_id}", thumbnail_url="https://t/x.jpg")

    @contextmanager
    def factory():
        with closing(connect(db_path)) as conn:
            yield SqliteRepository(conn)

    app = create_app(
        Settings(config_path=tmp_path / "config.json", db_path=db_path),
        factory,
        token=TOKEN,
        preview=fake_preview,
    )
    with TestClient(app, headers=AUTH) as c:
        c.previews = previews
        yield c


def _bare(client):
    return TestClient(client.app)


def _assert_error(res, status, code):
    assert res.status_code == status, res.text
    body = res.json()
    assert set(body) == {"error"} and set(body["error"]) == {"code", "message"}
    assert body["error"]["code"] == code
    assert body["error"]["message"]


# ── 인증 ──
def test_health는_인증없이_열려있다(client):
    res = _bare(client).get("/health")
    assert res.status_code == 200
    body = res.json()
    assert body["status"] == "ok" and body["version"]


@pytest.mark.parametrize(
    "headers", [{}, {"Authorization": "Bearer wrong"}, {"Authorization": TOKEN}]
)
def test_토큰이_없거나_틀리면_401(client, headers):
    for method, path in [("get", "/summaries"), ("get", "/queue"), ("get", "/channels")]:
        _assert_error(getattr(_bare(client), method)(path, headers=headers), 401, "unauthorized")


def test_토큰_생성과_권한(tmp_path):
    path = tmp_path / "sub" / "config.json"
    token = load_or_create_token(path)
    assert len(token) >= 24 and (path.stat().st_mode & 0o777) == 0o600
    assert load_or_create_token(path) == token
    assert load_or_create_token(path, rotate=True) != token


# ── 요약 ──
def test_요약_목록_필드와_순서(client):
    body = client.get("/summaries").json()
    assert set(body) == {"items", "next_cursor"} and body["next_cursor"] is None
    assert len(body["items"]) == 5
    item = body["items"][0]
    assert set(item) == LIST_ITEM_FIELDS
    assert item["title"] == "영상 4"  # created_at 내림차순
    assert item["channel_title"] is None
    assert item["is_read"] is False and item["is_bookmarked"] is False
    assert item["is_live_archive"] is False and item["enriched"] is False
    assert item["created_at"].endswith("Z")
    assert body["items"][-1]["channel_title"] == "채널1"


def test_요약_페이지네이션(client):
    seen, cursor = [], None
    for _ in range(5):
        params = {"limit": 2, **({"cursor": cursor} if cursor else {})}
        body = client.get("/summaries", params=params).json()
        seen += [i["title"] for i in body["items"]]
        cursor = body["next_cursor"]
        if not cursor:
            break
    assert seen == [f"영상 {i}" for i in (4, 3, 2, 1, 0)]


def test_limit은_범위로_보정된다(client):
    assert len(client.get("/summaries", params={"limit": 1}).json()["items"]) == 1
    assert len(client.get("/summaries", params={"limit": 0}).json()["items"]) == 1
    assert len(client.get("/summaries", params={"limit": 999}).json()["items"]) == 5
    _assert_error(client.get("/summaries", params={"limit": "abc"}), 422, "invalid_request")


def test_요약_필터(client):
    channels = client.get("/channels").json()["items"]
    ch1 = next(c for c in channels if c["title"] == "채널1")
    by_channel = client.get("/summaries", params={"channel_id": ch1["id"]}).json()["items"]
    assert {i["title"] for i in by_channel} == {"영상 0", "영상 1", "영상 2"}

    target = by_channel[0]["video_id"]
    client.patch(f"/summaries/{target}", json={"is_bookmarked": True, "is_read": True})
    marked = client.get("/summaries", params={"bookmarked": "true"}).json()["items"]
    assert [i["video_id"] for i in marked] == [target]
    unread = client.get("/summaries", params={"unread": "true"}).json()["items"]
    assert len(unread) == 4 and target not in {i["video_id"] for i in unread}


def test_잘못된_cursor는_422(client):
    _assert_error(client.get("/summaries", params={"cursor": "###"}), 422, "invalid_request")


def test_요약_상세(client):
    video_id = client.get("/summaries").json()["items"][0]["video_id"]
    res = client.get(f"/summaries/{video_id}")
    assert res.status_code == 200
    body = res.json()
    assert set(body) == DETAIL_FIELDS
    assert body["youtube_url"] == f"https://www.youtube.com/watch?v={body['youtube_video_id']}"
    assert body["key_points"] == ["핵심"]
    assert body["sections"] == [{"title": "t", "body": "b", "enriched": False}]
    assert body["description"] == "설명"
    assert isinstance(body["sources"], list)
    assert isinstance(body["confidence"], float)


def test_보충된_요약의_sources와_sections(client):
    items = client.get("/summaries").json()["items"]
    enriched = items[-1]
    assert enriched["enriched"] is True and enriched["tldr"] == "보충 요약"
    body = client.get(f"/summaries/{enriched['video_id']}").json()
    assert body["sources"] == [{"title": "문서", "url": "https://example.com"}]
    assert body["sections"] == [{"title": "t", "body": "b", "enriched": True}]


def test_없는_요약은_404(client):
    _assert_error(client.get("/summaries/nope"), 404, "not_found")
    _assert_error(client.patch("/summaries/nope", json={"is_read": True}), 404, "not_found")


def test_요약_PATCH는_변경이_반영된다(client):
    video_id = client.get("/summaries").json()["items"][0]["video_id"]
    res = client.patch(f"/summaries/{video_id}", json={"is_read": True})
    assert res.status_code == 200 and set(res.json()) == DETAIL_FIELDS
    assert res.json()["is_read"] is True and res.json()["is_bookmarked"] is False
    res = client.patch(f"/summaries/{video_id}", json={"is_bookmarked": True})
    assert res.json()["is_read"] is True and res.json()["is_bookmarked"] is True
    assert client.get(f"/summaries/{video_id}").json()["is_bookmarked"] is True
    res = client.patch(f"/summaries/{video_id}", json={"is_read": False, "is_bookmarked": False})
    assert res.json()["is_read"] is False and res.json()["is_bookmarked"] is False
    _assert_error(
        client.patch(f"/summaries/{video_id}", json={"is_read": "x"}), 422, "invalid_request"
    )


# ── 대기열 ──
def test_큐_등록_3가지_결과(client, db_path):
    res = client.post(
        "/queue", json={"url": "공유: https://youtu.be/AAAAAAAAAAA?si=x", "kind": "summarize"}
    )
    assert res.status_code == 201
    body = res.json()
    assert set(body) == {"result", "item", "video_id"}
    assert body["result"] == "queued" and body["video_id"] is None
    assert set(body["item"]) == QUEUE_FIELDS
    assert body["item"]["status"] == "pending" and body["item"]["youtube_video_id"] == "AAAAAAAAAAA"
    assert body["item"]["title"] == "미리보기 AAAAAAAAAAA"

    again = client.post(
        "/queue", json={"url": "https://www.youtube.com/watch?v=AAAAAAAAAAA", "kind": "summarize"}
    )
    assert again.status_code == 201
    assert again.json()["result"] == "already_queued"
    assert again.json()["item"]["id"] == body["item"]["id"]

    done = client.get("/summaries").json()["items"][0]
    res = client.post(
        "/queue", json={"url": f"https://youtu.be/{done['youtube_video_id']}", "kind": "summarize"}
    )
    assert res.status_code == 201
    assert res.json() == {
        "result": "already_summarized",
        "item": None,
        "video_id": done["video_id"],
    }


def test_큐_등록_422(client):
    _assert_error(
        client.post("/queue", json={"url": "링크 없음", "kind": "summarize"}),
        422,
        "invalid_request",
    )
    res = client.post(
        "/queue", json={"url": "https://www.youtube.com/@3blue1brown", "kind": "summarize"}
    )
    _assert_error(res, 422, "invalid_request")
    assert res.json()["error"]["message"] == "영상 URL이 아닙니다"
    _assert_error(
        client.post("/queue", json={"url": "https://youtu.be/AAAAAAAAAAA", "kind": "x"}),
        422,
        "invalid_request",
    )
    _assert_error(client.post("/queue", json={"kind": "summarize"}), 422, "invalid_request")


def test_채널_구독_예약(client):
    res = client.post(
        "/queue", json={"url": "https://www.youtube.com/@newchannel", "kind": "subscribe"}
    )
    assert res.status_code == 201
    assert res.json()["result"] == "queued" and res.json()["item"]["kind"] == "subscribe"


def test_큐_조회와_pending_count(client):
    client.post("/queue", json={"url": "https://youtu.be/AAAAAAAAAAA", "kind": "summarize"})
    client.post("/queue", json={"url": "https://youtu.be/BBBBBBBBBBB", "kind": "summarize"})
    body = client.get("/queue").json()
    assert set(body) == {"items", "pending_count"} and body["pending_count"] == 2
    assert [i["youtube_video_id"] for i in body["items"]] == [
        "BBBBBBBBBBB",
        "AAAAAAAAAAA",
    ]  # 최신순
    assert client.get("/queue", params={"status": "done"}).json()["items"] == []
    both = client.get("/queue", params={"status": "pending,failed"}).json()
    assert len(both["items"]) == 2
    _assert_error(client.get("/queue", params={"status": "bogus"}), 422, "invalid_request")


def test_큐_삭제_204_404_409(client, db_path):
    item = client.post(
        "/queue", json={"url": "https://youtu.be/AAAAAAAAAAA", "kind": "summarize"}
    ).json()["item"]
    res = client.delete(f"/queue/{item['id']}")
    assert res.status_code == 204 and res.content == b""
    assert client.get("/queue").json()["items"] == []
    _assert_error(client.delete(f"/queue/{item['id']}"), 404, "not_found")

    item2 = client.post(
        "/queue", json={"url": "https://youtu.be/BBBBBBBBBBB", "kind": "summarize"}
    ).json()["item"]
    with closing(connect(db_path)) as conn:
        SqliteRepository(conn).update_share_request(item2["id"], "processing")
    _assert_error(client.delete(f"/queue/{item2['id']}"), 409, "conflict")


# ── 채널 ──
def test_채널_목록과_토글_삭제(client):
    body = client.get("/channels").json()
    assert set(body) == {"items"} and len(body["items"]) == 2
    ch = next(c for c in body["items"] if c["title"] == "채널1")
    assert set(ch) == CHANNEL_FIELDS
    assert ch["summary_count"] == 3 and ch["is_active"] is True and ch["handle"] == "@one"

    res = client.patch(f"/channels/{ch['id']}", json={"is_active": False})
    assert res.status_code == 200 and set(res.json()) == CHANNEL_FIELDS
    assert res.json()["is_active"] is False

    res = client.delete(f"/channels/{ch['id']}")
    assert res.status_code == 204
    assert len(client.get("/channels").json()["items"]) == 1
    assert len(client.get("/summaries").json()["items"]) == 5  # 요약은 남는다
    _assert_error(client.delete(f"/channels/{ch['id']}"), 404, "not_found")
    _assert_error(client.patch("/channels/nope", json={"is_active": True}), 404, "not_found")
    _assert_error(client.patch(f"/channels/{ch['id']}", json={}), 422, "invalid_request")


def test_없는_경로는_봉투_404(client):
    _assert_error(client.get("/nope"), 404, "not_found")


def test_예기치_못한_오류는_500_봉투(db_path, tmp_path):
    @contextmanager
    def broken():
        raise RuntimeError("boom")
        yield

    app = create_app(Settings(config_path=tmp_path / "c.json"), broken, token=TOKEN)
    with TestClient(app, headers=AUTH, raise_server_exceptions=False) as c:
        _assert_error(c.get("/summaries"), 500, "internal")


# ── 스레드 회귀 ──
def test_기본_repo_factory_앱은_반복_요청이_모두_200이다(tmp_path):
    """default_repo_factory 연결은 의존성/엔드포인트 스레드가 달라도 오류가 없어야 한다."""
    settings = Settings(config_path=tmp_path / "config.json", db_path=tmp_path / "real.db")
    app = create_app(settings, token=TOKEN)
    with TestClient(app, headers=AUTH) as c:
        for _ in range(20):
            assert c.get("/summaries").status_code == 200
            assert c.get("/channels").status_code == 200
            assert c.get("/queue").status_code == 200


def test_check_same_thread_false_연결은_다른_스레드에서_쓸_수_있다(tmp_path):
    import threading

    with closing(connect(tmp_path / "thr.db", check_same_thread=False)) as conn:
        errors: list[BaseException] = []

        def work():
            try:
                conn.execute("SELECT 1").fetchone()
            except BaseException as e:  # noqa: BLE001
                errors.append(e)

        t = threading.Thread(target=work)
        t.start()
        t.join()
        assert errors == []
