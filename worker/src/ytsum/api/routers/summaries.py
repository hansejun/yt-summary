from typing import Annotated

from fastapi import APIRouter, Depends

from ytsum.api.deps import get_repo
from ytsum.api.errors import ApiError
from ytsum.api.schemas import SummaryPatch
from ytsum.db.models import InvalidCursorError, SummaryDetail, SummaryPage
from ytsum.db.repository import Repository

router = APIRouter(prefix="/summaries", tags=["summaries"])

DEFAULT_LIMIT = 20
MAX_LIMIT = 50

RepoDep = Annotated[Repository, Depends(get_repo)]


def _not_found() -> ApiError:
    return ApiError(404, "not_found", "요약을 찾을 수 없습니다.")


@router.get("")
def list_summaries(
    repo: RepoDep,
    limit: int = DEFAULT_LIMIT,
    cursor: str | None = None,
    channel_id: str | None = None,
    bookmarked: bool = False,
    unread: bool = False,
) -> SummaryPage:
    limit = max(1, min(limit, MAX_LIMIT))  # 범위를 벗어나면 422 대신 보정한다
    try:
        return repo.list_summaries(
            limit=limit,
            cursor=cursor or None,
            channel_id=channel_id or None,
            bookmarked=bookmarked,
            unread=unread,
        )
    except InvalidCursorError as e:
        raise ApiError(422, "invalid_request", "cursor 값이 올바르지 않습니다.") from e


@router.get("/{video_id}")
def get_summary(video_id: str, repo: RepoDep) -> SummaryDetail:
    detail = repo.get_summary_detail(video_id)
    if detail is None:
        raise _not_found()
    return detail


@router.patch("/{video_id}")
def patch_summary(video_id: str, body: SummaryPatch, repo: RepoDep) -> SummaryDetail:
    detail = repo.update_summary_flags(
        video_id, is_read=body.is_read, is_bookmarked=body.is_bookmarked
    )
    if detail is None:
        raise _not_found()
    return detail
