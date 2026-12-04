"""영상 메타데이터 수집. API 키 없이 시청 페이지의 ytInitialPlayerResponse를 파싱하고, 실패하면 oEmbed로 대체한다."""

import json
import re
from datetime import UTC, datetime

import httpx
from pydantic import BaseModel

WATCH_URL = "https://www.youtube.com/watch?v={video_id}"
OEMBED_URL = "https://www.youtube.com/oembed"
_USER_AGENT = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
_PLAYER_RESPONSE_MARKER = re.compile(r"ytInitialPlayerResponse\s*=\s*")


class MetadataError(Exception):
    """메타데이터를 가져오지 못했을 때."""


class LiveNotReadyError(MetadataError):
    """라이브 진행 중이거나 예정된 영상 (종료 후 다시 시도하면 된다 — 실패가 아니라 보류)."""


class VideoMetadata(BaseModel):
    video_id: str
    title: str
    channel_id: str | None = None
    channel_title: str | None = None
    duration_sec: int | None = None
    description: str = ""
    published_at: str | None = None  # ISO 8601 UTC
    is_live_archive: bool = False
    thumbnail_url: str | None = None
    source: str = "watch_page"  # watch_page | oembed (oembed면 설명·길이 등이 비어 있음)


def extract_player_response(html: str) -> dict | None:
    """시청 페이지 HTML에서 ytInitialPlayerResponse JSON 객체를 꺼낸다 (순수 함수)."""
    for match in _PLAYER_RESPONSE_MARKER.finditer(html):
        try:
            obj, _ = json.JSONDecoder().raw_decode(html, match.end())
        except json.JSONDecodeError:
            continue
        if isinstance(obj, dict):
            return obj
    return None


def _to_utc_iso(value: str | None) -> str | None:
    if not value:
        return None
    try:
        dt = datetime.fromisoformat(value)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=UTC)
    return dt.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_player_response(video_id: str, data: dict) -> VideoMetadata:
    """ytInitialPlayerResponse dict를 VideoMetadata로 변환한다 (순수 함수)."""
    details = data.get("videoDetails")
    if not details:
        status = (data.get("playabilityStatus") or {}).get("reason") or "videoDetails 없음"
        raise MetadataError(f"영상 정보를 읽을 수 없습니다: {status}")
    if details.get("isLive") or details.get("isUpcoming"):
        raise LiveNotReadyError("라이브 진행 중이거나 예정된 영상입니다 (종료 후 다시 시도하세요)")
    if details.get("isPostLiveDvr"):
        # 끝난 직후의 라이브: 다시보기 처리가 끝나야 자막이 생긴다
        raise LiveNotReadyError("라이브 다시보기를 YouTube가 아직 처리 중입니다 (나중에 다시 시도합니다)")

    micro = (data.get("microformat") or {}).get("playerMicroformatRenderer") or {}
    thumbs = (details.get("thumbnail") or {}).get("thumbnails") or []
    length = details.get("lengthSeconds")
    published = micro.get("publishDate") or micro.get("uploadDate")
    live = bool(details.get("isLiveContent")) or bool(micro.get("liveBroadcastDetails"))

    return VideoMetadata(
        video_id=details.get("videoId") or video_id,
        title=details.get("title") or "(제목 없음)",
        channel_id=details.get("channelId"),
        channel_title=details.get("author"),
        duration_sec=int(length) if str(length or "").isdigit() else None,
        description=details.get("shortDescription") or "",
        published_at=_to_utc_iso(published),
        is_live_archive=live,
        thumbnail_url=thumbs[-1].get("url") if thumbs else None,
    )


def parse_oembed(video_id: str, data: dict) -> VideoMetadata:
    """oEmbed 응답을 최소 메타데이터로 변환한다 (순수 함수)."""
    return VideoMetadata(
        video_id=video_id,
        title=data.get("title") or "(제목 없음)",
        channel_title=data.get("author_name"),
        thumbnail_url=data.get("thumbnail_url"),
        source="oembed",
    )


def fetch_metadata(video_id: str, *, timeout: float = 20.0) -> VideoMetadata:
    """시청 페이지 → 실패 시 oEmbed 순으로 메타데이터를 가져온다."""
    headers = {"User-Agent": _USER_AGENT, "Accept-Language": "ko,en;q=0.8"}
    cookies = {"CONSENT": "YES+1", "SOCS": "CAI"}
    page_error: Exception | None = None
    with httpx.Client(
        headers=headers, cookies=cookies, timeout=timeout, follow_redirects=True
    ) as client:
        try:
            resp = client.get(WATCH_URL.format(video_id=video_id))
            resp.raise_for_status()
            data = extract_player_response(resp.text)
            if data is None:
                raise MetadataError("ytInitialPlayerResponse를 찾지 못했습니다")
            return parse_player_response(video_id, data)
        except LiveNotReadyError:
            raise
        except MetadataError as e:
            page_error = e
        except httpx.HTTPError as e:
            page_error = e

        try:
            resp = client.get(
                OEMBED_URL, params={"url": WATCH_URL.format(video_id=video_id), "format": "json"}
            )
            resp.raise_for_status()
            return parse_oembed(video_id, resp.json())
        except (httpx.HTTPError, ValueError) as e:
            raise MetadataError(
                f"메타데이터 조회 실패 (시청 페이지: {page_error}; oEmbed: {e})"
            ) from e
