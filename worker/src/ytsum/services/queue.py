"""대기열 등록 서비스. `ytsum add`와 API의 `POST /queue`가 같이 쓴다 (docs/api.md 규칙 그대로).

규칙 요약
- 입력 텍스트에서 첫 번째 YouTube URL을 찾는다 (공유 문구 전체가 와도 됨). 없으면 NoYoutubeUrlError.
- summarize + 채널 URL → NotAVideoUrlError("영상 URL이 아닙니다").
- subscribe + 영상 URL → 그 영상의 채널을 구독 대상으로 삼는다 (채널 ID 확인은 sync 때 수행).
- 중복: 이미 요약됨 → already_summarized(+video_id), 이미 예약됨 → already_queued(+기존 item).
- 미리보기(oEmbed, 5초 제한)는 실패해도 등록을 막지 않는다.
"""

import sqlite3
from collections.abc import Callable
from dataclasses import dataclass
from typing import Literal

from ytsum.db.models import QueueItem, ShareKind
from ytsum.db.repository import Repository
from ytsum.youtube.oembed import OembedPreview, fetch_oembed_preview
from ytsum.youtube.url import ParsedYoutubeUrl, find_youtube_url

EnqueueOutcome = Literal["queued", "already_queued", "already_summarized"]


class QueueError(Exception):
    """등록할 수 없는 입력. API에서는 422 invalid_request로 매핑한다 (메시지는 한국어)."""


class NoYoutubeUrlError(QueueError):
    def __init__(self) -> None:
        super().__init__("YouTube URL을 찾을 수 없습니다")


class NotAVideoUrlError(QueueError):
    def __init__(self) -> None:
        super().__init__("영상 URL이 아닙니다")


@dataclass
class EnqueueResult:
    result: EnqueueOutcome
    item: QueueItem | None = None  # queued/already_queued일 때 예약 항목 (이미 구독 중이면 None)
    video_id: str | None = None  # already_summarized일 때 영상 uuid
    message: str = ""  # CLI 표시용 한국어 설명


PreviewFn = Callable[[str], OembedPreview | None]


def enqueue(
    repo: Repository,
    text: str,
    kind: ShareKind,
    *,
    preview: PreviewFn = fetch_oembed_preview,
) -> EnqueueResult:
    parsed = find_youtube_url(text)
    if parsed is None:
        raise NoYoutubeUrlError
    if kind == "summarize":
        return _enqueue_summarize(repo, parsed, preview)
    return _enqueue_subscribe(repo, parsed, preview)


def _enqueue_summarize(
    repo: Repository, parsed: ParsedYoutubeUrl, preview: PreviewFn
) -> EnqueueResult:
    if parsed.kind != "video" or not parsed.video_id:
        raise NotAVideoUrlError
    video_id = parsed.video_id

    existing = repo.get_video_by_youtube_id(video_id)
    if existing and existing.status == "done" and repo.get_summary_by_youtube_id(video_id):
        return EnqueueResult(
            "already_summarized",
            video_id=existing.id,
            message=f"이미 요약된 영상입니다: {existing.title}",
        )

    active = repo.find_active_share_request(kind="summarize", youtube_video_id=video_id)
    if active:
        return EnqueueResult("already_queued", item=active, message="이미 예약된 영상입니다")

    pv = preview(video_id)
    try:
        item = repo.create_share_request(
            kind="summarize",
            url=parsed.canonical_url,
            youtube_video_id=video_id,
            title=(pv.title if pv else None) or (existing.title if existing else None),
            thumbnail_url=pv.thumbnail_url if pv else None,
        )
    except sqlite3.IntegrityError:  # 동시에 같은 영상이 들어온 경쟁 상태 (부분 unique 인덱스)
        active = repo.find_active_share_request(kind="summarize", youtube_video_id=video_id)
        return EnqueueResult("already_queued", item=active, message="이미 예약된 영상입니다")
    return EnqueueResult("queued", item=item, message="요약 예약을 등록했습니다")


def _enqueue_subscribe(
    repo: Repository, parsed: ParsedYoutubeUrl, preview: PreviewFn
) -> EnqueueResult:
    title: str | None = None
    thumbnail: str | None = None
    video_id: str | None = None

    if parsed.kind == "video":
        video_id = parsed.video_id
        assert video_id
        # DB에 이미 아는 영상이면 그 채널이 구독 중인지 바로 확인한다
        known = repo.get_video_by_youtube_id(video_id)
        channel = repo.get_channel(known.channel_id) if known and known.channel_id else None
        if channel:
            return EnqueueResult(
                "already_queued", message=f"이미 구독 중인 채널입니다: {channel.title}"
            )
        pv = preview(video_id)
        if pv:  # oEmbed의 author_name = 채널명 (구독 대상 표시용)
            title, thumbnail = pv.author_name, pv.thumbnail_url
    else:
        channel = (
            repo.find_channel_by_youtube_id(parsed.channel_id)
            if parsed.channel_id
            else repo.find_channel(parsed.handle or "")
        )
        if channel:
            return EnqueueResult(
                "already_queued", message=f"이미 구독 중인 채널입니다: {channel.title}"
            )
        title = parsed.handle

    url = parsed.canonical_url
    active = repo.find_active_share_request(kind="subscribe", url=url)
    if active:
        return EnqueueResult("already_queued", item=active, message="이미 구독 예약된 채널입니다")
    item = repo.create_share_request(
        kind="subscribe", url=url, youtube_video_id=video_id, title=title, thumbnail_url=thumbnail
    )
    return EnqueueResult("queued", item=item, message="채널 구독 예약을 등록했습니다")
