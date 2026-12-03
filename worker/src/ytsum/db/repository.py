"""저장소 계층. 지금은 SQLite 구현만 있고, 클라우드 이전 때 같은 Protocol의 구현체를 추가한다."""

import base64
import json
import sqlite3
import uuid
from collections.abc import Iterable
from datetime import UTC, datetime, timedelta
from typing import Any, Protocol

from ytsum.db.models import (
    ChannelInfo,
    ChannelRow,
    InvalidCursorError,
    QueueItem,
    SummaryDetail,
    SummaryListItem,
    SummaryPage,
    SummaryRecord,
    VideoRow,
)
from ytsum.summarize.models import SummaryResult

__all__ = [
    "ChannelInfo",
    "ChannelRow",
    "InvalidCursorError",
    "QueueItem",
    "Repository",
    "SqliteRepository",
    "SummaryDetail",
    "SummaryListItem",
    "SummaryPage",
    "SummaryRecord",
    "VideoRow",
]

# 이 상태에서 오래 머문 영상은 중단된 처리로 본다 (retry --stuck 대상)
IN_FLIGHT_STATUSES = ("fetching_transcript", "summarizing", "enriching")


def _now() -> str:
    return datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def _dump(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False)


def _new_id() -> str:
    return str(uuid.uuid4())


class Repository(Protocol):
    """파이프라인·sync·API가 쓰는 저장소 인터페이스. 클라우드 이전 때 구현체만 추가한다."""

    # 영상
    def upsert_video(
        self,
        *,
        youtube_video_id: str,
        title: str,
        source: str,
        description: str | None = None,
        published_at: str | None = None,
        duration_sec: int | None = None,
        thumbnail_url: str | None = None,
        is_live_archive: bool = False,
        channel_id: str | None = None,
        channel_title: str | None = None,
        status: str = "pending",
    ) -> str: ...
    def get_video_by_youtube_id(self, youtube_video_id: str) -> VideoRow | None: ...
    def update_video_status(self, video_id: str, status: str, error: str | None = None) -> None: ...
    def requeue_video(self, video_id: str, *, source: str | None = None) -> None: ...
    def list_videos_by_status(self, statuses: Iterable[str]) -> list[VideoRow]: ...
    def list_pending_videos(self) -> list[VideoRow]: ...
    def list_videos_missing_channel_title(self) -> list[VideoRow]: ...
    def set_video_channel_title(self, video_id: str, channel_title: str) -> None: ...
    def reset_failed_videos(self) -> int: ...
    def reset_stuck_videos(self, older_than_minutes: int = 120) -> int: ...

    # 자막·요약
    def save_transcript(
        self, video_id: str, language: str | None, method: str, text: str
    ) -> None: ...
    def save_summary(
        self, video_id: str, result: SummaryResult, *, model: str | None, processing_sec: int
    ) -> None: ...
    def save_enrichment(
        self,
        video_id: str,
        *,
        tldr: str,
        key_points: list[str],
        sections: list[dict[str, Any]],
        keywords: list[str],
        sources: list[dict[str, str]],
        confidence: float,
    ) -> None: ...
    def get_summary_by_youtube_id(self, youtube_video_id: str) -> SummaryRecord | None: ...
    def list_summaries(
        self,
        *,
        limit: int = 20,
        cursor: str | None = None,
        channel_id: str | None = None,
        bookmarked: bool = False,
        unread: bool = False,
    ) -> SummaryPage: ...
    def get_summary_detail(self, video_id: str) -> SummaryDetail | None: ...
    def update_summary_flags(
        self, video_id: str, *, is_read: bool | None = None, is_bookmarked: bool | None = None
    ) -> SummaryDetail | None: ...

    # 채널
    def find_channel_by_youtube_id(self, youtube_channel_id: str) -> ChannelRow | None: ...
    def find_channel(self, ref: str) -> ChannelRow | None: ...
    def get_channel(self, channel_id: str) -> ChannelInfo | None: ...
    def upsert_channel(
        self,
        *,
        youtube_channel_id: str,
        title: str,
        handle: str | None = None,
        thumbnail_url: str | None = None,
    ) -> ChannelRow: ...
    def list_channels(self, *, active_only: bool = False) -> list[ChannelInfo]: ...
    def set_channel_active(self, channel_id: str, is_active: bool) -> ChannelInfo | None: ...
    def touch_channel_checked(self, channel_id: str) -> None: ...
    def delete_channel(self, channel_id: str) -> bool: ...

    # 예약 대기열
    def create_share_request(
        self,
        *,
        kind: str,
        url: str,
        youtube_video_id: str | None = None,
        title: str | None = None,
        thumbnail_url: str | None = None,
    ) -> QueueItem: ...
    def get_share_request(self, request_id: str) -> QueueItem | None: ...
    def find_active_share_request(
        self, *, kind: str, youtube_video_id: str | None = None, url: str | None = None
    ) -> QueueItem | None: ...
    def list_share_requests(
        self, statuses: Iterable[str] | None = None, *, oldest_first: bool = False
    ) -> list[QueueItem]: ...
    def count_share_requests(self, status: str) -> int: ...
    def update_share_request(
        self,
        request_id: str,
        status: str,
        *,
        video_id: str | None = None,
        error: str | None = None,
    ) -> None: ...
    def delete_pending_share_request(self, request_id: str) -> bool: ...
    def reset_failed_share_requests(self) -> int: ...


def _video_row(row: sqlite3.Row) -> VideoRow:
    data = dict(row)
    data["is_live_archive"] = bool(data["is_live_archive"])
    return VideoRow.model_validate({k: data[k] for k in VideoRow.model_fields})


def _channel_row(row: sqlite3.Row) -> ChannelInfo:
    d = dict(row)
    d["is_active"] = bool(d["is_active"])
    d.setdefault("summary_count", 0)
    return ChannelInfo.model_validate({k: d[k] for k in ChannelInfo.model_fields})


def _queue_item(row: sqlite3.Row) -> QueueItem:
    return QueueItem.model_validate({k: row[k] for k in QueueItem.model_fields})


def _placeholders(values: list[str]) -> str:
    return ",".join("?" for _ in values)


def encode_cursor(created_at: str, video_id: str) -> str:
    return base64.urlsafe_b64encode(f"{created_at}|{video_id}".encode()).decode()


def decode_cursor(cursor: str) -> tuple[str, str]:
    try:
        created_at, video_id = base64.urlsafe_b64decode(cursor.encode()).decode().split("|", 1)
    except (ValueError, UnicodeDecodeError) as e:
        raise InvalidCursorError("잘못된 cursor입니다") from e
    return created_at, video_id


_CHANNEL_SELECT = """SELECT c.*, (SELECT COUNT(*) FROM videos v JOIN summaries s ON s.video_id = v.id
                                  WHERE v.channel_id = c.id) AS summary_count
                     FROM channels c"""

_SUMMARY_LIST_SELECT = """SELECT s.video_id, s.tldr, s.content_type, s.enriched, s.is_read,
                                 s.is_bookmarked, s.created_at, v.youtube_video_id, v.title,
                                 v.thumbnail_url, v.duration_sec, v.published_at,
                                 v.is_live_archive, COALESCE(c.title, v.channel_title) AS channel_title
                          FROM summaries s
                          JOIN videos v ON v.id = s.video_id
                          LEFT JOIN channels c ON c.id = v.channel_id"""


def _summary_list_item(row: sqlite3.Row) -> SummaryListItem:
    d = dict(row)
    for key in ("enriched", "is_read", "is_bookmarked", "is_live_archive"):
        d[key] = bool(d[key])
    return SummaryListItem.model_validate({k: d[k] for k in SummaryListItem.model_fields})


class SqliteRepository:
    """sqlite3.Connection(row_factory=Row)을 감싼 구현. 쓰기마다 짧게 커밋한다."""

    def __init__(self, conn: sqlite3.Connection):
        self.conn = conn

    # ── 영상 ──
    def upsert_video(
        self,
        *,
        youtube_video_id: str,
        title: str,
        source: str,
        description: str | None = None,
        published_at: str | None = None,
        duration_sec: int | None = None,
        thumbnail_url: str | None = None,
        is_live_archive: bool = False,
        channel_id: str | None = None,
        channel_title: str | None = None,
        status: str = "pending",
    ) -> str:
        """youtube_video_id 기준 upsert. 기존 행은 메타데이터만 갱신(상태·source는 유지)하고 id를 반환.

        status는 새로 만들 때만 쓴다 (RSS가 제외한 영상을 'skipped'로 기록할 때 사용)."""
        existing = self.conn.execute(
            "SELECT id FROM videos WHERE youtube_video_id = ?", (youtube_video_id,)
        ).fetchone()
        with self.conn:
            if existing:
                self.conn.execute(
                    """UPDATE videos SET title = ?, description = ?, published_at = ?,
                       duration_sec = ?, thumbnail_url = ?, is_live_archive = ?,
                       channel_id = COALESCE(?, channel_id),
                       channel_title = COALESCE(?, channel_title), updated_at = ?
                       WHERE id = ?""",
                    (
                        title,
                        description,
                        published_at,
                        duration_sec,
                        thumbnail_url,
                        int(is_live_archive),
                        channel_id,
                        channel_title,
                        _now(),
                        existing["id"],
                    ),
                )
                return existing["id"]
            video_id = _new_id()
            self.conn.execute(
                """INSERT INTO videos (id, channel_id, channel_title, youtube_video_id, title,
                   description, published_at, duration_sec, thumbnail_url, is_live_archive,
                   source, status)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (
                    video_id,
                    channel_id,
                    channel_title,
                    youtube_video_id,
                    title,
                    description,
                    published_at,
                    duration_sec,
                    thumbnail_url,
                    int(is_live_archive),
                    source,
                    status,
                ),
            )
            return video_id

    def get_video_by_youtube_id(self, youtube_video_id: str) -> VideoRow | None:
        row = self.conn.execute(
            "SELECT * FROM videos WHERE youtube_video_id = ?", (youtube_video_id,)
        ).fetchone()
        return _video_row(row) if row else None

    def update_video_status(self, video_id: str, status: str, error: str | None = None) -> None:
        with self.conn:
            self.conn.execute(
                "UPDATE videos SET status = ?, error = ?, updated_at = ? WHERE id = ?",
                (status, error, _now(), video_id),
            )

    # ── 자막 ──
    def save_transcript(self, video_id: str, language: str | None, method: str, text: str) -> None:
        with self.conn:
            self.conn.execute(
                """INSERT INTO transcripts (video_id, language, method, text, char_count)
                   VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT(video_id) DO UPDATE SET language = excluded.language,
                     method = excluded.method, text = excluded.text,
                     char_count = excluded.char_count""",
                (video_id, language, method, text, len(text)),
            )

    # ── 요약 ──
    def save_summary(
        self, video_id: str, result: SummaryResult, *, model: str | None, processing_sec: int
    ) -> None:
        """요약 upsert. 재요약해도 is_read/is_bookmarked는 유지한다. sections는 enriched:false로 저장."""
        sections = [{"title": s.title, "body": s.body, "enriched": False} for s in result.sections]
        with self.conn:
            self.conn.execute(
                """INSERT INTO summaries (video_id, tldr, key_points, sections, keywords,
                     content_type, sources, enriched, confidence, model, processing_sec)
                   VALUES (?, ?, ?, ?, ?, ?, '[]', 0, ?, ?, ?)
                   ON CONFLICT(video_id) DO UPDATE SET tldr = excluded.tldr,
                     key_points = excluded.key_points, sections = excluded.sections,
                     keywords = excluded.keywords, content_type = excluded.content_type,
                     sources = '[]', enriched = 0, confidence = excluded.confidence,
                     model = excluded.model, processing_sec = excluded.processing_sec,
                     updated_at = ?""",
                (
                    video_id,
                    result.tldr,
                    _dump(result.key_points),
                    _dump(sections),
                    _dump(result.keywords),
                    result.content_type.value,
                    result.confidence,
                    model,
                    processing_sec,
                    _now(),
                ),
            )

    def get_summary_by_youtube_id(self, youtube_video_id: str) -> SummaryRecord | None:
        row = self.conn.execute(
            """SELECT s.*, v.youtube_video_id, v.title, v.thumbnail_url, COALESCE(c.title, v.channel_title) AS channel_title
               FROM summaries s
               JOIN videos v ON v.id = s.video_id
               LEFT JOIN channels c ON c.id = v.channel_id
               WHERE v.youtube_video_id = ?""",
            (youtube_video_id,),
        ).fetchone()
        if not row:
            return None
        d = dict(row)
        for key in ("key_points", "sections", "keywords", "sources"):
            d[key] = json.loads(d[key])
        for key in ("enriched", "is_read", "is_bookmarked"):
            d[key] = bool(d[key])
        return SummaryRecord.model_validate({k: d[k] for k in SummaryRecord.model_fields})

    def save_enrichment(
        self,
        video_id: str,
        *,
        tldr: str,
        key_points: list[str],
        sections: list[dict[str, Any]],
        keywords: list[str],
        sources: list[dict[str, str]],
        confidence: float,
    ) -> None:
        """보충 결과로 요약을 갱신하고 enriched=1로 표시한다. (영상당 1회, 호출자가 보장)"""
        with self.conn:
            self.conn.execute(
                """UPDATE summaries SET tldr = ?, key_points = ?, sections = ?, keywords = ?,
                   sources = ?, enriched = 1, confidence = ?, updated_at = ? WHERE video_id = ?""",
                (
                    tldr,
                    _dump(key_points),
                    _dump(sections),
                    _dump(keywords),
                    _dump(sources),
                    confidence,
                    _now(),
                    video_id,
                ),
            )

    # ── 영상 조회·상태 ──
    def requeue_video(self, video_id: str, *, source: str | None = None) -> None:
        """영상을 다시 pending으로 돌린다 (skipped/failed 영상을 공유로 예약했을 때). source 지정 시 변경."""
        with self.conn:
            self.conn.execute(
                """UPDATE videos SET status = 'pending', error = NULL,
                   source = COALESCE(?, source), updated_at = ? WHERE id = ?""",
                (source, _now(), video_id),
            )

    def list_videos_by_status(self, statuses: Iterable[str]) -> list[VideoRow]:
        values = list(statuses)
        if not values:
            return []
        rows = self.conn.execute(
            f"SELECT * FROM videos WHERE status IN ({_placeholders(values)}) ORDER BY created_at",
            values,
        ).fetchall()
        return [_video_row(r) for r in rows]

    def list_videos_missing_channel_title(self) -> list[VideoRow]:
        """채널명을 알 수 없는 영상: 구독 채널도 없고 저장된 채널명도 없는 영상."""
        rows = self.conn.execute(
            "SELECT * FROM videos WHERE channel_id IS NULL AND channel_title IS NULL"
            " ORDER BY created_at"
        ).fetchall()
        return [_video_row(r) for r in rows]

    def set_video_channel_title(self, video_id: str, channel_title: str) -> None:
        with self.conn:
            self.conn.execute(
                "UPDATE videos SET channel_title = ?, updated_at = ? WHERE id = ?",
                (channel_title, _now(), video_id),
            )

    def list_pending_videos(self) -> list[VideoRow]:
        """처리 순서대로: 공유·CLI 영상(등록순) → RSS 영상(게시일 오래된 순)."""
        rows = self.conn.execute(
            """SELECT * FROM videos WHERE status = 'pending'
               ORDER BY (source = 'rss'),
                        CASE WHEN source = 'rss' THEN COALESCE(published_at, created_at)
                             ELSE created_at END,
                        created_at"""
        ).fetchall()
        return [_video_row(r) for r in rows]

    def reset_failed_videos(self) -> int:
        with self.conn:
            cur = self.conn.execute(
                "UPDATE videos SET status = 'pending', error = NULL, updated_at = ? "
                "WHERE status = 'failed'",
                (_now(),),
            )
        return cur.rowcount

    def reset_stuck_videos(self, older_than_minutes: int = 120) -> int:
        """처리 중 상태로 오래 멈춘 영상(중단된 실행의 흔적)을 pending으로 되돌린다."""
        cutoff = (datetime.now(UTC) - timedelta(minutes=older_than_minutes)).strftime(
            "%Y-%m-%dT%H:%M:%S.%f"
        )[:-3] + "Z"
        statuses = list(IN_FLIGHT_STATUSES)
        with self.conn:
            cur = self.conn.execute(
                f"UPDATE videos SET status = 'pending', error = NULL, updated_at = ? "
                f"WHERE status IN ({_placeholders(statuses)}) AND updated_at < ?",
                (_now(), *statuses, cutoff),
            )
        return cur.rowcount

    # ── 요약 목록·상세 (API) ──
    def list_summaries(
        self,
        *,
        limit: int = 20,
        cursor: str | None = None,
        channel_id: str | None = None,
        bookmarked: bool = False,
        unread: bool = False,
    ) -> SummaryPage:
        """최신(created_at 내림차순)순 커서 페이지네이션. cursor는 불투명 문자열."""
        where: list[str] = []
        params: list[Any] = []
        if channel_id:
            where.append("v.channel_id = ?")
            params.append(channel_id)
        if bookmarked:
            where.append("s.is_bookmarked = 1")
        if unread:
            where.append("s.is_read = 0")
        if cursor:
            created_at, last_id = decode_cursor(cursor)
            where.append("(s.created_at < ? OR (s.created_at = ? AND s.video_id < ?))")
            params += [created_at, created_at, last_id]
        sql = _SUMMARY_LIST_SELECT
        if where:
            sql += " WHERE " + " AND ".join(where)
        sql += " ORDER BY s.created_at DESC, s.video_id DESC LIMIT ?"
        rows = self.conn.execute(sql, (*params, limit + 1)).fetchall()
        items = [_summary_list_item(r) for r in rows[:limit]]
        next_cursor = None
        if len(rows) > limit and items:
            last = items[-1]
            next_cursor = encode_cursor(last.created_at, last.video_id)
        return SummaryPage(items=items, next_cursor=next_cursor)

    def get_summary_detail(self, video_id: str) -> SummaryDetail | None:
        row = self.conn.execute(
            _SUMMARY_LIST_SELECT.replace(
                "s.is_bookmarked,",
                "s.is_bookmarked, s.key_points, s.sections, s.keywords, s.sources, s.confidence,"
                " v.description,",
            )
            + " WHERE s.video_id = ?",
            (video_id,),
        ).fetchone()
        if not row:
            return None
        d = dict(row)
        for key in ("enriched", "is_read", "is_bookmarked", "is_live_archive"):
            d[key] = bool(d[key])
        for key in ("key_points", "sections", "keywords", "sources"):
            d[key] = json.loads(d[key])
        d["youtube_url"] = f"https://www.youtube.com/watch?v={d['youtube_video_id']}"
        return SummaryDetail.model_validate({k: d[k] for k in SummaryDetail.model_fields})

    def update_summary_flags(
        self, video_id: str, *, is_read: bool | None = None, is_bookmarked: bool | None = None
    ) -> SummaryDetail | None:
        """읽음·북마크 갱신. 요약이 없으면 None. 값이 None인 필드는 건드리지 않는다."""
        with self.conn:
            self.conn.execute(
                """UPDATE summaries SET is_read = COALESCE(?, is_read),
                   is_bookmarked = COALESCE(?, is_bookmarked) WHERE video_id = ?""",
                (
                    None if is_read is None else int(is_read),
                    None if is_bookmarked is None else int(is_bookmarked),
                    video_id,
                ),
            )
        return self.get_summary_detail(video_id)

    # ── 채널 ──
    def find_channel_by_youtube_id(self, youtube_channel_id: str) -> ChannelRow | None:
        row = self.conn.execute(
            _CHANNEL_SELECT + " WHERE c.youtube_channel_id = ?", (youtube_channel_id,)
        ).fetchone()
        return _channel_row(row) if row else None

    def find_channel(self, ref: str) -> ChannelRow | None:
        """내부 id, UC... 채널 ID, @handle(대소문자 무시, @ 생략 가능) 중 무엇으로든 찾는다."""
        ref = ref.strip()
        handle = ref if ref.startswith("@") else f"@{ref}"
        row = self.conn.execute(
            _CHANNEL_SELECT
            + " WHERE c.id = ? OR c.youtube_channel_id = ? OR LOWER(c.handle) = LOWER(?)",
            (ref, ref, handle),
        ).fetchone()
        return _channel_row(row) if row else None

    def get_channel(self, channel_id: str) -> ChannelInfo | None:
        row = self.conn.execute(_CHANNEL_SELECT + " WHERE c.id = ?", (channel_id,)).fetchone()
        return _channel_row(row) if row else None

    def upsert_channel(
        self,
        *,
        youtube_channel_id: str,
        title: str,
        handle: str | None = None,
        thumbnail_url: str | None = None,
    ) -> ChannelRow:
        """youtube_channel_id 기준 upsert. 기존 채널은 제목을 갱신하고 handle/썸네일은 새 값이 있을 때만 바꾼다."""
        with self.conn:
            self.conn.execute(
                """INSERT INTO channels (id, youtube_channel_id, title, handle, thumbnail_url)
                   VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT(youtube_channel_id) DO UPDATE SET title = excluded.title,
                     handle = COALESCE(excluded.handle, handle),
                     thumbnail_url = COALESCE(excluded.thumbnail_url, thumbnail_url)""",
                (_new_id(), youtube_channel_id, title, handle, thumbnail_url),
            )
        channel = self.find_channel_by_youtube_id(youtube_channel_id)
        assert channel is not None
        return channel

    def list_channels(self, *, active_only: bool = False) -> list[ChannelInfo]:
        sql = _CHANNEL_SELECT + (" WHERE c.is_active = 1" if active_only else "")
        rows = self.conn.execute(sql + " ORDER BY c.created_at, c.title").fetchall()
        return [_channel_row(r) for r in rows]

    def set_channel_active(self, channel_id: str, is_active: bool) -> ChannelInfo | None:
        with self.conn:
            self.conn.execute(
                "UPDATE channels SET is_active = ? WHERE id = ?", (int(is_active), channel_id)
            )
        return self.get_channel(channel_id)

    def touch_channel_checked(self, channel_id: str) -> None:
        with self.conn:
            self.conn.execute(
                "UPDATE channels SET last_checked_at = ? WHERE id = ?", (_now(), channel_id)
            )

    def delete_channel(self, channel_id: str) -> bool:
        """채널 행만 지운다. 영상·요약은 남기고 channel_id만 NULL로 되돌린다."""
        with self.conn:
            self.conn.execute(
                "UPDATE videos SET channel_id = NULL WHERE channel_id = ?", (channel_id,)
            )
            cur = self.conn.execute("DELETE FROM channels WHERE id = ?", (channel_id,))
        return cur.rowcount > 0

    # ── 예약 대기열 ──
    def create_share_request(
        self,
        *,
        kind: str,
        url: str,
        youtube_video_id: str | None = None,
        title: str | None = None,
        thumbnail_url: str | None = None,
    ) -> QueueItem:
        """대기열 등록(pending). 같은 영상의 진행 중 summarize 예약이 있으면 sqlite3.IntegrityError."""
        request_id = _new_id()
        with self.conn:
            self.conn.execute(
                """INSERT INTO share_requests (id, kind, url, youtube_video_id, title, thumbnail_url)
                   VALUES (?, ?, ?, ?, ?, ?)""",
                (request_id, kind, url, youtube_video_id, title, thumbnail_url),
            )
        item = self.get_share_request(request_id)
        assert item is not None
        return item

    def get_share_request(self, request_id: str) -> QueueItem | None:
        row = self.conn.execute(
            "SELECT * FROM share_requests WHERE id = ?", (request_id,)
        ).fetchone()
        return _queue_item(row) if row else None

    def find_active_share_request(
        self, *, kind: str, youtube_video_id: str | None = None, url: str | None = None
    ) -> QueueItem | None:
        """pending/processing 상태의 같은 예약을 찾는다 (영상 ID 또는 URL 기준)."""
        if youtube_video_id:
            cond, value = "youtube_video_id = ?", youtube_video_id
        elif url:
            cond, value = "url = ?", url
        else:
            return None
        row = self.conn.execute(
            f"SELECT * FROM share_requests WHERE kind = ? AND {cond} "
            "AND status IN ('pending', 'processing') ORDER BY created_at LIMIT 1",
            (kind, value),
        ).fetchone()
        return _queue_item(row) if row else None

    def list_share_requests(
        self, statuses: Iterable[str] | None = None, *, oldest_first: bool = False
    ) -> list[QueueItem]:
        """statuses가 None이면 전체. 기본은 최신순(API), sync는 oldest_first=True."""
        sql, params = "SELECT * FROM share_requests", []
        if statuses is not None:
            params = list(statuses)
            if not params:
                return []
            sql += f" WHERE status IN ({_placeholders(params)})"
        sql += " ORDER BY created_at " + ("ASC" if oldest_first else "DESC") + ", rowid"
        return [_queue_item(r) for r in self.conn.execute(sql, params).fetchall()]

    def count_share_requests(self, status: str) -> int:
        row = self.conn.execute(
            "SELECT COUNT(*) FROM share_requests WHERE status = ?", (status,)
        ).fetchone()
        return int(row[0])

    def update_share_request(
        self,
        request_id: str,
        status: str,
        *,
        video_id: str | None = None,
        error: str | None = None,
    ) -> None:
        """상태 전이. done/failed면 handled_at을 기록하고, 그 외(pending/processing)면 비운다."""
        handled_at = _now() if status in ("done", "failed") else None
        with self.conn:
            self.conn.execute(
                """UPDATE share_requests SET status = ?, video_id = COALESCE(?, video_id),
                   error = ?, handled_at = ? WHERE id = ?""",
                (status, video_id, error, handled_at, request_id),
            )

    def delete_pending_share_request(self, request_id: str) -> bool:
        """pending 예약만 삭제한다. 없거나 pending이 아니면 False (API: 404/409 구분은 get_share_request로)."""
        with self.conn:
            cur = self.conn.execute(
                "DELETE FROM share_requests WHERE id = ? AND status = 'pending'", (request_id,)
            )
        return cur.rowcount > 0

    def reset_failed_share_requests(self) -> int:
        """failed 예약을 pending으로 되돌린다. 같은 영상의 진행 중 예약이 이미 있으면 그 실패 건은 삭제."""
        count = 0
        failed = self.conn.execute("SELECT id FROM share_requests WHERE status = 'failed'")
        for (request_id,) in failed.fetchall():
            try:
                with self.conn:
                    self.conn.execute(
                        "UPDATE share_requests SET status = 'pending', error = NULL, "
                        "handled_at = NULL WHERE id = ?",
                        (request_id,),
                    )
                count += 1
            except sqlite3.IntegrityError:
                with self.conn:
                    self.conn.execute("DELETE FROM share_requests WHERE id = ?", (request_id,))
        return count
