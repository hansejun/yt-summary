"""기존 로컬 SQLite 데이터를 Supabase(Postgres)로 1회 이관한다 (PLAN §14.4).

- SQLite는 읽기 전용(mode=ro)으로만 열고 절대 수정하지 않는다.
- UUID는 그대로 유지하고, ISO 문자열은 timestamptz로, JSON 텍스트는 jsonb로, 0/1은 boolean으로 바꾼다.
- `ON CONFLICT DO NOTHING`이라 여러 번 실행해도 안전하다 (이미 있는 행은 건너뜀).
- 외래 키 순서(channels → videos → transcripts → summaries → share_requests)로 한 트랜잭션에서 넣는다.
"""

import json
import sqlite3
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import psycopg
from psycopg.types.json import Jsonb

TABLES = ("channels", "videos", "transcripts", "summaries", "share_requests")


class SqliteSourceError(RuntimeError):
    """SQLite 원본을 열 수 없을 때."""


@dataclass
class TableStat:
    table: str
    source: int = 0
    inserted: int = 0

    @property
    def skipped(self) -> int:
        return self.source - self.inserted


def open_readonly(path: Path) -> sqlite3.Connection:
    """SQLite 파일을 읽기 전용으로 연다 (없으면 SqliteSourceError)."""
    path = path.expanduser()
    if not path.is_file():
        raise SqliteSourceError(f"SQLite 파일이 없습니다: {path}")
    try:
        conn = sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)
        conn.row_factory = sqlite3.Row
        conn.execute("SELECT 1 FROM sqlite_master LIMIT 1")
    except sqlite3.Error as e:
        raise SqliteSourceError(f"SQLite 파일을 열 수 없습니다: {path} ({e})") from e
    return conn


def _columns(src: sqlite3.Connection, table: str) -> set[str]:
    return {r["name"] for r in src.execute(f"PRAGMA table_info({table})")}


def _rows(src: sqlite3.Connection, table: str, order: str = "rowid") -> list[dict[str, Any]]:
    if not _columns(src, table):
        return []
    return [dict(r) for r in src.execute(f"SELECT * FROM {table} ORDER BY {order}")]


def _bool(value: Any) -> bool:
    return bool(value)


def _json(value: Any, default: str = "[]") -> Jsonb:
    return Jsonb(json.loads(value if value not in (None, "") else default))


def _pg_id(conn: psycopg.Connection, sql: str, key: str) -> str | None:
    row = conn.execute(sql, (key,)).fetchone()
    return str(row["id"]) if row else None


def migrate(
    src: sqlite3.Connection, dst: psycopg.Connection, *, dry_run: bool = False
) -> list[TableStat]:
    """src의 모든 행을 dst로 복사하고 테이블별 통계를 돌려준다.

    dry_run이면 같은 코드를 한 트랜잭션에서 실행한 뒤 롤백한다 (건수는 실제와 같고 아무것도 남지 않는다).
    dst는 autocommit 연결이어야 한다.
    """
    stats = {t: TableStat(t) for t in TABLES}
    with dst.transaction(force_rollback=dry_run):
        # 원본 id → 대상 id: 같은 youtube id의 행이 다른 uuid로 이미 있으면 그쪽을 따라간다
        channel_ids: dict[str, str] = {}
        for r in _rows(src, "channels"):
            stats["channels"].source += 1
            cur = dst.execute(
                """INSERT INTO channels (id, youtube_channel_id, title, handle, thumbnail_url,
                     is_active, last_checked_at, created_at)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, COALESCE(%s::timestamptz, now()))
                   ON CONFLICT DO NOTHING""",
                (
                    r["id"], r["youtube_channel_id"], r["title"], r["handle"], r["thumbnail_url"],
                    _bool(r["is_active"]), r["last_checked_at"], r["created_at"],
                ),
            )  # fmt: skip
            stats["channels"].inserted += cur.rowcount
            pg = _pg_id(
                dst,
                "SELECT id FROM channels WHERE youtube_channel_id = %s",
                r["youtube_channel_id"],
            )
            channel_ids[r["id"]] = pg or r["id"]

        video_ids: dict[str, str] = {}
        has_channel_title = "channel_title" in _columns(src, "videos")
        for r in _rows(src, "videos"):
            stats["videos"].source += 1
            cur = dst.execute(
                """INSERT INTO videos (id, channel_id, youtube_video_id, title, channel_title,
                     description, published_at, duration_sec, thumbnail_url, is_live_archive,
                     status, error, source, created_at, updated_at)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                     COALESCE(%s::timestamptz, now()), COALESCE(%s::timestamptz, now()))
                   ON CONFLICT DO NOTHING""",
                (
                    r["id"],
                    channel_ids.get(r["channel_id"]) if r["channel_id"] else None,
                    r["youtube_video_id"], r["title"],
                    r["channel_title"] if has_channel_title else None,
                    r["description"], r["published_at"], r["duration_sec"], r["thumbnail_url"],
                    _bool(r["is_live_archive"]), r["status"], r["error"], r["source"],
                    r["created_at"], r["updated_at"],
                ),
            )  # fmt: skip
            stats["videos"].inserted += cur.rowcount
            pg = _pg_id(
                dst, "SELECT id FROM videos WHERE youtube_video_id = %s", r["youtube_video_id"]
            )
            video_ids[r["id"]] = pg or r["id"]

        for r in _rows(src, "transcripts"):
            stats["transcripts"].source += 1
            cur = dst.execute(
                """INSERT INTO transcripts (video_id, language, method, text, char_count, created_at)
                   VALUES (%s, %s, %s, %s, %s, COALESCE(%s::timestamptz, now()))
                   ON CONFLICT DO NOTHING""",
                (
                    video_ids.get(r["video_id"], r["video_id"]), r["language"], r["method"],
                    r["text"], r["char_count"], r["created_at"],
                ),
            )  # fmt: skip
            stats["transcripts"].inserted += cur.rowcount

        for r in _rows(src, "summaries"):
            stats["summaries"].source += 1
            cur = dst.execute(
                """INSERT INTO summaries (video_id, tldr, key_points, sections, keywords,
                     content_type, sources, enriched, confidence, model, processing_sec,
                     is_read, is_bookmarked, created_at, updated_at)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s,
                     COALESCE(%s::timestamptz, now()), COALESCE(%s::timestamptz, now()))
                   ON CONFLICT DO NOTHING""",
                (
                    video_ids.get(r["video_id"], r["video_id"]), r["tldr"],
                    _json(r["key_points"]), _json(r["sections"]), _json(r["keywords"]),
                    r["content_type"], _json(r["sources"]), _bool(r["enriched"]),
                    r["confidence"], r["model"], r["processing_sec"],
                    _bool(r["is_read"]), _bool(r["is_bookmarked"]),
                    r["created_at"], r["updated_at"],
                ),
            )  # fmt: skip
            stats["summaries"].inserted += cur.rowcount

        for r in _rows(src, "share_requests"):
            stats["share_requests"].source += 1
            cur = dst.execute(
                """INSERT INTO share_requests (id, kind, url, youtube_video_id, title,
                     thumbnail_url, status, video_id, error, created_at, handled_at)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s,
                     COALESCE(%s::timestamptz, now()), %s)
                   ON CONFLICT DO NOTHING""",
                (
                    r["id"], r["kind"], r["url"], r["youtube_video_id"], r["title"],
                    r["thumbnail_url"], r["status"],
                    video_ids.get(r["video_id"], r["video_id"]) if r["video_id"] else None,
                    r["error"], r["created_at"], r["handled_at"],
                ),
            )  # fmt: skip
            stats["share_requests"].inserted += cur.rowcount
    return [stats[t] for t in TABLES]
