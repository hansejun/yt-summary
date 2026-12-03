"""SQLite 연결 관리. 연결할 때마다 스키마를 멱등 적용하고 WAL 모드로 연다."""

import sqlite3
from importlib.resources import files
from pathlib import Path

from ytsum.config import get_settings

# serve와 sync가 동시에 쓸 때 잠금을 기다리는 최대 시간(ms)
BUSY_TIMEOUT_MS = 5000


def _load_schema() -> str:
    return files("ytsum.db").joinpath("schema.sql").read_text(encoding="utf-8")


def _migrate(conn: sqlite3.Connection) -> None:
    """CREATE TABLE IF NOT EXISTS로는 반영되지 않는 기존 DB의 변경을 멱등 적용한다."""
    columns = {row["name"] for row in conn.execute("PRAGMA table_info(videos)")}
    if "channel_title" not in columns:
        conn.execute("ALTER TABLE videos ADD COLUMN channel_title TEXT")
        conn.commit()


def connect(db_path: Path | None = None, *, check_same_thread: bool = True) -> sqlite3.Connection:
    """DB 파일을 열고(없으면 생성) 스키마를 적용한 연결을 반환한다.

    check_same_thread=False는 연결을 만든 스레드와 쓰는 스레드가 달라도 되게 한다.
    호출자가 연결을 동시에 공유하지 않을 때만 사용한다.
    """
    path = db_path or get_settings().resolved_db_path
    path.parent.mkdir(parents=True, exist_ok=True)

    conn = sqlite3.connect(
        path, timeout=BUSY_TIMEOUT_MS / 1000, check_same_thread=check_same_thread
    )
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode = WAL")
    conn.execute(f"PRAGMA busy_timeout = {BUSY_TIMEOUT_MS}")
    conn.execute("PRAGMA foreign_keys = ON")
    conn.executescript(_load_schema())
    _migrate(conn)
    return conn
