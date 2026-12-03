from contextlib import closing

import pytest

from ytsum.db.repository import SqliteRepository
from ytsum.db.sqlite import connect


@pytest.fixture
def repo(tmp_path):
    """임시 DB 저장소 (실제 ~/.ytsum/ytsum.db는 건드리지 않는다)."""
    with closing(connect(tmp_path / "t.db")) as conn:
        yield SqliteRepository(conn)
