"""채널 RSS 새 영상 감지 (PLAN §6.1).

- 피드 파싱·자격 판정은 순수 함수/주입 가능한 함수로 분리해 픽스처로 테스트한다.
- 자동 감지에서는 Shorts·라이브 다시보기를 제외하고, 제외한 영상도 `skipped`로 기록해 재평가하지 않는다.
- 진행 중/예정 라이브나 메타데이터 일시 실패는 기록하지 않고 보류한다 (다음 sync에서 다시 평가).
"""

from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Literal

import feedparser
import httpx
from pydantic import BaseModel

from ytsum.db.models import ChannelRow
from ytsum.db.repository import Repository
from ytsum.youtube.metadata import LiveNotReadyError, MetadataError, VideoMetadata, fetch_metadata

FEED_URL = "https://www.youtube.com/feeds/videos.xml"
FEED_MAX_ENTRIES = 15  # YouTube RSS가 주는 최대 개수
SHORTS_MAX_SEC = 60
_USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/131.0"


class RssError(Exception):
    """피드를 가져오거나 해석하지 못했을 때."""


class RssEntry(BaseModel):
    video_id: str
    title: str
    published_at: str | None = None  # ISO 8601 UTC
    link: str = ""

    @property
    def thumbnail_url(self) -> str:
        return f"https://i.ytimg.com/vi/{self.video_id}/hqdefault.jpg"


class RssFeed(BaseModel):
    channel_title: str | None = None
    entries: list[RssEntry]  # 피드 순서(최신순)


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


def parse_feed(xml_text: str) -> RssFeed:
    """Atom 피드 XML → RssFeed (순수 함수)."""
    parsed = feedparser.parse(xml_text)
    if parsed.bozo and not parsed.entries and not parsed.feed.get("title"):
        raise RssError(f"피드를 해석할 수 없습니다: {parsed.bozo_exception}")
    entries: list[RssEntry] = []
    for e in parsed.entries:
        video_id = e.get("yt_videoid")
        if not video_id:
            continue
        entries.append(
            RssEntry(
                video_id=video_id,
                title=e.get("title") or "(제목 없음)",
                published_at=_to_utc_iso(e.get("published")),
                link=e.get("link") or "",
            )
        )
    return RssFeed(channel_title=parsed.feed.get("title"), entries=entries)


def fetch_feed(youtube_channel_id: str, *, timeout: float = 20.0) -> RssFeed:
    try:
        resp = httpx.get(
            FEED_URL,
            params={"channel_id": youtube_channel_id},
            headers={"User-Agent": _USER_AGENT},
            timeout=timeout,
            follow_redirects=True,
        )
        resp.raise_for_status()
    except httpx.HTTPError as e:
        raise RssError(f"RSS 조회 실패: {e}") from e
    return parse_feed(resp.text)


# ───────────────────────── 자격 판정 ─────────────────────────


@dataclass
class EntryDecision:
    action: Literal["pending", "skipped", "defer"]
    reason: str = ""
    meta: VideoMetadata | None = None


def is_shorts_link(link: str) -> bool:
    return "/shorts/" in link


def evaluate_entry(
    entry: RssEntry,
    fetch_meta: Callable[[str], VideoMetadata] = fetch_metadata,
    *,
    include_live: bool = False,
) -> EntryDecision:
    """자동 감지 대상인지 판정한다: Shorts·라이브 다시보기는 skipped, 라이브 예정/조회 실패는 defer.

    include_live(채널 설정)가 켜져 있으면 라이브 다시보기도 pending으로 둔다.
    진행 중·예정 라이브는 설정과 무관하게 끝날 때까지 defer한다."""
    if is_shorts_link(entry.link):
        return EntryDecision("skipped", "Shorts")
    try:
        meta = fetch_meta(entry.video_id)
    except LiveNotReadyError:
        return EntryDecision("defer", "라이브 진행 중/예정 — 종료 후 다시 확인")
    except MetadataError as e:
        return EntryDecision("defer", f"메타데이터 조회 실패 — 다음에 다시 확인 ({e})")
    if meta.duration_sec is not None and meta.duration_sec <= SHORTS_MAX_SEC:
        return EntryDecision("skipped", "Shorts(60초 이하)", meta)
    if meta.is_live_archive and not include_live:
        return EntryDecision("skipped", "라이브 다시보기", meta)
    return EntryDecision("pending", "", meta)


# ───────────────────────── 채널 수집 ─────────────────────────


@dataclass
class CollectResult:
    channel: ChannelRow
    new_pending: list[RssEntry] = field(default_factory=list)
    skipped: list[tuple[RssEntry, str]] = field(default_factory=list)
    deferred: list[tuple[RssEntry, str]] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    is_initial: bool = False


def collect_channel(
    repo: Repository,
    channel: ChannelRow,
    *,
    dry_run: bool = False,
    feed: RssFeed | None = None,
    fetch_meta: Callable[[str], VideoMetadata] = fetch_metadata,
    on_metadata: Callable[[VideoMetadata], None] | None = None,
) -> CollectResult:
    """채널 피드에서 새 영상을 찾아 videos에 기록한다 (dry_run이면 기록하지 않고 계획만 반환).

    - 첫 확인(last_checked_at 없음): 최신 적격 영상 1편만 pending, 나머지 기존 영상은 전부 skipped.
    - 이후: 아직 DB에 없는 영상만 평가 — 적격이면 pending, Shorts·라이브 다시보기(채널이 라이브 포함이면 pending)는 skipped, 보류는 기록 안 함.
    - 마지막 확인 이후 영상이 15편 전부면 누락 가능성을 경고한다.
    """
    feed = feed or fetch_feed(channel.youtube_channel_id)
    result = CollectResult(channel=channel, is_initial=channel.last_checked_at is None)

    if (
        channel.last_checked_at
        and len(feed.entries) >= FEED_MAX_ENTRIES
        and all(e.published_at and e.published_at > channel.last_checked_at for e in feed.entries)
    ):
        result.warnings.append(
            f"{channel.title}: 최근 {len(feed.entries)}편이 모두 마지막 확인({channel.last_checked_at[:10]}) "
            "이후 영상입니다. 더 오래된 새 영상이 누락됐을 수 있습니다."
        )

    new_entries = [e for e in feed.entries if repo.get_video_by_youtube_id(e.video_id) is None]
    new_entries.sort(key=lambda e: e.published_at or "", reverse=True)  # 최신 먼저

    def record(entry: RssEntry, status: str, meta: VideoMetadata | None) -> None:
        if dry_run:
            return
        repo.upsert_video(
            youtube_video_id=entry.video_id,
            title=(meta.title if meta else entry.title),
            source="rss",
            description=meta.description if meta else None,
            published_at=entry.published_at or (meta.published_at if meta else None),
            duration_sec=meta.duration_sec if meta else None,
            thumbnail_url=(
                meta.thumbnail_url if meta and meta.thumbnail_url else entry.thumbnail_url
            ),
            is_live_archive=bool(meta and meta.is_live_archive),
            channel_id=channel.id,
            channel_title=meta.channel_title if meta else None,
            status=status,
        )
        if meta and on_metadata:
            on_metadata(meta)

    picked_initial = False
    for entry in new_entries:
        if result.is_initial and picked_initial:
            result.skipped.append((entry, "구독 이전 영상"))
            record(entry, "skipped", None)
            continue
        decision = evaluate_entry(entry, fetch_meta, include_live=channel.include_live)
        if decision.action == "defer":
            result.deferred.append((entry, decision.reason))
        elif decision.action == "skipped":
            result.skipped.append((entry, decision.reason))
            record(entry, "skipped", decision.meta)
        else:
            result.new_pending.append(entry)
            record(entry, "pending", decision.meta)
            picked_initial = True

    if not dry_run:
        repo.touch_channel_checked(channel.id)
    return result
