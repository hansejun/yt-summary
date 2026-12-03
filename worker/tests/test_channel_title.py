"""videos.channel_title 저장·노출·백필 테스트."""

from typer.testing import CliRunner

from ytsum import cli
from ytsum.db.postgres import connect
from ytsum.db.repository import PostgresRepository
from ytsum.summarize.models import SummaryResult
from ytsum.youtube.metadata import MetadataError, VideoMetadata


def _summary(repo, video_id):
    result = SummaryResult.model_validate(
        {
            "tldr": "t", "key_points": ["k"], "sections": [{"title": "t", "body": "b"}],
            "keywords": ["k"], "content_type": "talk", "gaps": [], "confidence": 0.9,
        }
    )  # fmt: skip
    repo.save_summary(video_id, result, model="m", processing_sec=1)


def test_upsert는_channel_title을_저장하고_None이면_기존값을_보존한다(repo):
    vid = repo.upsert_video(youtube_video_id="a", title="t", source="cli", channel_title="채널A")
    assert (
        repo.conn.execute("SELECT channel_title FROM videos").fetchone()["channel_title"] == "채널A"
    )
    repo.upsert_video(youtube_video_id="a", title="t2", source="cli", channel_title=None)
    assert (
        repo.conn.execute("SELECT channel_title FROM videos").fetchone()["channel_title"] == "채널A"
    )
    repo.upsert_video(youtube_video_id="a", title="t3", source="cli", channel_title="채널B")
    row = repo.conn.execute("SELECT channel_title FROM videos WHERE id = %s", (vid,)).fetchone()
    assert row["channel_title"] == "채널B"


def test_구독하지_않은_영상은_메타데이터_채널명을_반환한다(repo):
    vid = repo.upsert_video(
        youtube_video_id="a", title="t", source="share", channel_title="메타채널"
    )
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title == "메타채널"
    assert repo.get_summary_by_youtube_id("a").channel_title == "메타채널"


def test_구독_채널이면_channels_title이_우선한다(repo):
    ch = repo.upsert_channel(youtube_channel_id="UC1", title="구독채널")
    vid = repo.upsert_video(
        youtube_video_id="a", title="t", source="rss", channel_id=ch.id, channel_title="메타채널"
    )
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title == "구독채널"
    assert repo.get_summary_by_youtube_id("a").channel_title == "구독채널"


def test_둘_다_없으면_null(repo):
    vid = repo.upsert_video(youtube_video_id="a", title="t", source="cli")
    _summary(repo, vid)
    assert repo.list_summaries().items[0].channel_title is None


def test_backfill은_실패를_건너뛰고_채널명을_채운다(repo, monkeypatch):
    repo.upsert_video(youtube_video_id="ok", title="t", source="cli")
    repo.upsert_video(youtube_video_id="bad", title="t", source="cli")
    ch = repo.upsert_channel(youtube_channel_id="UC1", title="구독")
    repo.upsert_video(youtube_video_id="sub", title="t", source="rss", channel_id=ch.id)

    def fake_fetch(video_id):
        if video_id == "bad":
            raise MetadataError("실패")
        return VideoMetadata(video_id=video_id, title="t", channel_title="백필채널")

    # 테스트 DB 연결 (conftest가 YTSUM_DATABASE_URL을 테스트 DB로 덮어쓴다)
    monkeypatch.setattr(cli, "connect", connect)
    monkeypatch.setattr(cli, "fetch_metadata", fake_fetch)

    result = CliRunner().invoke(cli.app, ["backfill-channels"])
    assert result.exit_code == 0, result.output
    verify = PostgresRepository(repo.conn)
    rows = {
        r["youtube_video_id"]: r["channel_title"]
        for r in verify.conn.execute("SELECT youtube_video_id, channel_title FROM videos")
    }
    assert rows == {"ok": "백필채널", "bad": None, "sub": None}
