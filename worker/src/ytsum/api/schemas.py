"""요청 본문 스키마. 응답은 db.models의 pydantic 모델을 그대로 쓴다 (필드명이 docs/api.md와 같다)."""

from typing import Literal

from pydantic import BaseModel

from ytsum.db.models import QueueItem


class SummaryPatch(BaseModel):
    is_read: bool | None = None
    is_bookmarked: bool | None = None


class QueueCreate(BaseModel):
    url: str
    kind: Literal["summarize", "subscribe"]


class QueueCreated(BaseModel):
    result: Literal["queued", "already_queued", "already_summarized"]
    item: QueueItem | None = None
    video_id: str | None = None


class QueueList(BaseModel):
    items: list[QueueItem]
    pending_count: int


class ChannelPatch(BaseModel):
    is_active: bool


class Health(BaseModel):
    status: Literal["ok"] = "ok"
    version: str
