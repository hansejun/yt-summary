"""SQLite 스키마 기본 동작 테스트."""

import sqlite3
from contextlib import closing

import pytest

from ytsum.db.sqlite import connect


@pytest.fixture
def conn(tmp_path):
    with closing(connect(tmp_path / "test.db")) as c:
        yield c


def test_스키마는_여러_번_적용해도_안전하다(tmp_path):
    path = tmp_path / "test.db"
    connect(path).close()
    with closing(connect(path)) as c:
        names = {r["name"] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    assert {"channels", "videos", "transcripts", "summaries", "share_requests"} <= names


def test_WAL_모드로_열린다(conn):
    assert conn.execute("PRAGMA journal_mode").fetchone()[0] == "wal"


def test_같은_영상의_대기중_요약_예약은_하나만_허용한다(conn):
    insert = (
        "INSERT INTO share_requests (id, kind, url, youtube_video_id, status) "
        "VALUES (?, 'summarize', 'https://youtu.be/abc', 'abc', ?)"
    )
    conn.execute(insert, ("r1", "pending"))
    with pytest.raises(sqlite3.IntegrityError):
        conn.execute(insert, ("r2", "pending"))
    # 처리 완료된 예약이 있으면 같은 영상을 다시 예약할 수 있다
    conn.execute("UPDATE share_requests SET status = 'done' WHERE id = 'r1'")
    conn.execute(insert, ("r3", "pending"))


def test_영상_상태는_정해진_값만_허용한다(conn):
    with pytest.raises(sqlite3.IntegrityError):
        conn.execute(
            "INSERT INTO videos (id, youtube_video_id, title, status, source) "
            "VALUES ('v1', 'abc', 't', 'unknown', 'cli')"
        )


def test_영상_수정시_updated_at이_갱신된다(conn):
    conn.execute(
        "INSERT INTO videos (id, youtube_video_id, title, source, updated_at) "
        "VALUES ('v1', 'abc', 't', 'cli', '2000-01-01T00:00:00.000Z')"
    )
    conn.execute("UPDATE videos SET status = 'done' WHERE id = 'v1'")
    updated = conn.execute("SELECT updated_at FROM videos WHERE id = 'v1'").fetchone()[0]
    assert updated != "2000-01-01T00:00:00.000Z"
