from typing import Annotated

from fastapi import APIRouter, Depends, Request, Response

from ytsum.api.deps import get_repo
from ytsum.api.errors import ApiError
from ytsum.api.schemas import QueueCreate, QueueCreated, QueueList
from ytsum.db.repository import Repository
from ytsum.services.queue import QueueError, enqueue

router = APIRouter(prefix="/queue", tags=["queue"])

RepoDep = Annotated[Repository, Depends(get_repo)]

VALID_STATUSES = {"pending", "processing", "done", "failed"}
DEFAULT_STATUSES = "pending,processing,failed"


@router.get("")
def list_queue(repo: RepoDep, status: str = DEFAULT_STATUSES) -> QueueList:
    statuses = [s.strip() for s in status.split(",") if s.strip()]
    invalid = [s for s in statuses if s not in VALID_STATUSES]
    if invalid or not statuses:
        raise ApiError(
            422, "invalid_request", f"status 값이 올바르지 않습니다: {', '.join(invalid) or status}"
        )
    return QueueList(
        items=repo.list_share_requests(statuses),
        pending_count=repo.count_share_requests("pending"),
    )


@router.post("", status_code=201)
def create_queue_item(body: QueueCreate, repo: RepoDep, request: Request) -> QueueCreated:
    kwargs = {}
    if request.app.state.preview is not None:
        kwargs["preview"] = request.app.state.preview
    try:
        res = enqueue(repo, body.url, body.kind, **kwargs)
    except QueueError as e:
        raise ApiError(422, "invalid_request", str(e)) from e
    return QueueCreated(result=res.result, item=res.item, video_id=res.video_id)


@router.delete("/{request_id}", status_code=204)
def delete_queue_item(request_id: str, repo: RepoDep) -> Response:
    item = repo.get_share_request(request_id)
    if item is None:
        raise ApiError(404, "not_found", "대기열 항목을 찾을 수 없습니다.")
    if not repo.delete_pending_share_request(request_id):
        raise ApiError(409, "conflict", "대기 중인 항목만 취소할 수 있습니다.")
    return Response(status_code=204)
