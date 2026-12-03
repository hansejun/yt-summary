"""보충 에이전트 (PLAN §6.4): 1차 요약의 gaps만 WebSearch/WebFetch로 채운다.

- needs_enrichment: 트리거 판정 (순수 함수)
- enrich_summary: claude 호출 + 결과 검증/정리 (실패는 호출자가 처리)
- 영상당 최대 1회는 파이프라인이 보장한다 (done 영상은 재처리하지 않고, --force만 다시 만든다).
"""

import difflib
import json
import re
from dataclasses import dataclass, field

from ytsum.summarize.claude import ClaudeError, run_structured
from ytsum.summarize.models import (
    EnrichResult,
    SummaryResult,
    enrich_json_schema,
)
from ytsum.summarize.prompts import load_prompt
from ytsum.summarize.service import build_metadata_block
from ytsum.youtube.metadata import VideoMetadata

ENRICH_TOOLS = "WebSearch,WebFetch"
MIN_CHARS_PER_MINUTE = 150  # 이보다 자막이 짧으면 내용을 충분히 담지 못한 것으로 본다
LOW_CONFIDENCE = 0.6
KEY_POINTS_TOLERANCE = 2  # 보충 후 핵심 포인트 개수 허용 변동폭
TLDR_MIN_SIMILARITY = 0.5  # 이보다 많이 달라지면 tldr 변경을 버린다

_URL_RE = re.compile(r"https?://[^\s<>\"')\]]+")


class EnrichValidationError(ClaudeError):
    """보충 결과가 쓸 수 없는 형태일 때 (섹션 누락 등)."""


@dataclass
class Enrichment:
    """검증·정리를 마친 보충 결과 (DB 저장 형태)."""

    tldr: str
    key_points: list[str]
    sections: list[dict]  # [{title, body, enriched}]
    keywords: list[str]
    sources: list[dict]  # [{title, url}]
    confidence: float
    remaining_gaps: int = 0
    model: str | None = None
    changed_sections: int = field(default=0)


def needs_enrichment(
    result: SummaryResult, *, transcript_chars: int | None, duration_sec: int | None
) -> list[str]:
    """보충이 필요한 이유 목록 (비어 있으면 불필요)."""
    reasons: list[str] = []
    if result.gaps:
        reasons.append(f"gaps {len(result.gaps)}건")
    if not transcript_chars:
        reasons.append("자막 없음")
    elif duration_sec and transcript_chars < MIN_CHARS_PER_MINUTE * duration_sec / 60:
        reasons.append(f"자막이 영상 길이에 비해 짧음 ({transcript_chars:,}자)")
    if result.confidence < LOW_CONFIDENCE:
        reasons.append(f"신뢰도 {result.confidence:.2f}")
    return reasons


def extract_links(text: str) -> list[str]:
    """설명란 등에서 URL을 중복 없이 순서대로 추출한다."""
    seen: dict[str, None] = {}
    for url in _URL_RE.findall(text or ""):
        seen.setdefault(url.rstrip(".,;:!?"), None)
    return list(seen)


def build_enrich_message(meta: VideoMetadata, base: SummaryResult, reasons: list[str]) -> str:
    links = extract_links(meta.description)
    parts = [
        build_metadata_block(meta),
        "",
        "## 설명란 링크",
        "\n".join(f"- {u}" for u in links) if links else "(없음)",
        "",
        "## 보충이 필요한 이유",
        "\n".join(f"- {r}" for r in reasons),
        "",
        "## 부족한 부분(gaps)",
        json.dumps([g.model_dump(mode="json") for g in base.gaps], ensure_ascii=False, indent=2)
        if base.gaps
        else "(명시된 gaps 없음 — 위 이유에 해당하는 부분 위주로 확인)",
        "",
        "## 1차 요약(JSON)",
        json.dumps(base.model_dump(mode="json"), ensure_ascii=False, indent=2),
    ]
    return "\n".join(parts)


def validate_enrichment(base: SummaryResult, enriched: EnrichResult) -> Enrichment | None:
    """보충 결과를 검증·정리한다.

    - 섹션이 1차보다 줄었으면 EnrichValidationError (내용 유실 방지).
    - 본문이 실제로 바뀐 섹션만 enriched=True로 인정한다.
    - 근거(sources)가 없거나 바뀐 섹션이 없으면 None (보충 없음, 1차 요약 유지).
    - tldr/key_points는 변경 폭이 크면 1차 값을 유지한다.
    """
    if len(enriched.sections) < len(base.sections):
        raise EnrichValidationError(
            f"보충 결과의 섹션이 줄었습니다 ({len(base.sections)} → {len(enriched.sections)})"
        )

    sources: dict[str, dict] = {}
    for s in enriched.sources:
        url = s.url.strip()
        if url.startswith(("http://", "https://")) and url not in sources:
            sources[url] = {"title": s.title.strip() or url, "url": url}

    base_bodies = {s.title: s.body for s in base.sections}
    sections: list[dict] = []
    changed = 0
    for sec in enriched.sections:
        is_changed = sec.body.strip() != base_bodies.get(sec.title, "").strip()
        flag = bool(sec.enriched) and is_changed
        changed += flag
        sections.append({"title": sec.title, "body": sec.body, "enriched": flag})

    if not changed or not sources:
        return None

    tldr = enriched.tldr
    if difflib.SequenceMatcher(None, base.tldr, tldr).ratio() < TLDR_MIN_SIMILARITY:
        tldr = base.tldr
    key_points = enriched.key_points
    if not key_points or abs(len(key_points) - len(base.key_points)) > KEY_POINTS_TOLERANCE:
        key_points = base.key_points

    return Enrichment(
        tldr=tldr,
        key_points=key_points,
        sections=sections,
        keywords=enriched.keywords or base.keywords,
        sources=list(sources.values()),
        confidence=max(enriched.confidence, base.confidence),
        remaining_gaps=len(enriched.gaps),
        changed_sections=changed,
    )


def enrich_summary(
    meta: VideoMetadata,
    base: SummaryResult,
    reasons: list[str],
    *,
    model: str | None = None,
) -> Enrichment | None:
    """보충을 1회 실행한다. 보충할 게 없거나 근거가 없으면 None.

    UsageLimitError·ClaudeError는 그대로 전파한다 (파이프라인이 구분해 처리).
    """
    result, resp = run_structured(
        build_enrich_message(meta, base, reasons),
        system_prompt=load_prompt("enrich"),
        schema_model=EnrichResult,
        json_schema=enrich_json_schema(),
        model=model,
        tools=ENRICH_TOOLS,
        max_attempts=1,  # 웹 조사는 비싸므로 검증 실패 재시도는 하지 않는다
    )
    enrichment = validate_enrichment(base, result)
    if enrichment:
        enrichment.model = resp.model
    return enrichment
