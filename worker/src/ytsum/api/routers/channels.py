from typing import Annotated

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel

from ytsum.api.deps import get_repo
from ytsum.api.errors import ApiError
from ytsum.api.schemas import ChannelPatch
from ytsum.db.models import ChannelInfo
from ytsum.db.repository import Repository

router = APIRouter(prefix="/channels", tags=["channels"])

RepoDep = Annotated[Repository, Depends(get_repo)]


class ChannelList(BaseModel):
    items: list[ChannelInfo]


def _not_found() -> ApiError:
    return ApiError(404, "not_found", "채널을 찾을 수 없습니다.")


@router.get("")
def list_channels(repo: RepoDep) -> ChannelList:
    return ChannelList(items=repo.list_channels())


@router.patch("/{channel_id}")
def patch_channel(channel_id: str, body: ChannelPatch, repo: RepoDep) -> ChannelInfo:
    channel = repo.set_channel_active(channel_id, body.is_active)
    if channel is None:
        raise _not_found()
    return channel


@router.delete("/{channel_id}", status_code=204)
def delete_channel(channel_id: str, repo: RepoDep) -> Response:
    if not repo.delete_channel(channel_id):
        raise _not_found()
    return Response(status_code=204)
