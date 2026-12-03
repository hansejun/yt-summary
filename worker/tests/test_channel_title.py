"""videos.channel_title 저장·마이그레이션·API 노출·백필 테스트."""

import sqlite3
from contextlib import closing

from typer.testing import CliRunner

from ytsum import cli
from ytsum.db.repository import SqliteRepository
from ytsum.db.sqlite import connect
from ytsum.summarize.models import SummaryResult
from ytsum.youtube.metadata import MetadataError, VideoMetadata

OLD_SCHEMA = """
CREATE TABLE channels (
  id TEXT PRIMARY KEY, youtube_channel_id TEXT NOT NULL UNIQUE, title TEXT NOT NULL,
  handle TEXT, thumbnail_url TEXT, is_active INTEGER NOT NULL DEFAULT 1,
  last_checked_at TEXT, created_at TEXT NOT NULL DEFAULT 'x'
);
CREATE TABLE videos (
  id TEXT PRIMARY KEY, channel_id TEXT REFERENCES channels(id) ON DELETE SET NULL,
  youtube_video_id TEXT NOT NULL UNIQUE, title TEXT NOT NULL, description TEXT,
  published_at TEXT, duration_sec INTEGER, thumbnail_url TEXT,
  is_live_archive INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'pending',
  error TEXT, source TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT 'x', updated_at TEXT NOT NULL DEFAULT 'x'
);
INSERT INTO videos (id, youtube_video_id, title, source) VALUES ('v1', 'abc', '옛 영상', 'cli');
"""


def _columns(conn) -> set[str]:
    return {r["name"] for r in conn.execute("PRAGMA table_info(videos)")}


def _summary(repo, video_id):
    result = SummaryResult.model_validate(
        {
            "tldr": "t", "key_points": ["k"], "sections": [{"title": "t", "body": "b"}],
            "keywords": ["k"], "content_type": "talk", "gaps": [], "confidence": 0.9,
        }
    )  # fmt: skip
    repo.save_summary(video_id, result, model="m", processing_sec=1)


def test_옛_스키마_DB는_연결하면_컬럼이_생기고_데이터가_보존된다(tmp_path):
    path = tmp_path / "old.db"
    raw = sqlite3.connect(path)
    raw.executescript(OLD_SCHEMA)
    raw.commit()
    raw.close()

    for _ in range(2):  # 두 번 연결해도 안전해야 한다
        with closing(connect(path)) as conn:
            assert "channel_title" in _columns(conn)
            row = conn.execute("SELECT title, channel_title FROM videos WHERE id = 'v1'").fetchone()
            assert row["title"] == "옛 영상"
            assert row["channel_title"] is None


def test_upsert는_channel_title을_저장하고_None이면_기존값을_보존한다(repo):
    vid = repo.upsert_video(youtube_video_id="a", title="t", source="cli", channel_title="채널A")
    assert repo.conn.execute("SELECT channel_title FROM videos").fetchone()[0] == "채널A"
    repo.upsert_video(youtube_video_id="a", title="t2", source="cli", channel_title=None)
    assert repo.conn.execute("SELECT channel_title FROM videos").fetchone()[0] == "채널A"
    repo.upsert_video(youtube_video_id="a", title="t3", source="cli", channel_title="채널B")
    assert (
        repo.conn.execute("SELECT channel_title FROM videos WHERE id = ?", (vid,)).fetchone()[0]
        == "채널B"
    )


def test_구독하지_않은_영상은_메타데이터_채널명을_반환한다(repo):
    vid = repo.upsert_video(
        youtube_video_id="a", title="t", source="share", channel_title="메타채널"
    )
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title == "메타채널"
    assert repo.get_summary_by_youtube_id("a").channel_title == "메타채널"


def test_구독_채널이면_channels_title이_우선한다(repo):
    ch = repo.upsert_channel(youtube_channel_id="UC1", title="구독채널")
    vid = repo.upsert_video(
        youtube_video_id="a", title="t", source="rss", channel_id=ch.id, channel_title="메타채널"
    )
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title == "구독채널"
    assert repo.get_summary_by_youtube_id("a").channel_title == "구독채널"


def test_둘_다_없으면_null(repo):
    vid = repo.upsert_video(youtube_video_id="a", title="t", source="cli")
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title is None


def test_backfill은_실패를_건너뛰고_채널명을_채운다(tmp_path, monkeypatch):
    path = tmp_path / "bf.db"
    with closing(connect(path)) as conn:
        repo = SqliteRepository(conn)
        repo.upsert_video(youtube_video_id="ok", title="t", source="cli")
        repo.upsert_video(youtube_video_id="bad", title="t", source="cli")
        ch = repo.upsert_channel(youtube_channel_id="UC1", title="구독")
        repo.upsert_video(youtube_video_id="sub", title="t", source="rss", channel_id=ch.id)

    def fake_fetch(video_id):
        if video_id == "bad":
            raise MetadataError("실패")
        return VideoMetadata(video_id=video_id, title="t", channel_title="백필채널")

    monkeypatch.setattr(cli, "connect", lambda: connect(path))
    monkeypatch.setattr(cli, "fetch_metadata", fake_fetch)

    result = CliRunner().invoke(cli.app, ["backfill-channels"])
    assert result.exit_code == 0, result.output
    with closing(connect(path)) as conn:
        rows = {
            r["youtube_video_id"]: r["channel_title"]
            for r in conn.execute("SELECT youtube_video_id, channel_title FROM videos")
        }
    assert rows == {"ok": "백필채널", "bad": None, "sub": None}
