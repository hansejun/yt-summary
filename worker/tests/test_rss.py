"""RSS 파싱·자동 감지 규칙 테스트 (네트워크·claude 없음)."""

from pathlib import Path

from ytsum.collect.rss import collect_channel, evaluate_entry, parse_feed
from ytsum.youtube.metadata import LiveNotReadyError, MetadataError, VideoMetadata

FEED = parse_feed((Path(__file__).parent / "fixtures" / "feed.xml").read_text(encoding="utf-8"))
UC = "UCYO_jab_esuFRV4b17AJtAw"


def _meta(video_id, *, duration=600, live=False):
    return VideoMetadata(
        video_id=video_id,
        title=f"제목 {video_id}",
        channel_id=UC,
        duration_sec=duration,
        is_live_archive=live,
        description="설명",
    )


def fake_meta(video_id):
    return {
        "newvideoBBB": _meta("newvideoBBB"),
        "liveArchCCC": _meta("liveArchCCC", live=True),
        "oldvideoDDD": _meta("oldvideoDDD"),
    }[video_id]


def _channel(repo, last_checked=False):
    ch = repo.upsert_channel(youtube_channel_id=UC, title="3Blue1Brown")
    if last_checked:
        repo.touch_channel_checked(ch.id)
        ch = repo.find_channel_by_youtube_id(UC)
    return ch


def test_피드_파싱():
    assert FEED.channel_title == "3Blue1Brown"
    assert [e.video_id for e in FEED.entries][:2] == ["shortsAAAAA", "newvideoBBB"]
    assert FEED.entries[1].published_at == "2026-11-20T10:00:00Z"
    assert FEED.entries[0].link.endswith("/shorts/shortsAAAAA")


def test_판정_shorts_링크는_메타데이터_조회_없이_제외():
    def boom(_):
        raise AssertionError("조회하면 안 됨")

    assert evaluate_entry(FEED.entries[0], boom).action == "skipped"


def test_판정_60초_이하와_라이브_다시보기는_제외_일반_영상은_통과():
    entry = FEED.entries[1]
    assert evaluate_entry(entry, lambda v: _meta(v, duration=45)).action == "skipped"
    assert evaluate_entry(entry, lambda v: _meta(v, live=True)).reason == "라이브 다시보기"
    assert evaluate_entry(entry, lambda v: _meta(v)).action == "pending"


def test_판정_라이브_포함_채널은_라이브_다시보기도_통과():
    entry = FEED.entries[1]
    assert evaluate_entry(entry, lambda v: _meta(v, live=True), include_live=True).action == "pending"
    # Shorts는 라이브 포함과 무관하게 제외
    assert evaluate_entry(entry, lambda v: _meta(v, duration=45), include_live=True).action == "skipped"


def test_라이브_포함_채널의_수집은_라이브_다시보기를_pending으로(repo):
    channel = _channel(repo, True)
    repo.conn.execute("UPDATE channels SET include_live = true WHERE id = %s", (channel.id,))
    channel = repo.find_channel_by_youtube_id(UC)
    assert channel.include_live
    res = collect_channel(repo, channel, feed=FEED, fetch_meta=fake_meta)
    assert "liveArchCCC" in [e.video_id for e in res.new_pending]
    row = repo.get_video_by_youtube_id("liveArchCCC")
    assert row.status == "pending" and row.is_live_archive


def test_판정_라이브_예정과_조회_실패는_보류():
    def upcoming(_):
        raise LiveNotReadyError("라이브 진행 중")

    def broken(_):
        raise MetadataError("네트워크")

    entry = FEED.entries[1]
    assert evaluate_entry(entry, upcoming).action == "defer"
    assert evaluate_entry(entry, broken).action == "defer"


def test_첫_구독은_최신_적격_1편만_pending_나머지는_skipped(repo):
    channel = _channel(repo)
    res = collect_channel(repo, channel, feed=FEED, fetch_meta=fake_meta)
    assert [e.video_id for e in res.new_pending] == ["newvideoBBB"]
    status = {v: repo.get_video_by_youtube_id(v).status for v in
              ("shortsAAAAA", "newvideoBBB", "liveArchCCC", "oldvideoDDD")}  # fmt: skip
    assert status == {
        "shortsAAAAA": "skipped",
        "newvideoBBB": "pending",
        "liveArchCCC": "skipped",
        "oldvideoDDD": "skipped",
    }
    row = repo.get_video_by_youtube_id("newvideoBBB")
    assert row.source == "rss" and row.channel_id == channel.id and row.description == "설명"
    assert repo.find_channel_by_youtube_id(UC).last_checked_at is not None


def test_이후_실행은_새_영상만_평가하고_기록된_영상은_다시_평가하지_않는다(repo):
    collect_channel(repo, _channel(repo), feed=FEED, fetch_meta=fake_meta)
    calls = []

    def spy(video_id):
        calls.append(video_id)
        return fake_meta(video_id)

    res = collect_channel(repo, _channel(repo, True), feed=FEED, fetch_meta=spy)
    assert calls == [] and res.new_pending == []


def test_이후_실행에서_새_영상은_적격이면_pending_아니면_skipped(repo):
    channel = _channel(repo, True)
    res = collect_channel(repo, channel, feed=FEED, fetch_meta=fake_meta)
    assert sorted(e.video_id for e in res.new_pending) == ["newvideoBBB", "oldvideoDDD"]
    assert repo.get_video_by_youtube_id("liveArchCCC").status == "skipped"
    assert repo.get_video_by_youtube_id("shortsAAAAA").status == "skipped"


def test_라이브_예정은_기록하지_않고_보류(repo):
    def fetch(video_id):
        if video_id == "newvideoBBB":
            raise LiveNotReadyError("예정")
        return fake_meta(video_id)

    res = collect_channel(repo, _channel(repo, True), feed=FEED, fetch_meta=fetch)
    assert [e.video_id for e, _ in res.deferred] == ["newvideoBBB"]
    assert repo.get_video_by_youtube_id("newvideoBBB") is None


def test_dry_run은_아무것도_기록하지_않는다(repo):
    channel = _channel(repo)
    res = collect_channel(repo, channel, dry_run=True, feed=FEED, fetch_meta=fake_meta)
    assert [e.video_id for e in res.new_pending] == ["newvideoBBB"]
    assert repo.get_video_by_youtube_id("newvideoBBB") is None
    assert repo.find_channel_by_youtube_id(UC).last_checked_at is None


def test_15편_모두_마지막_확인_이후면_누락_경고(repo):
    from ytsum.collect.rss import RssEntry, RssFeed

    entries = [
        RssEntry(
            video_id=f"vid{i:08d}",
            title=f"t{i}",
            published_at=f"2026-12-01T00:{i:02d}:00Z",
            link=f"https://www.youtube.com/shorts/vid{i:08d}",
        )
        for i in range(15)
    ]
    channel = _channel(repo)
    repo.conn.execute("UPDATE channels SET last_checked_at = '2026-11-01T00:00:00.000Z'")
    channel = repo.find_channel_by_youtube_id(UC)
    res = collect_channel(
        repo, channel, feed=RssFeed(entries=entries), fetch_meta=fake_meta, dry_run=True
    )
    assert any("누락" in w for w in res.warnings)
    res = collect_channel(repo, channel, feed=FEED, fetch_meta=fake_meta, dry_run=True)
    assert not res.warnings
