"""Supabase(Postgres) 연결 관리. psycopg 3 연결 1개를 autocommit으로 연다."""

import re

import psycopg
from psycopg.rows import dict_row

from ytsum.config import get_settings


class DatabaseConfigError(RuntimeError):
    """DB 연결 정보가 없거나 연결할 수 없을 때 (메시지는 한국어, 비밀 값 제외)."""


def redact(text: str, database_url: str | None = None) -> str:
    """오류 메시지에서 연결 문자열·비밀번호가 새지 않도록 가린다."""
    if database_url:
        text = text.replace(database_url, "<DB URL>")
    # 혹시 남은 postgres URL의 자격 증명 부분도 가린다
    return re.sub(r"(postgres(?:ql)?://)[^@\s/]*@", r"\1***@", text)


def connect(database_url: str | None = None) -> psycopg.Connection:
    """Postgres에 연결한다. 인자가 없으면 YTSUM_DATABASE_URL(~/.ytsum/.env)을 쓴다.

    autocommit 모드라 저장소의 쓰기는 문장마다 바로 반영되고, 여러 문장은 conn.transaction()으로 묶는다.
    """
    url = database_url or get_settings().database_url
    if not url:
        raise DatabaseConfigError(
            "DB 연결 문자열이 없습니다. ~/.ytsum/.env에 YTSUM_DATABASE_URL을 설정하세요 "
            "(Supabase 대시보드의 Session pooler 연결 문자열)."
        )
    try:
        return psycopg.connect(
            url,
            autocommit=True,
            row_factory=dict_row,  # type: ignore[arg-type]
            connect_timeout=10,
            prepare_threshold=None,  # 풀러(pgbouncer 계열)와 충돌하지 않도록 자동 prepare 끔
        )
    except psycopg.Error as e:
        raise DatabaseConfigError(f"DB에 연결하지 못했습니다: {redact(str(e), url)}") from e
