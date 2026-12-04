"""테스트 공통 픽스처: 로컬 Postgres(ytsum_test)에 Supabase 마이그레이션을 적용해 저장소를 만든다.

원격(실제) DB는 절대 건드리지 않는다: 테스트 URL이 로컬 호스트가 아니면 즉시 중단한다.
"""

import os
from pathlib import Path

import psycopg
import pytest
from psycopg.conninfo import conninfo_to_dict
from psycopg.rows import dict_row

from ytsum.config import get_settings
from ytsum.db.repository import PostgresRepository

ROOT = Path(__file__).resolve().parents[2]
STUB_SQL = ROOT / "supabase" / "tests" / "local_stub.sql"
# 모든 마이그레이션을 파일명(타임스탬프) 순서로 적용한다
MIGRATION_FILES = sorted((ROOT / "supabase" / "migrations").glob("*.sql"))

TEST_DATABASE_URL = os.environ.get("YTSUM_TEST_DATABASE_URL", "postgresql:///ytsum_test")
LOCAL_HOSTS = {"", "localhost", "127.0.0.1", "::1"}
APP_TABLES = "app_owner, channels, videos, transcripts, summaries, share_requests"


def _assert_local_test_db(url: str) -> None:
    """실수로 원격 DB에 TRUNCATE/DROP이 나가지 않도록 호스트·DB 이름을 검사한다."""
    info = conninfo_to_dict(url)
    host = info.get("host") or ""
    # 소켓 경로(/tmp 등)도 로컬이다
    if host not in LOCAL_HOSTS and not host.startswith("/"):
        pytest.exit("테스트 DB는 로컬 호스트여야 합니다 (원격 DB 보호). 중단합니다.", returncode=2)
    if "test" not in (info.get("dbname") or ""):
        pytest.exit("테스트 DB 이름에 'test'가 있어야 합니다. 중단합니다.", returncode=2)
    real = os.environ.get("YTSUM_DATABASE_URL")
    if real and real == url:
        pytest.exit("YTSUM_TEST_DATABASE_URL이 실제 DB URL과 같습니다. 중단합니다.", returncode=2)


@pytest.fixture(scope="session")
def pg_conn():
    """세션당 한 번 스키마를 새로 만들고(auth 스텁 + 마이그레이션) 연결을 공유한다."""
    _assert_local_test_db(TEST_DATABASE_URL)
    conn = psycopg.connect(TEST_DATABASE_URL, autocommit=True, row_factory=dict_row)
    conn.execute("DROP SCHEMA IF EXISTS public CASCADE")
    conn.execute("DROP SCHEMA IF EXISTS auth CASCADE")
    conn.execute("CREATE SCHEMA public")
    conn.execute(STUB_SQL.read_text(encoding="utf-8"))
    for path in MIGRATION_FILES:
        conn.execute(path.read_text(encoding="utf-8"))
    yield conn
    conn.close()


@pytest.fixture(autouse=True)
def _test_database_env(monkeypatch):
    """코드가 connect()를 직접 불러도 항상 테스트 DB로 가도록 환경 변수를 덮어쓴다."""
    _assert_local_test_db(TEST_DATABASE_URL)
    monkeypatch.setenv("YTSUM_DATABASE_URL", TEST_DATABASE_URL)
    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


@pytest.fixture
def repo(pg_conn):
    """테스트마다 비워진 저장소 (TRUNCATE로 격리)."""
    pg_conn.execute(f"TRUNCATE {APP_TABLES}, auth.users CASCADE")
    return PostgresRepository(pg_conn)


@pytest.fixture
def backdate(pg_conn):
    """videos/summaries의 updated_at 같은 자동 갱신 컬럼을 과거로 돌린다 (트리거를 잠깐 끈다)."""

    def _backdate(table: str, column: str, value: str, where: str, params: tuple) -> None:
        with pg_conn.transaction():
            trigger = f"{table}_touch"
            pg_conn.execute(f"ALTER TABLE {table} DISABLE TRIGGER {trigger}")
            pg_conn.execute(f"UPDATE {table} SET {column} = %s WHERE {where}", (value, *params))
            pg_conn.execute(f"ALTER TABLE {table} ENABLE TRIGGER {trigger}")

    return _backdate
