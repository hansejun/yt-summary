"""`ytsum sync` 배치 오케스트레이션 (UI 비의존: 출력은 SyncReporter 콜백으로만 내보낸다).

단계
 (a) 대기열 처리: subscribe → 채널 등록, summarize → 영상을 pending(source=share)으로 등록
 (b) 활성 채널 RSS → 새 영상을 pending(source=rss)으로 등록 (Shorts·라이브 다시보기는 skipped)
 (c) pending 영상을 순서대로 요약: 공유 영상 먼저, 그다음 RSS 영상(게시일 오래된 순)

사용량 한도를 만나면 즉시 멈추고, 남은 영상은 pending 그대로, 이 실행이 processing으로 바꾼 예약은 pending으로 되돌린다.
"""

import fcntl
import logging
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Literal

from ytsum.cache import VideoCache
from ytsum.collect.rss import CollectResult, RssError, collect_channel
from ytsum.db.models import ChannelRow, QueueItem
from ytsum.db.repository import IN_FLIGHT_STATUSES, Repository
from ytsum.pipeline import PipelineError, ProcessResult, ProgressEvent, process_video
from ytsum.summarize.claude import UsageLimitError
from ytsum.youtube.channel import ChannelResolveError, ResolvedChannel, resolve_channel
from ytsum.youtube.metadata import LiveNotReadyError, VideoMetadata
from ytsum.youtube.url import parse_youtube_url

logger = logging.getLogger(__name__)


class SyncBusyError(Exception):
    """다른 `ytsum sync`가 이미 실행 중일 때."""


@contextmanager
def sync_lock(path: Path) -> Iterator[None]:
    """sync 동시 실행 방지용 파일 잠금 (프로세스가 죽으면 OS가 자동 해제한다)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w") as fh:
        try:
            fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as e:
            raise SyncBusyError("다른 ytsum sync가 이미 실행 중입니다") from e
        try:
            yield
        finally:
            fcntl.flock(fh, fcntl.LOCK_UN)


@dataclass
class SyncOptions:
    dry_run: bool = False
    limit: int | None = None
    enrich: bool = True


class SyncReporter:
    """진행 출력 훅. 기본 구현은 아무것도 하지 않는다 (CLI가 Rich로 오버라이드)."""

    def info(self, message: str) -> None: ...
    def warn(self, message: str) -> None: ...
    def video_start(self, index: int, total: int, title: str) -> None: ...
    def video_progress(self, event: ProgressEvent) -> None: ...
    def video_end(self, index: int, total: int, outcome: "VideoOutcome") -> None: ...


@dataclass
class VideoOutcome:
    youtube_video_id: str
    title: str
    status: Literal["done", "failed", "deferred"]
    detail: str = ""
    seconds: int | None = None
    enriched: bool = False


@dataclass
class PlanItem:
    """dry-run에서 '이렇게 처리될 것'을 보여주는 항목."""

    kind: Literal["subscribe", "video"]
    source: str
    title: str
    note: str = ""


@dataclass
class SyncReport:
    outcomes: list[VideoOutcome] = field(default_factory=list)
    subscribed: list[str] = field(default_factory=list)
    requests_failed: int = 0
    rss_new: int = 0
    rss_skipped: int = 0
    plan: list[PlanItem] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    remaining_videos: int = 0
    remaining_requests: int = 0
    usage_limited: bool = False
    usage_limit_message: str = ""

    def count(self, status: str) -> int:
        return sum(1 for o in self.outcomes if o.status == status)


ProcessFn = Callable[..., ProcessResult]
ResolveFn = Callable[..., ResolvedChannel]
CollectFn = Callable[..., CollectResult]


def _write_metadata_cache(meta: VideoMetadata) -> None:
    VideoCache(meta.video_id).write("metadata", meta.model_dump())


class _Sync:
    def __init__(
        self,
        repo: Repository,
        options: SyncOptions,
        reporter: SyncReporter,
        *,
        process: ProcessFn,
        resolve: ResolveFn,
        collect: CollectFn,
        cache_metadata: bool,
    ):
        self.repo, self.opts, self.rep = repo, options, reporter
        self.process, self.resolve, self.collect = process, resolve, collect
        self.on_metadata = _write_metadata_cache if cache_metadata else None
        self.report = SyncReport()
        # 영상 uuid → 그 영상을 기다리는 예약 id들 (processing 상태로 바꾼 것만)
        self.waiting: dict[str, list[str]] = {}
        self.processing: set[str] = set()  # 이 실행이 processing으로 바꾼, 아직 끝나지 않은 예약

    # ── 예약 상태 도우미 (dry-run에서는 아무것도 쓰지 않는다) ──
    def _mark(self, request: QueueItem, status: str, *, video_id=None, error=None) -> None:
        if self.opts.dry_run:
            return
        self.repo.update_share_request(request.id, status, video_id=video_id, error=error)
        if status == "processing":
            self.processing.add(request.id)
        else:
            self.processing.discard(request.id)

    def _warn(self, message: str) -> None:
        self.report.warnings.append(message)
        self.rep.warn(message)

    # ── (a) 대기열 ──
    def handle_requests(self) -> None:
        # processing은 중단된 이전 실행의 흔적 (sync는 잠금으로 단일 실행이므로 이어서 처리한다)
        requests = self.repo.list_share_requests(["pending", "processing"], oldest_first=True)
        if requests:
            self.rep.info(f"대기열 예약 {len(requests)}건 처리")
        for req in requests:
            self._mark(req, "processing")
            if req.kind == "subscribe":
                self._handle_subscribe(req)
            else:
                self._handle_summarize(req)

    def _handle_subscribe(self, req: QueueItem) -> None:
        parsed = parse_youtube_url(req.url)
        try:
            if parsed is None:
                raise ChannelResolveError("URL을 해석할 수 없습니다")
            resolved = self.resolve(parsed)
        except ChannelResolveError as e:
            self._fail_request(req, f"채널 확인 실패: {e}")
            return
        label = f"{resolved.title} ({resolved.handle or resolved.youtube_channel_id})"
        if self.opts.dry_run:
            existing = self.repo.find_channel_by_youtube_id(resolved.youtube_channel_id)
            self.report.plan.append(
                PlanItem("subscribe", "share", label, "이미 구독 중" if existing else "구독 등록")
            )
            if not existing:  # 첫 구독의 백필 결과를 미리 보여준다 (기록하지 않음)
                transient = ChannelRow(
                    id="dry-run",
                    youtube_channel_id=resolved.youtube_channel_id,
                    title=resolved.title,
                )
                self._collect(transient)
            return
        self.repo.upsert_channel(
            youtube_channel_id=resolved.youtube_channel_id,
            title=resolved.title,
            handle=resolved.handle,
            thumbnail_url=resolved.thumbnail_url,
        )
        self._mark(req, "done")
        self.report.subscribed.append(label)
        self.rep.info(f"채널 구독 등록: {label}")

    def _handle_summarize(self, req: QueueItem) -> None:
        vid = req.youtube_video_id
        if not vid:
            self._fail_request(req, "영상 ID가 없는 요약 예약입니다")
            return
        existing = self.repo.get_video_by_youtube_id(vid)
        if existing and existing.status == "done" and self.repo.get_summary_by_youtube_id(vid):
            self._mark(req, "done", video_id=existing.id)
            self.rep.info(f"이미 요약됨: {existing.title}")
            return
        if existing and existing.status in IN_FLIGHT_STATUSES:
            self._mark(req, "pending")
            self._warn(f"{existing.title}: 다른 처리가 진행 중이라 이번에는 건너뜁니다")
            return

        title = (existing.title if existing else None) or req.title or vid
        if self.opts.dry_run:
            if existing and existing.status == "pending":
                return  # 이미 대기 중 영상으로 계획에 포함됨
            self.report.plan.append(PlanItem("video", "share", title, "예약된 영상"))
            return
        if existing is None:
            video_id = self.repo.upsert_video(
                youtube_video_id=vid,
                title=title,
                source="share",
                thumbnail_url=req.thumbnail_url,
            )
        else:
            video_id = existing.id
            if existing.status in ("skipped", "failed", "pending"):
                # 공유한 영상은 필터 없이, 공유 우선순위로 처리한다
                self.repo.requeue_video(video_id, source="share")
        self.waiting.setdefault(video_id, []).append(req.id)

    def _fail_request(self, req: QueueItem, error: str) -> None:
        self._mark(req, "failed", error=error[:500])
        self.report.requests_failed += 1
        self._warn(f"예약 실패 ({req.url}): {error}")

    def _finish_requests(self, video_id: str, status: str, *, error: str | None = None) -> None:
        for request_id in self.waiting.pop(video_id, []):
            self.repo.update_share_request(
                request_id,
                status,
                video_id=video_id if status == "done" else None,
                error=error,
            )
            self.processing.discard(request_id)

    # ── (b) RSS ──
    def _collect(self, channel: ChannelRow) -> None:
        try:
            result = self.collect(
                self.repo, channel, dry_run=self.opts.dry_run, on_metadata=self.on_metadata
            )
        except (RssError, OSError) as e:
            self._warn(f"{channel.display_title}: RSS 확인 실패 — {e}")
            return
        for warning in result.warnings:
            self._warn(warning)
        self.report.rss_new += len(result.new_pending)
        self.report.rss_skipped += len(result.skipped)
        for entry in result.new_pending:
            note = "첫 구독: 최신 1편" if result.is_initial else "새 영상"
            self.report.plan.append(
                PlanItem("video", "rss", f"{channel.display_title} · {entry.title}", note)
            )
        for entry, reason in result.deferred:
            self.rep.info(f"보류: {entry.title} — {reason}")

    def collect_rss(self) -> None:
        channels = self.repo.list_channels(active_only=True)
        if channels:
            self.rep.info(f"구독 채널 {len(channels)}개 RSS 확인")
        for channel in channels:
            self._collect(channel)

    # ── (c) 요약 ──
    def summarize_pending(self) -> None:
        pending = self.repo.list_pending_videos()
        limit = self.opts.limit
        if self.opts.dry_run:
            self._plan_pending(pending)
            return
        total = min(len(pending), limit) if limit else len(pending)
        attempted = 0
        for video in pending:
            if limit and attempted >= limit:
                break
            index = attempted + 1
            self.rep.video_start(index, total, video.title)
            try:
                result = self.process(
                    video.youtube_video_id,
                    video.source,
                    repo=self.repo,
                    on_progress=self.rep.video_progress,
                    enrich=self.opts.enrich,
                )
            except UsageLimitError as e:
                self.report.usage_limited = True
                self.report.usage_limit_message = str(e)
                return  # 영상은 process_video가 pending으로 되돌렸고, 예약은 finally에서 복구
            except LiveNotReadyError as e:
                outcome = VideoOutcome(video.youtube_video_id, video.title, "deferred", str(e))
                self.report.outcomes.append(outcome)
                self.rep.video_end(index, total, outcome)
                self._release_to_pending(video.id)
                continue
            except PipelineError as e:
                self._record_failure(
                    index, total, video.youtube_video_id, video.title, video.id, str(e)
                )
                attempted += 1
                continue
            except KeyboardInterrupt:
                self.repo.update_video_status(video.id, "pending")
                raise
            except Exception as e:  # 영상 하나의 예기치 못한 오류가 배치를 멈추지 않게
                logger.exception("영상 처리 중 예기치 못한 오류")
                self._record_failure(
                    index, total, video.youtube_video_id, video.title, video.id,
                    f"{type(e).__name__}: {e}",
                )  # fmt: skip
                attempted += 1
                continue

            attempted += 1
            outcome = VideoOutcome(
                video.youtube_video_id,
                result.video.title,
                "done",
                result.enrich_note or "",
                result.processing_sec,
                result.enriched,
            )
            self.report.outcomes.append(outcome)
            self._finish_requests(video.id, "done")
            self.rep.video_end(index, total, outcome)
            if result.usage_limited:  # 1차 요약은 저장됨, 보충만 못 했다 → 배치 중단
                self.report.usage_limited = True
                self.report.usage_limit_message = result.enrich_note or ""
                return

    def _record_failure(
        self, index: int, total: int, youtube_video_id: str, title: str, video_id: str, error: str
    ) -> None:
        outcome = VideoOutcome(youtube_video_id, title, "failed", error)
        self.report.outcomes.append(outcome)
        self._finish_requests(video_id, "failed", error=error[:500])
        self.rep.video_end(index, total, outcome)

    def _release_to_pending(self, video_id: str) -> None:
        """보류(라이브 예정 등): 예약은 pending으로 돌려 다음 sync에서 다시 시도한다."""
        for request_id in self.waiting.pop(video_id, []):
            self.repo.update_share_request(request_id, "pending")
            self.processing.discard(request_id)

    def _plan_pending(self, pending) -> None:
        existing = [
            PlanItem("video", v.source, v.title, "대기 중" if v.source != "rss" else "대기 중(RSS)")
            for v in pending
        ]
        self.report.plan = existing + self.report.plan
        if self.opts.limit:
            self.rep.info(f"--limit {self.opts.limit}: 앞의 {self.opts.limit}편만 처리됩니다")

    # ── 실행 ──
    def run(self) -> SyncReport:
        try:
            self.handle_requests()
            self.collect_rss()
            self.summarize_pending()
        finally:
            # 한도·중단·오류로 끝나지 않은 예약은 processing으로 남기지 않고 pending으로 되돌린다
            for request_id in list(self.processing):
                self.repo.update_share_request(request_id, "pending")
            self.processing.clear()
        if not self.opts.dry_run:
            self.report.remaining_videos = len(self.repo.list_pending_videos())
            self.report.remaining_requests = self.repo.count_share_requests("pending")
        return self.report


def run_sync(
    repo: Repository,
    options: SyncOptions | None = None,
    reporter: SyncReporter | None = None,
    *,
    process: ProcessFn = process_video,
    resolve: ResolveFn = resolve_channel,
    collect: CollectFn = collect_channel,
    cache_metadata: bool = True,
) -> SyncReport:
    """sync 1회 실행. 의존 함수는 테스트에서 가짜로 바꿀 수 있다."""
    return _Sync(
        repo,
        options or SyncOptions(),
        reporter or SyncReporter(),
        process=process,
        resolve=resolve,
        collect=collect,
        cache_metadata=cache_metadata,
    ).run()
