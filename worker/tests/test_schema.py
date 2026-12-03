"""Supabase 마이그레이션 스키마의 기본 동작 테스트 (로컬 Postgres)."""

import psycopg
import pytest

APP_TABLES = {"app_owner", "channels", "videos", "transcripts", "summaries", "share_requests"}


def test_필수_테이블과_뷰가_있다(repo):
    rows = repo.conn.execute(
        "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'"
    ).fetchall()
    names = {r["table_name"] for r in rows}
    assert APP_TABLES <= names and {"summary_feed", "channel_list"} <= names


def test_같은_영상의_대기중_요약_예약은_하나만_허용한다(repo):
    insert = (
        "INSERT INTO share_requests (kind, url, youtube_video_id, status) "
        "VALUES ('summarize', 'https://youtu.be/abc', 'abc', %s) RETURNING id"
    )
    first = repo.conn.execute(insert, ("pending",)).fetchone()["id"]
    with pytest.raises(psycopg.errors.UniqueViolation):
        repo.conn.execute(insert, ("pending",))
    # 처리 완료된 예약이 있으면 같은 영상을 다시 예약할 수 있다
    repo.conn.execute("UPDATE share_requests SET status = 'done' WHERE id = %s", (first,))
    repo.conn.execute(insert, ("pending",))


def test_영상_상태는_정해진_값만_허용한다(repo):
    with pytest.raises(psycopg.errors.CheckViolation):
        repo.conn.execute(
            "INSERT INTO videos (youtube_video_id, title, status, source) "
            "VALUES ('abc', 't', 'unknown', 'cli')"
        )


def test_영상_수정시_updated_at이_갱신된다(repo, backdate):
    repo.conn.execute(
        "INSERT INTO videos (youtube_video_id, title, source) VALUES ('abc', 't', 'cli')"
    )
    backdate("videos", "updated_at", "2000-01-01T00:00:00Z", "youtube_video_id = %s", ("abc",))
    repo.conn.execute("UPDATE videos SET status = 'done' WHERE youtube_video_id = 'abc'")
    row = repo.conn.execute("SELECT updated_at FROM videos").fetchone()
    assert row["updated_at"].year >= 2026


def test_요약_뷰는_채널명을_coalesce한다(repo):
    vid = repo.upsert_video(
        youtube_video_id="abc", title="t", source="cli", channel_title="메타채널"
    )
    repo.conn.execute("INSERT INTO summaries (video_id, tldr) VALUES (%s, '요약')", (vid,))
    row = repo.conn.execute("SELECT channel_title, youtube_url FROM summary_feed").fetchone()
    assert row["channel_title"] == "메타채널" and row["youtube_url"].endswith("watch?v=abc")
