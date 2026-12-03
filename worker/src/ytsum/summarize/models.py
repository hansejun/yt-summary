"""요약 결과 모델 (PLAN §6.3). --json-schema 생성과 pydantic 검증에 같이 쓴다."""

from enum import StrEnum
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_validator


class ContentType(StrEnum):
    tutorial = "tutorial"
    news = "news"
    review = "review"
    talk = "talk"
    interview = "interview"
    live = "live"
    vlog = "vlog"
    other = "other"


class GapReason(StrEnum):
    visual_only = "visual_only"
    unclear_reference = "unclear_reference"
    low_quality_transcript = "low_quality_transcript"
    missing_context = "missing_context"


class _Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class SummarySection(_Strict):
    title: str = Field(description="소주제 제목")
    body: str = Field(description="세부 내용 (마크다운: 불릿과 짧은 문단 혼합)")


class SummaryGap(_Strict):
    reason: GapReason
    detail: str = Field(description="무엇이 부족한지 구체적으로")


class SummaryResult(_Strict):
    tldr: str = Field(description="3~5문장 한눈 요약")
    key_points: list[str] = Field(description="핵심 포인트 3~7개")
    sections: list[SummarySection]
    keywords: list[str]
    content_type: ContentType
    gaps: list[SummaryGap]
    confidence: float = Field(description="0.0~1.0, 요약의 신뢰도")

    @field_validator("confidence")
    @classmethod
    def _clamp_confidence(cls, v: float) -> float:
        # 스키마에는 범위 제약을 넣지 않고(구조화 출력 호환), 여기서 보정한다
        return min(1.0, max(0.0, v))


class EnrichedSection(SummarySection):
    enriched: bool = Field(description="이 섹션을 웹 조사로 보강했으면 true")


class EnrichSource(_Strict):
    title: str = Field(description="참고한 페이지 제목")
    url: str = Field(description="참고한 페이지 URL (실제로 열어 본 것만)")


class EnrichResult(_Strict):
    """보충 에이전트 출력: SummaryResult 전체 + 섹션별 enriched 표시 + 참고 출처."""

    tldr: str = Field(description="3~5문장 한눈 요약 (최소한만 수정)")
    key_points: list[str] = Field(description="핵심 포인트 (최소한만 수정)")
    sections: list[EnrichedSection]
    keywords: list[str]
    content_type: ContentType
    gaps: list[SummaryGap] = Field(description="보충 후에도 남은 부족한 부분")
    confidence: float = Field(description="보충 후 0.0~1.0 신뢰도")
    sources: list[EnrichSource]

    @field_validator("confidence")
    @classmethod
    def _clamp_confidence(cls, v: float) -> float:
        return min(1.0, max(0.0, v))


def json_schema_for(model: type[BaseModel]) -> dict[str, Any]:
    """claude --json-schema에 넘길 스키마. 모든 객체가 additionalProperties:false + 전 필드 required."""
    schema = model.model_json_schema()
    _strip(schema)
    return schema


def summary_json_schema() -> dict[str, Any]:
    return json_schema_for(SummaryResult)


def enrich_json_schema() -> dict[str, Any]:
    return json_schema_for(EnrichResult)


def _strip(node: Any) -> None:
    """불필요한 title/default 메타를 제거해 스키마를 작게 유지한다."""
    if isinstance(node, dict):
        if "properties" in node:
            node.pop("title", None)
            node["required"] = list(node["properties"])
            node["additionalProperties"] = False
        for key in ("default",):
            node.pop(key, None)
        for value in node.values():
            _strip(value)
    elif isinstance(node, list):
        for item in node:
            _strip(item)
