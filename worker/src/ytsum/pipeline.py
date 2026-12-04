"""영상 1편 처리 파이프라인. UI에 의존하지 않으며(진행 콜백만 받음) L2 배치에서도 그대로 호출한다."""

import logging
import time
from collections.abc import Callable
from contextlib import closing
from dataclasses import dataclass
from typing import Literal

from ytsum.cache import VideoCache
from ytsum.config import get_settings
from ytsum.db.postgres import connect
from ytsum.db.repository import PostgresRepository, Repository, SummaryRecord, VideoRow
from ytsum.summarize.claude import ClaudeError, UsageLimitError
from ytsum.summarize.enrich import enrich_summary, needs_enrichment
from ytsum.summarize.models import SummaryResult
from ytsum.summarize.service import summarize_video
from ytsum.transcript import Transcript, TranscriptUnavailable, get_transcript
from ytsum.youtube.metadata import (
    LiveNotReadyError,
    MetadataError,
    VideoMetadata,
    fetch_metadata,
)

logger = logging.getLogger(__name__)

Stage = Literal["metadata", "transcript", "summarize", "enrich", "save"]
State = Literal["start", "done", "skip"]


@dataclass(frozen=True)
class ProgressEvent:
    stage: Stage
    state: State
    detail: str = ""


ProgressCallback = Callable[[ProgressEvent], None]


class PipelineError(Exception):
    """처리 실패 (사용자에게 보여줄 메시지를 담는다). 한도 초과는 UsageLimitError를 그대로 전파한다."""


@dataclass
class ProcessResult:
    video: VideoRow
    summary: SummaryRecord
    reused: bool  # 이미 done이라 기존 요약을 그대로 보여준 경우
    transcript_method: str | None = None
    processing_sec: int | None = None
    enriched: bool = False  # 보충이 실제로 반영됐는가
    enrich_note: str | None = None  # 보충을 건너뛰었거나 실패한 사유 (경고 표시용)
    usage_limited: bool = False  # 보충 중 사용량 한도 → 1차 요약은 저장됨, 배치는 멈춰야 함


def _load_metadata(cache: VideoCache, youtube_video_id: str, force: bool) -> VideoMetadata:
    if not force:
        cached = cache.read("metadata")
        if cached:
            return VideoMetadata.model_validate(cached)
    meta = fetch_metadata(youtube_video_id)
    cache.write("metadata", meta.model_dump())
    return meta


def _load_transcript(
    cache: VideoCache, youtube_video_id: str, force: bool
) -> tuple[Transcript | None, bool]:
    """(자막, 캐시 사용 여부). 자막이 확실히 없으면 (None, False). 일시 실패는 TranscriptUnavailable."""
    if not force:
        cached = cache.read("transcript")
        if cached:
            return Transcript.model_validate(cached), True
    try:
        transcript = get_transcript(youtube_video_id)
    except TranscriptUnavailable as e:
        if e.not_ready:
            # 라이브 다시보기 처리 중 — 실패가 아니라 보류 (다음 sync에서 다시 시도)
            raise LiveNotReadyError(f"자막이 아직 만들어지지 않았습니다 ({e})") from e
        if e.no_captions:
            return None, False
        raise
    cache.write("transcript", transcript.model_dump())
    return transcript, False


def process_video(
    youtube_video_id: str,
    source: str = "cli",
    force: bool = False,
    *,
    repo: Repository | None = None,
    on_progress: ProgressCallback | None = None,
    enrich: bool = True,
) -> ProcessResult:
    """메타데이터 → 자막 → 요약 → (보충) → 저장. 상태는 PLAN §6.6 순서로 전이한다.

    - 이미 done이고 force가 아니면 기존 요약을 그대로 반환한다.
    - 실패하면 status=failed + error를 기록하고 PipelineError를 던진다.
    - 사용량 한도면 status를 pending으로 되돌리고 UsageLimitError를 그대로 던진다 (배치가 멈출 수 있게).
    - 라이브 진행 중/예정이면 status를 pending으로 두고 LiveNotReadyError를 던진다 (실패가 아님).
    - 보충(enrich)은 1차 요약을 먼저 저장한 뒤 실행한다. 보충 실패는 영상을 실패시키지 않고(경고만),
      보충 중 사용량 한도면 1차 요약을 유지한 채 done으로 마치고 usage_limited=True로 알린다.
    """
    emit = on_progress or (lambda _e: None)
    settings = get_settings()

    if repo is None:
        conn = connect()
        with closing(conn):
            return process_video(
                youtube_video_id,
                source,
                force,
                repo=PostgresRepository(conn),
                on_progress=emit,
                enrich=enrich,
            )

    existing = repo.get_video_by_youtube_id(youtube_video_id)
    if existing and existing.status == "done" and not force:
        summary = repo.get_summary_by_youtube_id(youtube_video_id)
        if summary:
            return ProcessResult(video=existing, summary=summary, reused=True)

    cache = VideoCache(youtube_video_id)
    video_db_id: str | None = existing.id if existing else None

    try:
        emit(ProgressEvent("metadata", "start"))
        meta = _load_metadata(cache, youtube_video_id, force)
        channel = repo.find_channel_by_youtube_id(meta.channel_id) if meta.channel_id else None
        video_db_id = repo.upsert_video(
            youtube_video_id=youtube_video_id,
            title=meta.title,
            source=source,
            description=meta.description,
            published_at=meta.published_at,
            duration_sec=meta.duration_sec,
            thumbnail_url=meta.thumbnail_url,
            is_live_archive=meta.is_live_archive,
            channel_id=channel.id if channel else None,
            channel_title=meta.channel_title,
        )
        emit(ProgressEvent("metadata", "done", meta.title))

        started = time.monotonic()
        repo.update_video_status(video_db_id, "fetching_transcript")
        emit(ProgressEvent("transcript", "start"))
        transcript, from_cache = _load_transcript(cache, youtube_video_id, force)
        if transcript:
            repo.save_transcript(
                video_db_id, transcript.language, transcript.method, transcript.text
            )
            where = "캐시" if from_cache else transcript.method
            emit(ProgressEvent("transcript", "done", f"{where}, {len(transcript.text):,}자"))
        else:
            emit(ProgressEvent("transcript", "skip", "자막 없음 — 제목·설명란만으로 요약"))

        repo.update_video_status(video_db_id, "summarizing")
        emit(ProgressEvent("summarize", "start"))
        output = summarize_video(
            meta,
            transcript.text if transcript else None,
            model=settings.claude_model,
            progress=lambda msg: emit(ProgressEvent("summarize", "start", msg)),
        )
        emit(ProgressEvent("summarize", "done", output.model or settings.claude_model))

        emit(ProgressEvent("save", "start"))
        processing_sec = round(time.monotonic() - started)
        model_name = output.model or settings.claude_model
        repo.save_summary(
            video_db_id, output.result, model=model_name, processing_sec=processing_sec
        )
        _write_summary_cache(cache, output.result, model_name, processing_sec)

        enriched, enrich_note, usage_limited = False, None, False
        if enrich:
            reasons = needs_enrichment(
                output.result,
                transcript_chars=len(transcript.text) if transcript else None,
                duration_sec=meta.duration_sec,
            )
            if reasons:
                repo.update_video_status(video_db_id, "enriching")
                emit(ProgressEvent("enrich", "start", ", ".join(reasons)))
                try:
                    enrichment = enrich_summary(
                        meta, output.result, reasons, model=settings.claude_model
                    )
                except UsageLimitError as e:
                    usage_limited = True
                    enrich_note = f"사용량 한도로 보충 생략 (1차 요약은 저장됨): {e}"
                    logger.warning("%s: %s", youtube_video_id, enrich_note)
                    emit(ProgressEvent("enrich", "skip", "사용량 한도"))
                except Exception as e:  # noqa: BLE001 - 보충 실패는 영상 실패가 아니다 — 1차 요약 유지
                    enrich_note = f"보충 실패 (1차 요약 유지): {e}"[:300]
                    logger.warning("%s: %s", youtube_video_id, enrich_note)
                    emit(ProgressEvent("enrich", "skip", "실패 — 1차 요약 유지"))
                else:
                    if enrichment:
                        repo.save_enrichment(
                            video_db_id,
                            tldr=enrichment.tldr,
                            key_points=enrichment.key_points,
                            sections=enrichment.sections,
                            keywords=enrichment.keywords,
                            sources=enrichment.sources,
                            confidence=enrichment.confidence,
                        )
                        cache.write(
                            "enrichment",
                            {
                                "model": enrichment.model,
                                "reasons": reasons,
                                **_enrichment_dump(enrichment),
                            },
                        )
                        enriched = True
                        emit(
                            ProgressEvent(
                                "enrich",
                                "done",
                                f"{enrichment.changed_sections}개 섹션, 출처 {len(enrichment.sources)}건",
                            )
                        )
                    else:
                        emit(ProgressEvent("enrich", "skip", "보충할 근거를 찾지 못함"))
            else:
                emit(ProgressEvent("enrich", "skip", "필요 없음"))
        else:
            emit(ProgressEvent("enrich", "skip", "--no-enrich"))

        repo.update_video_status(video_db_id, "done")
        emit(ProgressEvent("save", "done"))
    except UsageLimitError as e:
        if video_db_id:
            repo.update_video_status(video_db_id, "pending", f"사용량 한도: {e}")
        raise
    except LiveNotReadyError as e:
        if video_db_id:
            repo.update_video_status(video_db_id, "pending", str(e)[:500])
        raise
    except (MetadataError, TranscriptUnavailable, ClaudeError) as e:
        if video_db_id:
            repo.update_video_status(video_db_id, "failed", str(e)[:500])
        raise PipelineError(str(e)) from e
    except Exception as e:  # 예상 밖 오류도 failed로 남겨 retry 대상이 되게 한다
        if video_db_id:
            repo.update_video_status(video_db_id, "failed", f"{type(e).__name__}: {e}"[:500])
        raise

    video = repo.get_video_by_youtube_id(youtube_video_id)
    summary = repo.get_summary_by_youtube_id(youtube_video_id)
    assert video is not None and summary is not None
    return ProcessResult(
        video=video,
        summary=summary,
        reused=False,
        transcript_method=transcript.method if transcript else None,
        processing_sec=processing_sec,
        enriched=enriched,
        enrich_note=enrich_note,
        usage_limited=usage_limited,
    )


def _write_summary_cache(
    cache: VideoCache, result: SummaryResult, model: str, processing_sec: int
) -> None:
    cache.write(
        "summary",
        {
            "model": model,
            "processing_sec": processing_sec,
            "result": result.model_dump(mode="json"),
        },
    )


def _enrichment_dump(enrichment) -> dict:
    return {
        "tldr": enrichment.tldr,
        "key_points": enrichment.key_points,
        "sections": enrichment.sections,
        "keywords": enrichment.keywords,
        "sources": enrichment.sources,
        "confidence": enrichment.confidence,
    }
