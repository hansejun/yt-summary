"""Repository와 파이프라인 테스트 (외부 호출은 모두 가짜)."""

import pytest

from ytsum import pipeline
from ytsum.cache import VideoCache
from ytsum.summarize.claude import ClaudeError, UsageLimitError
from ytsum.summarize.enrich import Enrichment
from ytsum.summarize.models import SummaryResult
from ytsum.summarize.service import SummaryOutput
from ytsum.transcript import Transcript, TranscriptUnavailable
from ytsum.youtube.metadata import VideoMetadata

VID = "abcdefghijk"
RESULT = SummaryResult.model_validate(
    {
        "tldr": "요약",
        "key_points": ["a"],
        "sections": [{"title": "t", "body": "본문"}],
        "keywords": ["k"],
        "content_type": "talk",
        "gaps": [],
        "confidence": 0.9,
    }
)
META = VideoMetadata(
    video_id=VID, title="제목", channel_id="UCx", channel_title="채널", duration_sec=60
)


@pytest.fixture(autouse=True)
def isolated_cache(tmp_path, monkeypatch):
    monkeypatch.setattr(
        pipeline, "VideoCache", lambda vid: VideoCache(vid, root=tmp_path / "cache")
    )


def test_영상_upsert는_같은_id를_돌려준다(repo):
    a = repo.upsert_video(youtube_video_id=VID, title="A", source="cli")
    b = repo.upsert_video(youtube_video_id=VID, title="B", source="share", duration_sec=5)
    assert a == b
    row = repo.get_video_by_youtube_id(VID)
    assert row.title == "B" and row.source == "cli" and row.duration_sec == 5


def test_요약_저장과_조회(repo):
    vid = repo.upsert_video(youtube_video_id=VID, title="제목", source="cli")
    repo.save_transcript(vid, "ko", "caption_auto", "텍스트")
    repo.save_summary(vid, RESULT, model="m", processing_sec=3)
    rec = repo.get_summary_by_youtube_id(VID)
    assert rec.sections == [{"title": "t", "body": "본문", "enriched": False}]
    assert rec.model == "m" and rec.processing_sec == 3 and rec.is_bookmarked is False
    # 재저장해도 북마크는 유지
    repo.conn.execute("UPDATE summaries SET is_bookmarked = true")
    repo.save_summary(vid, RESULT, model="m2", processing_sec=4)
    rec = repo.get_summary_by_youtube_id(VID)
    assert rec.is_bookmarked is True and rec.model == "m2"


def test_채널_조회(repo):
    assert repo.find_channel_by_youtube_id("UCx") is None
    repo.conn.execute("INSERT INTO channels (youtube_channel_id, title) VALUES ('UCx','채널')")
    assert repo.find_channel_by_youtube_id("UCx").title == "채널"


@pytest.fixture
def patched(monkeypatch):
    state = {"summ": 0, "meta": 0, "tr": 0}

    def fake_meta(vid):
        state["meta"] += 1
        return META

    def fake_tr(vid):
        state["tr"] += 1
        return Transcript(text="자막", language="en", method="caption_manual")

    def fake_summ(meta, text, **kw):
        state["summ"] += 1
        return SummaryOutput(RESULT.model_copy(deep=True), "claude-test")

    monkeypatch.setattr(pipeline, "fetch_metadata", fake_meta)
    monkeypatch.setattr(pipeline, "get_transcript", fake_tr)
    monkeypatch.setattr(pipeline, "summarize_video", fake_summ)
    # 단위 테스트에서 실제 claude(웹 조사)가 호출되지 않도록 항상 막는다
    monkeypatch.setattr(pipeline, "enrich_summary", lambda *a, **k: None)
    return state


def test_정상_흐름과_상태_전이(repo, patched):
    events = []
    res = pipeline.process_video(VID, "cli", repo=repo, on_progress=events.append)
    assert not res.reused and res.transcript_method == "caption_manual"
    assert repo.get_video_by_youtube_id(VID).status == "done"
    assert [(e.stage, e.state) for e in events if e.state != "start"] == [
        ("metadata", "done"),
        ("transcript", "done"),
        ("summarize", "done"),
        ("enrich", "skip"),
        ("save", "done"),
    ]
    assert repo.get_summary_by_youtube_id(VID).model == "claude-test"


def test_이미_done이면_재처리하지_않고_force면_캐시_무시(repo, patched):
    pipeline.process_video(VID, repo=repo)
    again = pipeline.process_video(VID, repo=repo)
    assert again.reused and patched["summ"] == 1
    pipeline.process_video(VID, repo=repo, force=True)
    assert patched["summ"] == 2 and patched["tr"] == 2


def test_요약_실패후_재시도는_자막_캐시를_재사용(repo, patched, monkeypatch):
    def fail(*a, **k):
        raise pipeline.ClaudeError("boom")

    monkeypatch.setattr(pipeline, "summarize_video", fail)
    with pytest.raises(pipeline.PipelineError):
        pipeline.process_video(VID, repo=repo)
    row = repo.get_video_by_youtube_id(VID)
    assert row.status == "failed" and "boom" in row.error
    monkeypatch.setattr(pipeline, "summarize_video", lambda m, t, **k: SummaryOutput(RESULT, "m"))
    pipeline.process_video(VID, repo=repo)
    assert patched["tr"] == 1  # 자막은 다시 받지 않음
    assert repo.get_video_by_youtube_id(VID).status == "done"


def test_자막이_정말_없으면_제목_설명만으로_요약(repo, patched, monkeypatch):
    def none(vid):
        raise TranscriptUnavailable({"library": "없음"}, no_captions=True)

    seen = {}

    def fake_summ(meta, text, **kw):
        seen["text"] = text
        return SummaryOutput(RESULT, "m")

    monkeypatch.setattr(pipeline, "get_transcript", none)
    monkeypatch.setattr(pipeline, "summarize_video", fake_summ)
    res = pipeline.process_video(VID, repo=repo)
    assert seen["text"] is None and res.transcript_method is None


def test_일시적_자막_실패는_failed(repo, patched, monkeypatch):
    def blocked(vid):
        raise TranscriptUnavailable({"library": "차단", "aside": "연결 안 됨"})

    monkeypatch.setattr(pipeline, "get_transcript", blocked)
    with pytest.raises(pipeline.PipelineError, match="연결 안 됨"):
        pipeline.process_video(VID, repo=repo)
    assert repo.get_video_by_youtube_id(VID).status == "failed"


def test_사용량_한도는_pending으로_되돌리고_전파(repo, patched, monkeypatch):
    def limit(*a, **k):
        raise UsageLimitError("limit")

    monkeypatch.setattr(pipeline, "summarize_video", limit)
    with pytest.raises(UsageLimitError):
        pipeline.process_video(VID, repo=repo)
    assert repo.get_video_by_youtube_id(VID).status == "pending"


# ───────────────────────── 보충(enrich) 연동 ─────────────────────────

ENRICHMENT = Enrichment(
    tldr="보강된 요약",
    key_points=["a"],
    sections=[{"title": "t", "body": "보강 본문", "enriched": True}],
    keywords=["k"],
    sources=[{"title": "문서", "url": "https://example.com/doc"}],
    confidence=0.95,
    changed_sections=1,
)


@pytest.fixture
def enrich_calls(patched, monkeypatch):
    """gaps 있는 요약을 돌려주고 enrich_summary 호출을 기록한다."""
    calls = []
    data = RESULT.model_dump(mode="json")
    data["gaps"] = [{"reason": "visual_only", "detail": "화면"}]
    gappy = SummaryResult.model_validate(data)
    monkeypatch.setattr(
        pipeline,
        "summarize_video",
        lambda m, t, **k: SummaryOutput(gappy.model_copy(deep=True), "m"),
    )

    def fake_enrich(meta, base, reasons, **kw):
        calls.append(reasons)
        return ENRICHMENT

    monkeypatch.setattr(pipeline, "enrich_summary", fake_enrich)
    return calls


def test_gaps가_있으면_보충해서_저장하고_enriching을_거친다(repo, enrich_calls, monkeypatch):
    seen_status = []

    def spy(meta, base, reasons, **kw):
        seen_status.append(repo.get_video_by_youtube_id(VID).status)
        return ENRICHMENT

    monkeypatch.setattr(pipeline, "enrich_summary", spy)
    events = []
    res = pipeline.process_video(VID, repo=repo, on_progress=events.append)
    assert seen_status == ["enriching"]
    assert res.enriched and res.summary.enriched and res.summary.tldr == "보강된 요약"
    assert res.summary.sources == [{"title": "문서", "url": "https://example.com/doc"}]
    assert res.summary.sections[0]["enriched"] is True and res.summary.confidence == 0.95
    assert repo.get_video_by_youtube_id(VID).status == "done"
    assert ("enrich", "done") in [(e.stage, e.state) for e in events]


def test_no_enrich면_보충하지_않는다(repo, enrich_calls):
    res = pipeline.process_video(VID, repo=repo, enrich=False)
    assert enrich_calls == [] and not res.enriched and not res.summary.enriched


def test_gaps도_짧은_자막도_낮은_신뢰도도_없으면_보충하지_않는다(repo, patched, monkeypatch):
    called = []
    monkeypatch.setattr(pipeline, "enrich_summary", lambda *a, **k: called.append(1))
    monkeypatch.setattr(
        pipeline,
        "get_transcript",
        lambda v: Transcript(text="가" * 500, language="ko", method="aside"),
    )
    pipeline.process_video(VID, repo=repo)  # META: 60초 → 150자/분 기준 충분
    assert called == []


def test_보충이_실패해도_영상은_done이고_1차_요약을_유지(repo, enrich_calls, monkeypatch):
    def boom(*a, **k):
        raise ClaudeError("웹 조사 실패")

    monkeypatch.setattr(pipeline, "enrich_summary", boom)
    res = pipeline.process_video(VID, repo=repo)
    assert not res.enriched and "웹 조사 실패" in res.enrich_note and not res.usage_limited
    row = repo.get_video_by_youtube_id(VID)
    assert row.status == "done" and row.error is None
    s = repo.get_summary_by_youtube_id(VID)
    assert s.tldr == "요약" and not s.enriched


def test_보충_중_사용량_한도면_1차_요약은_남기고_알린다(repo, enrich_calls, monkeypatch):
    def limit(*a, **k):
        raise UsageLimitError("limit")

    monkeypatch.setattr(pipeline, "enrich_summary", limit)
    res = pipeline.process_video(VID, repo=repo)  # 예외로 전파하지 않는다
    assert res.usage_limited and not res.enriched
    assert repo.get_video_by_youtube_id(VID).status == "done"
    assert repo.get_summary_by_youtube_id(VID).tldr == "요약"


def test_보충할_근거가_없으면_그대로_done(repo, enrich_calls, monkeypatch):
    monkeypatch.setattr(pipeline, "enrich_summary", lambda *a, **k: None)
    res = pipeline.process_video(VID, repo=repo)
    assert not res.enriched and res.enrich_note is None
    assert repo.get_video_by_youtube_id(VID).status == "done"


def test_라이브_예정은_실패가_아니라_pending(repo, patched, monkeypatch):
    from ytsum.youtube.metadata import LiveNotReadyError

    def upcoming(vid):
        raise LiveNotReadyError("라이브 진행 중")

    repo.upsert_video(youtube_video_id=VID, title="예정", source="share")
    monkeypatch.setattr(pipeline, "fetch_metadata", upcoming)
    with pytest.raises(LiveNotReadyError):
        pipeline.process_video(VID, repo=repo)
    row = repo.get_video_by_youtube_id(VID)
    assert row.status == "pending" and "라이브" in row.error


def test_자막이_아직_없는_라이브_다시보기는_pending(repo, patched, monkeypatch):
    from ytsum.transcript import TranscriptUnavailable
    from ytsum.youtube.metadata import LiveNotReadyError

    def not_ready(vid):
        raise TranscriptUnavailable({"aside": "처리 중"}, not_ready=True)

    repo.upsert_video(youtube_video_id=VID, title="라이브", source="share")
    monkeypatch.setattr(pipeline, "get_transcript", not_ready)
    with pytest.raises(LiveNotReadyError):
        pipeline.process_video(VID, repo=repo, force=True)
    row = repo.get_video_by_youtube_id(VID)
    assert row.status == "pending" and "자막이 아직" in row.error
