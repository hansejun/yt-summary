"""채널 식별: /channel/UC..., @handle, 영상 URL에서 채널 ID·제목·아바타를 알아낸다.

HTML 파싱은 순수 함수(parse_channel_page)로 분리해 픽스처로 테스트하고, 네트워크는 fetch_* 함수만 쓴다.
"""

import html
import re

import httpx
from pydantic import BaseModel

from ytsum.youtube.metadata import MetadataError, fetch_metadata
from ytsum.youtube.url import ParsedYoutubeUrl

_USER_AGENT = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)
_CHANNEL_ID = r"UC[A-Za-z0-9_-]{22}"

# 채널 ID 후보 (앞에 있을수록 신뢰): 채널 페이지 메타 → canonical → 내장 JSON
_ID_PATTERNS = (
    re.compile(rf'<meta[^>]+itemprop="(?:identifier|channelId)"[^>]+content="({_CHANNEL_ID})"'),
    re.compile(rf'<meta[^>]+content="({_CHANNEL_ID})"[^>]+itemprop="(?:identifier|channelId)"'),
    re.compile(rf'<link[^>]+rel="canonical"[^>]+href="https?://[^"]*/channel/({_CHANNEL_ID})"'),
    re.compile(rf'"externalId"\s*:\s*"({_CHANNEL_ID})"'),
    re.compile(rf'"channelId"\s*:\s*"({_CHANNEL_ID})"'),
    re.compile(rf'"browseId"\s*:\s*"({_CHANNEL_ID})"'),
)
_HANDLE_IN_CANONICAL = re.compile(
    r'<link[^>]+rel="canonical"[^>]+href="https?://[^"/]+/(@[^"/?]+)"'
)
_OG_TITLE = re.compile(r'<meta[^>]+property="og:title"[^>]+content="([^"]*)"')
_OG_IMAGE = re.compile(r'<meta[^>]+property="og:image"[^>]+content="([^"]*)"')
_TITLE_TAG = re.compile(r"<title>(.*?)</title>", re.DOTALL)


class ChannelResolveError(Exception):
    """채널을 식별하지 못했을 때."""


class ResolvedChannel(BaseModel):
    youtube_channel_id: str
    title: str
    handle: str | None = None
    thumbnail_url: str | None = None


def parse_channel_page(page_html: str, *, handle: str | None = None) -> ResolvedChannel:
    """채널 페이지 HTML에서 채널 ID·제목·아바타·핸들을 뽑는다 (순수 함수).

    handle은 URL에서 이미 알고 있으면 넘긴다 (canonical에서 찾지 못할 때의 대체값).
    """
    channel_id = next((m.group(1) for p in _ID_PATTERNS if (m := p.search(page_html))), None)
    if not channel_id:
        raise ChannelResolveError("채널 ID를 찾지 못했습니다")

    title = None
    if m := _OG_TITLE.search(page_html):
        title = html.unescape(m.group(1)).strip()
    if not title and (m := _TITLE_TAG.search(page_html)):
        title = html.unescape(m.group(1)).replace("- YouTube", "").strip()

    avatar = html.unescape(m.group(1)) if (m := _OG_IMAGE.search(page_html)) else None
    found_handle = (
        html.unescape(m.group(1)) if (m := _HANDLE_IN_CANONICAL.search(page_html)) else None
    )
    return ResolvedChannel(
        youtube_channel_id=channel_id,
        title=title or handle or channel_id,
        handle=found_handle or handle,
        thumbnail_url=avatar or None,
    )


def _get(url: str, *, timeout: float) -> str:
    headers = {"User-Agent": _USER_AGENT, "Accept-Language": "ko,en;q=0.8"}
    cookies = {"CONSENT": "YES+1", "SOCS": "CAI"}  # 동의 페이지로 리다이렉트되는 것을 막는다
    try:
        resp = httpx.get(
            url, headers=headers, cookies=cookies, timeout=timeout, follow_redirects=True
        )
        resp.raise_for_status()
    except httpx.HTTPError as e:
        raise ChannelResolveError(f"채널 페이지 조회 실패: {e}") from e
    return resp.text


def fetch_channel_by_handle(handle: str, *, timeout: float = 20.0) -> ResolvedChannel:
    return parse_channel_page(
        _get(f"https://www.youtube.com/{handle}", timeout=timeout), handle=handle
    )


def fetch_channel_by_id(channel_id: str, *, timeout: float = 20.0) -> ResolvedChannel:
    page = _get(f"https://www.youtube.com/channel/{channel_id}", timeout=timeout)
    resolved = parse_channel_page(page)
    if resolved.youtube_channel_id != channel_id:  # 페이지에 다른 채널 ID가 먼저 나온 경우 방어
        resolved.youtube_channel_id = channel_id
    return resolved


def resolve_channel(parsed: ParsedYoutubeUrl) -> ResolvedChannel:
    """파싱된 URL(채널 또는 영상)에서 구독 대상 채널을 알아낸다."""
    if parsed.kind == "video":
        assert parsed.video_id
        try:
            meta = fetch_metadata(parsed.video_id)
        except MetadataError as e:
            raise ChannelResolveError(f"영상의 채널을 확인하지 못했습니다: {e}") from e
        if not meta.channel_id:
            raise ChannelResolveError("영상의 채널 ID를 알 수 없습니다")
        try:  # 아바타·핸들까지 얻을 수 있으면 얻는다 (실패해도 영상 메타데이터로 충분)
            return fetch_channel_by_id(meta.channel_id)
        except ChannelResolveError:
            return ResolvedChannel(
                youtube_channel_id=meta.channel_id, title=meta.channel_title or meta.channel_id
            )
    if parsed.channel_id:
        return fetch_channel_by_id(parsed.channel_id)
    assert parsed.handle
    return fetch_channel_by_handle(parsed.handle)
