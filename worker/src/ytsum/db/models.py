"""저장소가 돌려주는 pydantic 모델. 앱 조회 뷰(summary_feed 등)와 같은 필드명을 따른다. 시각은 ISO 8601 UTC 문자열."""

from typing import Any, Literal

from pydantic import BaseModel


class ChannelRow(BaseModel):
    id: str
    youtube_channel_id: str
    title: str
    handle: str | None = None
    thumbnail_url: str | None = None
    is_active: bool = True
    last_checked_at: str | None = None
    include_live: bool = False  # 켜면 자동 수집에서 라이브 다시보기도 pending
    custom_title: str | None = None  # 앱에서 지정한 별칭

    @property
    def display_title(self) -> str:
        return self.custom_title or self.title


class ChannelInfo(ChannelRow):
    """API Channel 객체: 채널 + 요약 개수."""

    summary_count: int = 0


class VideoRow(BaseModel):
    id: str
    channel_id: str | None = None
    youtube_video_id: str
    title: str
    description: str | None = None
    published_at: str | None = None
    duration_sec: int | None = None
    thumbnail_url: str | None = None
    is_live_archive: bool = False
    status: str
    error: str | None = None
    source: str
    created_at: str | None = None
    updated_at: str | None = None


class SummaryRecord(BaseModel):
    """summaries 행 + 영상 기본 정보 (파이프라인·CLI 출력용)."""

    video_id: str
    youtube_video_id: str
    title: str
    channel_title: str | None = None
    thumbnail_url: str | None = None
    tldr: str
    key_points: list[str]
    sections: list[dict[str, Any]]  # [{title, body, enriched}]
    keywords: list[str]
    content_type: str | None = None
    sources: list[Any]  # [{title, url}]
    enriched: bool
    confidence: float | None = None
    model: str | None = None
    processing_sec: int | None = None
    is_read: bool
    is_bookmarked: bool
    created_at: str


class SummaryListItem(BaseModel):
    """API SummaryListItem."""

    video_id: str
    youtube_video_id: str
    title: str
    channel_title: str | None = None
    thumbnail_url: str | None = None
    duration_sec: int | None = None
    published_at: str | None = None
    is_live_archive: bool = False
    tldr: str
    content_type: str | None = None
    enriched: bool = False
    is_read: bool = False
    is_bookmarked: bool = False
    created_at: str


class SectionOut(BaseModel):
    title: str
    body: str
    enriched: bool = False


class SourceOut(BaseModel):
    title: str
    url: str


class SummaryDetail(SummaryListItem):
    """API SummaryDetail."""

    key_points: list[str]
    sections: list[SectionOut]
    keywords: list[str]
    sources: list[SourceOut]
    confidence: float | None = None
    description: str | None = None
    youtube_url: str


class SummaryPage(BaseModel):
    items: list[SummaryListItem]
    next_cursor: str | None = None


ShareKind = Literal["summarize", "subscribe"]
ShareStatus = Literal["pending", "processing", "done", "failed"]


class QueueItem(BaseModel):
    """API QueueItem (share_requests 행)."""

    id: str
    kind: ShareKind
    url: str
    youtube_video_id: str | None = None
    title: str | None = None
    thumbnail_url: str | None = None
    status: ShareStatus
    video_id: str | None = None
    error: str | None = None
    created_at: str
    handled_at: str | None = None


class InvalidCursorError(ValueError):
    """cursor 문자열이 잘못됐을 때."""


class DuplicateShareRequestError(Exception):
    """같은 영상의 진행 중(pending/processing) 요약 예약이 이미 있을 때 (부분 unique 인덱스 위반)."""
