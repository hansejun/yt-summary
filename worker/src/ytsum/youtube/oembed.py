"""oEmbed 미리보기 (대기열 등록 시 제목·썸네일 표시용). 실패해도 등록을 막지 않도록 예외를 던지지 않는다."""

import httpx
from pydantic import BaseModel

from ytsum.youtube.metadata import OEMBED_URL, WATCH_URL

PREVIEW_TIMEOUT_SEC = 5.0


class OembedPreview(BaseModel):
    title: str | None = None
    thumbnail_url: str | None = None
    author_name: str | None = None


def parse_oembed_preview(data: dict) -> OembedPreview:
    """oEmbed 응답 dict → 미리보기 (순수 함수)."""
    return OembedPreview(
        title=data.get("title"),
        thumbnail_url=data.get("thumbnail_url"),
        author_name=data.get("author_name"),
    )


def fetch_oembed_preview(
    video_id: str, *, timeout: float = PREVIEW_TIMEOUT_SEC
) -> OembedPreview | None:
    """영상 미리보기를 가져온다. 타임아웃·오류·비공개 영상이면 None."""
    try:
        resp = httpx.get(
            OEMBED_URL,
            params={"url": WATCH_URL.format(video_id=video_id), "format": "json"},
            timeout=timeout,
            follow_redirects=True,
        )
        resp.raise_for_status()
        data = resp.json()
    except (httpx.HTTPError, ValueError):
        return None
    return parse_oembed_preview(data) if isinstance(data, dict) else None
