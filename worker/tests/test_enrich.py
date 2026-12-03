"""보충 에이전트: 트리거·검증·claude 호출 인자 (claude는 가짜)."""

import pytest

from ytsum.summarize import enrich
from ytsum.summarize.claude import ClaudeResponse
from ytsum.summarize.enrich import EnrichValidationError, needs_enrichment, validate_enrichment
from ytsum.summarize.models import EnrichResult, SummaryResult
from ytsum.youtube.metadata import VideoMetadata


def _base(*, gaps=(), confidence=0.9, sections=None):
    return SummaryResult.model_validate(
        {
            "tldr": "이 영상은 새 라이브러리의 사용법을 설명한다.",
            "key_points": ["a", "b", "c"],
            "sections": sections or [{"title": "개요", "body": "기본"}, {"title": "설치", "body": "pip"}],
            "keywords": ["k"],
            "content_type": "tutorial",
            "gaps": list(gaps),
            "confidence": confidence,
        }
    )  # fmt: skip


GAP = {"reason": "unclear_reference", "detail": "링크 불명"}


def _enriched(base, *, bodies=None, enriched=None, sources=None, **over):
    sections = [
        {
            "title": s.title,
            "body": (bodies or {}).get(s.title, s.body),
            "enriched": (enriched or {}).get(s.title, False),
        }
        for s in base.sections
    ]
    data = {
        **base.model_dump(mode="json"),
        "sections": sections,
        "sources": [{"title": "공식 문서", "url": "https://docs.example.com/x"}]
        if sources is None
        else sources,
        **over,
    }
    return EnrichResult.model_validate(data)


# ── 트리거 ──
def test_트리거_gaps가_있으면():
    assert needs_enrichment(_base(gaps=[GAP]), transcript_chars=100_000, duration_sec=600)


def test_트리거_자막이_없거나_영상_길이에_비해_짧으면():
    ok = _base()
    assert needs_enrichment(ok, transcript_chars=None, duration_sec=600) == ["자막 없음"]
    # 10분 영상 → 1,500자 미만이면 부족
    assert needs_enrichment(ok, transcript_chars=1_499, duration_sec=600)
    assert not needs_enrichment(ok, transcript_chars=1_500, duration_sec=600)
    assert not needs_enrichment(
        ok, transcript_chars=10, duration_sec=None
    )  # 길이를 모르면 판단 안 함


def test_트리거_신뢰도가_낮으면():
    assert needs_enrichment(_base(confidence=0.59), transcript_chars=100_000, duration_sec=600)
    assert not needs_enrichment(_base(confidence=0.6), transcript_chars=100_000, duration_sec=600)


# ── 검증 ──
def test_본문이_바뀌고_출처가_있으면_보충으로_인정():
    base = _base(gaps=[GAP])
    out = validate_enrichment(
        base,
        _enriched(base, bodies={"설치": "pip install x (공식 문서 확인)"}, enriched={"설치": True},
                  confidence=0.95),
    )  # fmt: skip
    assert out.changed_sections == 1 and out.confidence == 0.95
    assert [s["enriched"] for s in out.sections] == [False, True]
    assert out.sources == [{"title": "공식 문서", "url": "https://docs.example.com/x"}]


def test_본문이_그대로면_enriched_표시를_무시하고_보충_없음():
    base = _base()
    assert validate_enrichment(base, _enriched(base, enriched={"설치": True})) is None


def test_출처가_없으면_보충_없음():
    base = _base()
    changed = _enriched(base, bodies={"설치": "바뀜"}, enriched={"설치": True}, sources=[])
    assert validate_enrichment(base, changed) is None


def test_http가_아닌_출처와_중복은_걸러낸다():
    base = _base()
    sources = [
        {"title": "a", "url": "https://x.com/1"},
        {"title": "dup", "url": "https://x.com/1"},
        {"title": "bad", "url": "javascript:alert(1)"},
    ]
    out = validate_enrichment(
        base, _enriched(base, bodies={"설치": "바뀜"}, enriched={"설치": True}, sources=sources)
    )
    assert [s["url"] for s in out.sources] == ["https://x.com/1"]


def test_섹션이_줄면_거부():
    base = _base()
    shrunk = _enriched(base, bodies={"설치": "바뀜"}, enriched={"설치": True})
    shrunk.sections.pop()
    with pytest.raises(EnrichValidationError):
        validate_enrichment(base, shrunk)


def test_tldr_key_points는_변경_폭이_크면_원본_유지():
    base = _base()
    out = validate_enrichment(
        base,
        _enriched(
            base,
            bodies={"설치": "바뀜"},
            enriched={"설치": True},
            tldr="완전히 다른 문장 zzz qqq 123",
            key_points=["1", "2", "3", "4", "5", "6", "7"],
        ),
    )
    assert out.tldr == base.tldr and out.key_points == base.key_points


def test_confidence는_보충으로_낮아지지_않는다():
    base = _base(confidence=0.7)
    out = validate_enrichment(
        base,
        _enriched(base, bodies={"설치": "바뀜"}, enriched={"설치": True}, confidence=0.4),
    )
    assert out.confidence == 0.7


# ── claude 호출 ──
def test_enrich_summary는_웹_도구와_스키마로_한_번만_호출한다(monkeypatch):
    base = _base(gaps=[GAP])
    meta = VideoMetadata(
        video_id="abcdefghijk", title="제목", description="문서: https://docs.example.com/guide.",
        duration_sec=600,
    )  # fmt: skip
    seen = {}

    def fake_run(prompt, **kw):
        seen["prompt"], seen["kw"] = prompt, kw
        res = _enriched(base, bodies={"설치": "보강됨"}, enriched={"설치": True})
        return res, ClaudeResponse(model="claude-x")

    monkeypatch.setattr(enrich, "run_structured", fake_run)
    out = enrich.enrich_summary(meta, base, ["gaps 1건"])
    assert out.model == "claude-x" and out.changed_sections == 1
    assert seen["kw"]["tools"] == "WebSearch,WebFetch" and seen["kw"]["max_attempts"] == 1
    assert "https://docs.example.com/guide" in seen["prompt"]  # 설명란 링크 (끝 마침표 제거)
    assert "링크 불명" in seen["prompt"] and "1차 요약" in seen["prompt"]
    assert seen["kw"]["json_schema"]["properties"]["sources"]


def test_enrich_프롬프트가_있다():
    from ytsum.summarize.prompts import load_prompt

    text = load_prompt("enrich")
    assert "추측" in text and "sources" in text and "enriched" in text
