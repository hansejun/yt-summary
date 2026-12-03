"""migrate-sqlite: 옛 SQLite 스키마 → Postgres 이관 테스트."""

import json
import sqlite3
import uuid

import pytest
from typer.testing import CliRunner

from ytsum import cli
from ytsum.db import migrate_sqlite as migration
from ytsum.db.postgres import connect

# 옛 SQLite 스키마 (git: worker/src/ytsum/db/schema.sql, 트리거·인덱스 생략)
OLD_SCHEMA = """
CREATE TABLE channels (
  id TEXT PRIMARY KEY, youtube_channel_id TEXT NOT NULL UNIQUE, title TEXT NOT NULL,
  handle TEXT, thumbnail_url TEXT, is_active INTEGER NOT NULL DEFAULT 1,
  last_checked_at TEXT, created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE videos (
  id TEXT PRIMARY KEY, channel_id TEXT REFERENCES channels(id) ON DELETE SET NULL,
  youtube_video_id TEXT NOT NULL UNIQUE, title TEXT NOT NULL, channel_title TEXT,
  description TEXT, published_at TEXT, duration_sec INTEGER, thumbnail_url TEXT,
  is_live_archive INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'pending',
  error TEXT, source TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE transcripts (
  video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE, language TEXT,
  method TEXT NOT NULL, text TEXT NOT NULL, char_count INTEGER NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE summaries (
  video_id TEXT PRIMARY KEY REFERENCES videos(id) ON DELETE CASCADE, tldr TEXT NOT NULL,
  key_points TEXT NOT NULL DEFAULT '[]', sections TEXT NOT NULL DEFAULT '[]',
  keywords TEXT NOT NULL DEFAULT '[]', content_type TEXT, sources TEXT NOT NULL DEFAULT '[]',
  enriched INTEGER NOT NULL DEFAULT 0, confidence REAL, model TEXT, processing_sec INTEGER,
  is_read INTEGER NOT NULL DEFAULT 0, is_bookmarked INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE TABLE share_requests (
  id TEXT PRIMARY KEY, kind TEXT NOT NULL, url TEXT NOT NULL, youtube_video_id TEXT,
  title TEXT, thumbnail_url TEXT, status TEXT NOT NULL DEFAULT 'pending',
  video_id TEXT REFERENCES videos(id) ON DELETE SET NULL, error TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')), handled_at TEXT
);
"""

CH, V1, V2, R1, R2 = (str(uuid.uuid4()) for _ in range(5))


@pytest.fixture
def sqlite_db(tmp_path):
    path = tmp_path / "old.db"
    db = sqlite3.connect(path)
    db.executescript(OLD_SCHEMA)
    db.execute(
        "INSERT INTO channels VALUES (?, 'UC1', '채널', '@c', 'http://t', 0, "
        "'2026-11-01T01:02:03.000Z', '2026-10-01T00:00:00.000Z')",
        (CH,),
    )
    db.execute(
        "INSERT INTO videos VALUES (?, ?, 'vid00000001', '영상1', '메타채널', '설명', "
        "'2026-11-02T00:00:00Z', 120, 'http://th', 1, 'done', NULL, 'rss', "
        "'2026-11-03T00:00:00.000Z', '2026-11-04T00:00:00.000Z')",
        (V1, CH),
    )
    db.execute(
        "INSERT INTO videos (id, youtube_video_id, title, source) VALUES (?, 'vid00000002', "
        "'영상2', 'cli')",
        (V2,),
    )
    db.execute(
        "INSERT INTO transcripts VALUES (?, 'ko', 'caption_auto', '자막', 2, '2026-11-03T00:00:00.000Z')",
        (V1,),
    )
    db.execute(
        "INSERT INTO summaries VALUES (?, '요약', ?, ?, ?, 'talk', ?, 1, 0.8, 'm', 7, 1, 1, "
        "'2026-11-05T00:00:00.000Z', '2026-11-06T00:00:00.000Z')",
        (
            V1,
            json.dumps(["핵심"], ensure_ascii=False),
            json.dumps([{"title": "t", "body": "본문", "enriched": True}], ensure_ascii=False),
            json.dumps(["키워드"], ensure_ascii=False),
            json.dumps([{"title": "문서", "url": "https://e.com"}]),
        ),
    )
    db.execute(
        "INSERT INTO share_requests VALUES (?, 'summarize', 'u', 'vid00000002', '제목', NULL, "
        "'pending', NULL, NULL, '2026-11-07T00:00:00.000Z', NULL)",
        (R1,),
    )
    db.execute(
        "INSERT INTO share_requests VALUES (?, 'summarize', 'u', 'vid00000001', NULL, NULL, "
        "'done', ?, NULL, '2026-11-08T00:00:00.000Z', '2026-11-09T00:00:00.000Z')",
        (R2, V1),
    )
    db.commit()
    db.close()
    return path


def _counts(stats):
    return {s.table: (s.source, s.inserted, s.skipped) for s in stats}


def test_모든_테이블을_타입을_바꿔_이관한다(repo, sqlite_db):
    src = migration.open_readonly(sqlite_db)
    stats = migration.migrate(src, repo.conn)
    assert _counts(stats) == {
        "channels": (1, 1, 0),
        "videos": (2, 2, 0),
        "transcripts": (1, 1, 0),
        "summaries": (1, 1, 0),
        "share_requests": (2, 2, 0),
    }
    ch = repo.get_channel(CH)  # UUID 유지
    assert ch.title == "채널" and ch.is_active is False and ch.handle == "@c"
    assert ch.last_checked_at == "2026-11-01T01:02:03.000000Z"
    detail = repo.get_summary_detail(V1)
    assert detail.key_points == ["핵심"] and detail.sections[0].enriched is True
    assert detail.sources[0].url == "https://e.com" and detail.keywords == ["키워드"]
    assert detail.is_read is True and detail.is_bookmarked is True and detail.enriched is True
    assert detail.is_live_archive is True and detail.channel_title == "채널"
    assert detail.created_at == "2026-11-05T00:00:00.000000Z"
    video = repo.conn.execute("SELECT * FROM videos WHERE id = %s", (V1,)).fetchone()
    assert str(video["channel_id"]) == CH and video["updated_at"].day == 4
    assert repo.get_share_request(R2).handled_at == "2026-11-09T00:00:00.000000Z"
    assert repo.get_share_request(R1).status == "pending"


def test_두_번_실행해도_중복되지_않는다(repo, sqlite_db):
    src = migration.open_readonly(sqlite_db)
    migration.migrate(src, repo.conn)
    again = migration.migrate(src, repo.conn)
    assert _counts(again) == {
        "channels": (1, 0, 1),
        "videos": (2, 0, 2),
        "transcripts": (1, 0, 1),
        "summaries": (1, 0, 1),
        "share_requests": (2, 0, 2),
    }
    assert len(repo.list_channels()) == 1 and len(repo.list_share_requests()) == 2


def test_dry_run은_건수만_계산하고_저장하지_않는다(repo, sqlite_db):
    stats = migration.migrate(migration.open_readonly(sqlite_db), repo.conn, dry_run=True)
    assert _counts(stats)["videos"] == (2, 2, 0)
    assert repo.list_channels() == [] and repo.list_share_requests() == []


def test_같은_youtube_id가_다른_uuid로_있으면_그쪽에_연결한다(repo, sqlite_db):
    existing = repo.upsert_channel(youtube_channel_id="UC1", title="이미 있음")
    migration.migrate(migration.open_readonly(sqlite_db), repo.conn)
    video = repo.conn.execute("SELECT channel_id FROM videos WHERE id = %s", (V1,)).fetchone()
    assert str(video["channel_id"]) == existing.id


def test_채널_제목_컬럼이_없는_옛_DB도_이관한다(repo, tmp_path):
    path = tmp_path / "older.db"
    db = sqlite3.connect(path)
    db.executescript(OLD_SCHEMA.replace("channel_title TEXT,", ""))
    db.execute(
        "INSERT INTO videos (id, youtube_video_id, title, source) VALUES (?, 'old00000001', "
        "'옛', 'cli')",
        (V1,),
    )
    db.commit()
    db.close()
    stats = migration.migrate(migration.open_readonly(path), repo.conn)
    assert _counts(stats)["videos"] == (1, 1, 0)


def test_원본_SQLite는_읽기_전용이다(sqlite_db):
    src = migration.open_readonly(sqlite_db)
    with pytest.raises(sqlite3.OperationalError):
        src.execute("DELETE FROM channels")


def test_없는_파일은_오류(tmp_path):
    with pytest.raises(migration.SqliteSourceError):
        migration.open_readonly(tmp_path / "none.db")


def test_CLI_dry_run과_실행(repo, sqlite_db, monkeypatch):
    monkeypatch.setattr(cli, "connect", connect)
    runner = CliRunner()
    before = sqlite_db.read_bytes()

    dry = runner.invoke(cli.app, ["migrate-sqlite", "--db", str(sqlite_db), "--dry-run"])
    assert dry.exit_code == 0, dry.output
    assert "dry-run" in dry.output and repo.list_channels() == []

    real = runner.invoke(cli.app, ["migrate-sqlite", "--db", str(sqlite_db)])
    assert real.exit_code == 0, real.output
    assert len(repo.list_channels()) == 1
    assert sqlite_db.read_bytes() == before  # 원본 불변

    missing = runner.invoke(cli.app, ["migrate-sqlite", "--db", str(sqlite_db) + ".none"])
    assert missing.exit_code == 1


def test_CLI_출력은_표를_보여준다(repo, sqlite_db, monkeypatch):
    monkeypatch.setattr(cli, "connect", connect)
    out = CliRunner().invoke(cli.app, ["migrate-sqlite", "--db", str(sqlite_db)]).output
    for name in ("channels", "videos", "transcripts", "summaries", "share_requests"):
        assert name in out
