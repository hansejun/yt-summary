"""요청별 의존성. 요청마다 새 SQLite 연결을 열고 끝나면 닫는다 (요청 간 공유 금지).

sync 제너레이터 의존성과 sync 엔드포인트는 FastAPI 스레드풀의 서로 다른 스레드에서
실행될 수 있어, 연결을 만든 스레드와 쓰는 스레드가 다를 수 있다. 연결은 요청당 하나이고
동시에 공유되지 않으므로 check_same_thread=False로 열어도 안전하다.
"""

from collections.abc import Callable, Iterator
from contextlib import AbstractContextManager, closing, contextmanager

from fastapi import Request

from ytsum.config import Settings
from ytsum.db.repository import Repository, SqliteRepository
from ytsum.db.sqlite import connect

RepoFactory = Callable[[], AbstractContextManager[Repository]]


def default_repo_factory(settings: Settings) -> RepoFactory:
    @contextmanager
    def factory() -> Iterator[Repository]:
        with closing(connect(settings.resolved_db_path, check_same_thread=False)) as conn:
            yield SqliteRepository(conn)

    return factory


def get_repo(request: Request) -> Iterator[Repository]:
    with request.app.state.repo_factory() as repo:
        yield repo
