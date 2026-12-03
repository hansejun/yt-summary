"""YouTube URL 파싱. 공유 시트 텍스트처럼 URL이 섞인 자유 문장도 처리한다 (API의 POST /queue에서도 재사용)."""

import re
from typing import Literal
from urllib.parse import parse_qs, urlparse

from pydantic import BaseModel

_VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
_CHANNEL_ID_RE = re.compile(r"^UC[A-Za-z0-9_-]{22}$")
_HANDLE_RE = re.compile(r"^@[\w.\-]{1,100}$")

# 텍스트 속 URL 후보: 스킴이 있거나, 스킴 없이 youtube.com / youtu.be 로 시작하는 토큰
_URL_CANDIDATE_RE = re.compile(
    r"(?:https?://[^\s<>\"']+)|(?:(?:www\.|m\.|music\.)?(?:youtube\.com|youtu\.be)/[^\s<>\"']+)",
    re.IGNORECASE,
)
_TRAILING_PUNCT = ".,;:!?)]}>'\"。、，"

_YOUTUBE_HOSTS = {"youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"}
_VIDEO_PATH_PREFIXES = ("live", "shorts", "embed", "v")


class ParsedYoutubeUrl(BaseModel):
    """파싱 결과. kind가 video면 video_id, channel이면 channel_id 또는 handle 중 하나가 채워진다."""

    kind: Literal["video", "channel"]
    video_id: str | None = None
    channel_id: str | None = None
    handle: str | None = None  # '@' 포함

    @property
    def canonical_url(self) -> str:
        if self.kind == "video":
            return f"https://www.youtube.com/watch?v={self.video_id}"
        if self.channel_id:
            return f"https://www.youtube.com/channel/{self.channel_id}"
        return f"https://www.youtube.com/{self.handle}"


def _video(video_id: str) -> ParsedYoutubeUrl | None:
    if _VIDEO_ID_RE.match(video_id):
        return ParsedYoutubeUrl(kind="video", video_id=video_id)
    return None


def parse_youtube_url(url: str) -> ParsedYoutubeUrl | None:
    """URL 하나를 파싱한다. YouTube URL이 아니거나 형식을 모르면 None."""
    raw = url.strip().rstrip(_TRAILING_PUNCT)
    if not raw:
        return None
    if "://" not in raw:
        raw = "https://" + raw
    try:
        parsed = urlparse(raw)
    except ValueError:
        return None

    host = (parsed.hostname or "").lower()
    segments = [s for s in parsed.path.split("/") if s]

    if host == "youtu.be":
        return _video(segments[0]) if segments else None

    if host not in _YOUTUBE_HOSTS:
        return None
    if not segments:
        return None

    first = segments[0]
    if first == "watch":
        values = parse_qs(parsed.query).get("v")
        return _video(values[0]) if values else None
    if first in _VIDEO_PATH_PREFIXES and len(segments) >= 2:
        return _video(segments[1])
    if first == "channel" and len(segments) >= 2:
        if _CHANNEL_ID_RE.match(segments[1]):
            return ParsedYoutubeUrl(kind="channel", channel_id=segments[1])
        return None
    if first.startswith("@") and _HANDLE_RE.match(first):
        return ParsedYoutubeUrl(kind="channel", handle=first)
    return None


def find_youtube_url(text: str) -> ParsedYoutubeUrl | None:
    """임의의 텍스트에서 첫 번째로 파싱되는 YouTube URL을 찾는다.

    공유 문구(예: "제목 https://youtu.be/abc...?si=x")나 URL만 있는 입력,
    11자 영상 ID 단독 입력도 허용한다.
    """
    stripped = text.strip()
    if _VIDEO_ID_RE.match(stripped):
        return _video(stripped)
    for match in _URL_CANDIDATE_RE.finditer(text):
        result = parse_youtube_url(match.group(0))
        if result:
            return result
    return None
