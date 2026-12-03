"""요약 오케스트레이션: 단일 호출 또는 (긴 자막) 구간 노트 → 통합 요약."""

from collections.abc import Callable
from dataclasses import dataclass

from ytsum.summarize.chunking import needs_split, split_transcript
from ytsum.summarize.claude import run_claude, run_structured
from ytsum.summarize.models import (
    GapReason,
    SummaryGap,
    SummaryResult,
    summary_json_schema,
)
from ytsum.summarize.prompts import load_prompt
from ytsum.youtube.metadata import VideoMetadata

NO_TRANSCRIPT_MAX_CONFIDENCE = 0.3
ProgressFn = Callable[[str], None]


@dataclass
class SummaryOutput:
    result: SummaryResult
    model: str | None
    chunk_count: int = 1


def format_duration(seconds: int | None) -> str:
    if not seconds:
        return "알 수 없음"
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}시간 {m}분" if h else f"{m}분 {s}초"


def build_metadata_block(meta: VideoMetadata) -> str:
    published = meta.published_at[:10] if meta.published_at else "알 수 없음"
    return "\n".join(
        [
            "## 영상 정보",
            f"- 제목: {meta.title}",
            f"- 채널: {meta.channel_title or '알 수 없음'}",
            f"- 길이: {format_duration(meta.duration_sec)}",
            f"- 업로드일: {published}",
            f"- 라이브 다시보기: {'예' if meta.is_live_archive else '아니오'}",
            "",
            "## 설명란",
            meta.description.strip() or "(없음)",
        ]
    )


def build_user_message(meta: VideoMetadata, transcript_text: str | None) -> str:
    parts = [build_metadata_block(meta), ""]
    if transcript_text:
        parts += ["## 자막", transcript_text]
    else:
        parts += ["## 자막", "(자막 없음 — 제목과 설명란만으로 요약하세요)"]
    return "\n".join(parts)


def _call_structured(user_message: str, system_prompt: str, model: str | None):
    return run_structured(
        user_message,
        system_prompt=system_prompt,
        schema_model=SummaryResult,
        json_schema=summary_json_schema(),
        model=model,
    )


def _summarize_in_chunks(
    meta: VideoMetadata, transcript_text: str, model: str | None, progress: ProgressFn | None
) -> SummaryOutput:
    chunks = split_transcript(
        transcript_text, duration_sec=meta.duration_sec, description=meta.description
    )
    header = build_metadata_block(meta)
    notes: list[str] = []
    for chunk in chunks:
        if progress:
            progress(f"구간 노트 작성 {chunk.index + 1}/{len(chunks)}")
        label = f" ({chunk.title})" if chunk.title else ""
        message = f"{header}\n\n## 자막 구간 {chunk.index + 1}/{len(chunks)}{label}\n\n{chunk.text}"
        resp = run_claude(message, system_prompt=load_prompt("chunk"), model=model)
        notes.append(f"### 구간 {chunk.index + 1}{label}\n\n{resp.result.strip()}")

    if progress:
        progress("구간 노트 통합 중")
    merged = f"{header}\n\n## 구간별 노트\n\n" + "\n\n".join(notes)
    system_prompt = f"{load_prompt('summarize')}\n\n{load_prompt('merge')}"
    result, resp = _call_structured(merged, system_prompt, model)
    return SummaryOutput(result, resp.model, chunk_count=len(chunks))


def summarize_video(
    meta: VideoMetadata,
    transcript_text: str | None,
    *,
    model: str | None = None,
    progress: ProgressFn | None = None,
) -> SummaryOutput:
    """영상 1편을 요약한다. 자막이 없으면(None) 제목+설명만으로 낮은 confidence 요약을 만든다."""
    if transcript_text and needs_split(transcript_text):
        return _summarize_in_chunks(meta, transcript_text, model, progress)

    message = build_user_message(meta, transcript_text)
    result, resp = _call_structured(message, load_prompt("summarize"), model)
    output = SummaryOutput(result, resp.model)

    if not transcript_text:
        # 모델 출력과 무관하게 코드에서도 보장한다
        result.confidence = min(result.confidence, NO_TRANSCRIPT_MAX_CONFIDENCE)
        if not any(g.reason == GapReason.missing_context for g in result.gaps):
            result.gaps.append(
                SummaryGap(
                    reason=GapReason.missing_context,
                    detail="자막을 가져오지 못해 제목과 설명란만으로 요약했습니다.",
                )
            )
    return output
