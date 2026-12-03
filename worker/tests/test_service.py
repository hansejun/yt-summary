"""요약 서비스·프롬프트 테스트 (claude 호출은 가짜)."""

from ytsum.summarize import service
from ytsum.summarize.claude import ClaudeResponse
from ytsum.summarize.models import SummaryResult
from ytsum.summarize.prompts import load_prompt
from ytsum.youtube.metadata import VideoMetadata

META = VideoMetadata(video_id="abcdefghijk", title="제목", duration_sec=3700, is_live_archive=True)


def _result(confidence=0.9):
    return SummaryResult.model_validate(
        {
            "tldr": "t", "key_points": [], "sections": [], "keywords": [],
            "content_type": "live", "gaps": [], "confidence": confidence,
        }
    )  # fmt: skip


def test_프롬프트를_불러온다():
    for name in ("summarize", "chunk", "merge"):
        assert len(load_prompt(name)) > 100


def test_사용자_메시지에_메타데이터가_들어간다():
    msg = service.build_user_message(META, "자막 본문")
    assert (
        "제목" in msg and "1시간 1분" in msg and "라이브 다시보기: 예" in msg and "자막 본문" in msg
    )


def test_자막이_없으면_confidence를_낮추고_gap을_추가한다(monkeypatch):
    monkeypatch.setattr(
        service, "run_structured", lambda *a, **k: (_result(0.95), ClaudeResponse(model="m"))
    )
    out = service.summarize_video(META, None)
    assert out.result.confidence <= 0.3
    assert [g.reason.value for g in out.result.gaps] == ["missing_context"]


def test_긴_자막은_구간_노트_후_통합한다(monkeypatch):
    notes_calls = []
    monkeypatch.setattr(
        service,
        "run_claude",
        lambda msg, **k: notes_calls.append(msg) or ClaudeResponse(result="노트"),
    )
    monkeypatch.setattr(
        service, "run_structured", lambda *a, **k: (_result(), ClaudeResponse(model="m"))
    )
    text = "\n\n".join("문단 " + "가" * 900 for _ in range(500))  # 약 450k자 > 150k 토큰
    out = service.summarize_video(META, text)
    assert out.chunk_count == len(notes_calls) >= 2
