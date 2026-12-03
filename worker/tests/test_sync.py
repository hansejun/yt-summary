"""sync 배치 로직 테스트: 가짜 process/resolve, 로컬 테스트 Postgres. claude·네트워크 없음."""

import pytest

from ytsum.collect.rss import RssEntry, RssFeed, collect_channel
from ytsum.pipeline import PipelineError, ProcessResult
from ytsum.services.queue import enqueue
from ytsum.services.sync import (
    SyncBusyError,
    SyncOptions,
    SyncReporter,
    run_sync,
    sync_lock,
)
from ytsum.summarize.claude import UsageLimitError
from ytsum.youtube.channel import ChannelResolveError, ResolvedChannel
from ytsum.youtube.metadata import LiveNotReadyError, VideoMetadata

UC = "UC" + "b" * 22


class FakeProcess:
    """process_video 대체: 영상별 결과를 지정한다 (기본 성공)."""

    def __init__(self, repo, behavior=None):
        self.repo, self.behavior, self.calls = repo, behavior or {}, []

    def __call__(self, youtube_video_id, source="cli", force=False, *, repo, on_progress, enrich):
        self.calls.append((youtube_video_id, source, enrich))
        video = repo.get_video_by_youtube_id(youtube_video_id)
        action = self.behavior.get(youtube_video_id)
        if action == "limit":
            repo.update_video_status(video.id, "pending", "사용량 한도")
            raise UsageLimitError("limit")
        if action == "fail":
            repo.update_video_status(video.id, "failed", "boom")
            raise PipelineError("boom")
        if action == "live":
            raise LiveNotReadyError("라이브 예정")
        if action == "enrich-limit":
            repo.update_video_status(video.id, "done")
            return ProcessResult(video, None, False, processing_sec=1, usage_limited=True,
                                 enrich_note="한도")  # fmt: skip
        repo.update_video_status(video.id, "done")
        return ProcessResult(
            repo.get_video_by_youtube_id(youtube_video_id), None, False, processing_sec=1
        )


def resolver(parsed):
    if parsed.handle == "@bad":
        raise ChannelResolveError("없는 채널")
    return ResolvedChannel(youtube_channel_id=UC, title="채널", handle=parsed.handle or "@ch")


def _run(repo, process=None, **opts):
    process = process or FakeProcess(repo)
    report = run_sync(
        repo, SyncOptions(**opts), SyncReporter(), process=process, resolve=resolver,
        cache_metadata=False,
    )  # fmt: skip
    return report, process


def _share(repo, vid, title=None):
    return enqueue(repo, f"https://youtu.be/{vid}", "summarize", preview=lambda v: None).item


VIDS = [f"vvvvvvvvv0{i}" for i in range(1, 6)]


def test_요약_예약은_영상_생성_처리_후_done과_video_id_연결(repo):
    req = _share(repo, VIDS[0])
    report, proc = _run(repo)
    assert [c[:2] for c in proc.calls] == [(VIDS[0], "share")]
    assert report.count("done") == 1 and report.remaining_videos == 0
    done = repo.get_share_request(req.id)
    assert done.status == "done" and done.video_id == repo.get_video_by_youtube_id(VIDS[0]).id


def test_필터링_없이_skipped_영상도_공유하면_처리(repo):
    vid = repo.upsert_video(youtube_video_id=VIDS[0], title="쇼츠", source="rss", status="skipped")
    _share(repo, VIDS[0])
    _, proc = _run(repo)
    assert proc.calls == [(VIDS[0], "share", True)]
    assert repo.get_video_by_youtube_id(VIDS[0]).id == vid


def test_이미_요약된_영상_예약은_처리하지_않고_done(repo):
    vid = repo.upsert_video(youtube_video_id=VIDS[0], title="있음", source="cli")
    req = repo.create_share_request(kind="summarize", url="u", youtube_video_id=VIDS[0])
    repo.update_video_status(vid, "done")
    repo.conn.execute("INSERT INTO summaries (video_id, tldr) VALUES (%s, 't')", (vid,))
    _, proc = _run(repo)
    assert proc.calls == [] and repo.get_share_request(req.id).status == "done"


def test_구독_예약은_채널을_등록하고_done(repo):
    req = enqueue(repo, "https://www.youtube.com/@ch", "subscribe").item
    report = run_sync(
        repo, SyncOptions(), SyncReporter(), process=FakeProcess(repo), resolve=resolver,
        collect=lambda *a, **k: collect_channel(*a, feed=RssFeed(entries=[]), **k),
        cache_metadata=False,
    )  # fmt: skip
    assert repo.get_share_request(req.id).status == "done"
    ch = repo.find_channel_by_youtube_id(UC)
    assert ch.title == "채널" and ch.handle == "@ch" and report.subscribed


def test_채널_확인_실패한_구독은_failed_기록(repo):
    req = enqueue(repo, "https://www.youtube.com/@bad", "subscribe").item
    report, _ = _run(repo)
    failed = repo.get_share_request(req.id)
    assert failed.status == "failed" and "없는 채널" in failed.error
    assert report.requests_failed == 1


def test_순서는_공유_먼저_그다음_RSS_게시일순(repo):
    repo.upsert_video(
        youtube_video_id=VIDS[3], title="r2", source="rss", published_at="2026-12-02T00:00:00Z"
    )
    repo.upsert_video(
        youtube_video_id=VIDS[2], title="r1", source="rss", published_at="2026-11-01T00:00:00Z"
    )
    _share(repo, VIDS[0])
    _, proc = _run(repo)
    assert [c[0] for c in proc.calls] == [VIDS[0], VIDS[2], VIDS[3]]


def test_limit은_요약_편수를_제한하고_나머지는_대기(repo):
    for v in VIDS[:3]:
        repo.upsert_video(youtube_video_id=v, title=v, source="share")
    report, proc = _run(repo, limit=2)
    assert len(proc.calls) == 2 and report.remaining_videos == 1


def test_사용량_한도면_즉시_중단하고_예약을_pending으로_복구(repo):
    reqs = [_share(repo, v) for v in VIDS[:3]]
    proc = FakeProcess(repo, {VIDS[1]: "limit"})
    report, proc = _run(repo, proc)
    assert report.usage_limited and [c[0] for c in proc.calls] == [VIDS[0], VIDS[1]]
    statuses = [repo.get_share_request(r.id).status for r in reqs]
    assert statuses == ["done", "pending", "pending"]  # processing으로 남지 않는다
    assert {v.status for v in repo.list_videos_by_status(["pending"])} == {"pending"}
    assert report.remaining_videos == 2 and report.remaining_requests == 2


def test_보충_중_한도면_그_영상은_성공으로_남기고_배치_중단(repo):
    for v in VIDS[:2]:
        _share(repo, v)
    report, proc = _run(repo, FakeProcess(repo, {VIDS[0]: "enrich-limit"}))
    assert report.usage_limited and report.count("done") == 1 and len(proc.calls) == 1
    assert report.remaining_videos == 1


def test_개별_실패는_배치를_계속하고_예약은_failed(repo):
    reqs = [_share(repo, v) for v in VIDS[:3]]
    report, proc = _run(repo, FakeProcess(repo, {VIDS[1]: "fail"}))
    assert len(proc.calls) == 3 and report.count("done") == 2 and report.count("failed") == 1
    assert [repo.get_share_request(r.id).status for r in reqs] == ["done", "failed", "done"]
    assert repo.get_share_request(reqs[1].id).error == "boom"
    # retry 후 다시 pending
    repo.reset_failed_videos()
    repo.reset_failed_share_requests()
    assert repo.get_share_request(reqs[1].id).status == "pending"


def test_라이브_예정은_실패가_아니라_보류하고_예약은_pending(repo):
    req = _share(repo, VIDS[0])
    report, _ = _run(repo, FakeProcess(repo, {VIDS[0]: "live"}))
    assert report.count("deferred") == 1 and report.count("failed") == 0
    assert repo.get_share_request(req.id).status == "pending"
    assert report.remaining_videos == 1


def test_no_enrich_옵션이_process로_전달된다(repo):
    _share(repo, VIDS[0])
    _, proc = _run(repo, enrich=False)
    assert proc.calls[0][2] is False


def test_dry_run은_아무것도_바꾸지_않는다(repo):
    req = _share(repo, VIDS[0])
    sub = enqueue(repo, "https://www.youtube.com/@ch", "subscribe").item
    repo.upsert_video(youtube_video_id=VIDS[1], title="대기", source="rss")
    report = run_sync(
        repo, SyncOptions(dry_run=True), SyncReporter(), process=FakeProcess(repo),
        resolve=resolver,
        collect=lambda *a, **k: collect_channel(*a, feed=RssFeed(entries=[]), **k),
        cache_metadata=False,
    )  # fmt: skip
    assert repo.get_share_request(req.id).status == "pending"
    assert repo.get_share_request(sub.id).status == "pending"
    assert repo.list_channels() == [] and repo.get_video_by_youtube_id(VIDS[0]) is None
    titles = [p.title for p in report.plan]
    assert "대기" in titles and any("채널" in t for t in titles)


def test_RSS_새_영상이_대기열_뒤에서_처리된다(repo):
    ch = repo.upsert_channel(youtube_channel_id=UC, title="채널")
    feed = RssFeed(
        entries=[RssEntry(video_id=VIDS[4], title="새 영상", published_at="2026-12-01T00:00:00Z",
                          link=f"https://www.youtube.com/watch?v={VIDS[4]}")]
    )  # fmt: skip
    meta = lambda v: VideoMetadata(video_id=v, title="새 영상", channel_id=UC, duration_sec=900)
    repo.touch_channel_checked(ch.id)
    _share(repo, VIDS[0])
    process = FakeProcess(repo)
    run_sync(
        repo, SyncOptions(), SyncReporter(), process=process, resolve=resolver,
        collect=lambda r, c, **k: collect_channel(r, c, feed=feed, fetch_meta=meta, **k),
        cache_metadata=False,
    )  # fmt: skip
    assert [c[:2] for c in process.calls] == [(VIDS[0], "share"), (VIDS[4], "rss")]


def test_sync_잠금은_동시_실행을_막는다(tmp_path):
    lock = tmp_path / "sync.lock"
    with sync_lock(lock), pytest.raises(SyncBusyError), sync_lock(lock):
        pass
    with sync_lock(lock):  # 해제 후에는 다시 잡을 수 있다
        pass
