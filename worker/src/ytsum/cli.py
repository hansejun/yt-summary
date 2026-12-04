"""ytsum 명령 진입점: doctor(환경 점검), summarize·sync(요약), queue·channel, migrate-sqlite 등."""

import json
import shutil
import subprocess
from collections.abc import Iterator
from contextlib import closing, contextmanager
from pathlib import Path
from typing import Annotated

import httpx
import psycopg
import typer
from rich.console import Console
from rich.markdown import Markdown
from rich.markup import escape
from rich.panel import Panel
from rich.table import Table

from ytsum.config import LEGACY_DB_PATH, get_settings
from ytsum.db import migrate_sqlite as migration
from ytsum.db.postgres import DatabaseConfigError, connect, redact
from ytsum.db.repository import IN_FLIGHT_STATUSES, PostgresRepository
from ytsum.pipeline import PipelineError, ProcessResult, ProgressEvent, process_video
from ytsum.services.queue import QueueError, enqueue
from ytsum.services.sync import (
    SyncBusyError,
    SyncOptions,
    SyncReport,
    SyncReporter,
    VideoOutcome,
    run_sync,
    sync_lock,
)
from ytsum.summarize.claude import UsageLimitError
from ytsum.summarize.service import format_duration
from ytsum.youtube.metadata import MetadataError, fetch_metadata
from ytsum.youtube.url import find_youtube_url

app = typer.Typer(help="YouTube 영상 요약 CLI", no_args_is_help=True)
channel_app = typer.Typer(help="구독 채널 관리", no_args_is_help=True)
app.add_typer(channel_app, name="channel")
console = Console()

# 점검 대상 테이블 (supabase/migrations/20261203000000_init.sql과 일치해야 함)
REQUIRED_TABLES = (
    "app_owner",
    "channels",
    "videos",
    "transcripts",
    "summaries",
    "share_requests",
)
# Supabase 무료 플랜 DB 용량 한도
FREE_TIER_DB_BYTES = 500 * 1024 * 1024


@contextmanager
def open_repo() -> Iterator[PostgresRepository]:
    """DB에 연결해 저장소를 열고, 연결·설정 오류는 한국어 메시지로 종료한다 (비밀 값은 가림)."""
    try:
        conn = connect()
    except DatabaseConfigError as e:
        console.print(f"[red]{escape(str(e))}[/]")
        raise typer.Exit(code=1) from e
    with closing(conn):
        try:
            yield PostgresRepository(conn)
        except psycopg.Error as e:
            console.print(f"[red]DB 오류:[/] {escape(redact(str(e), get_settings().database_url))}")
            raise typer.Exit(code=1) from e


def _check_cli(name: str, version_args: list[str]) -> tuple[bool, str]:
    """외부 CLI가 PATH에 있고 버전 출력이 되는지 확인한다."""
    path = shutil.which(name)
    if not path:
        return False, "PATH에 없음"
    try:
        out = subprocess.run(
            [path, *version_args], capture_output=True, text=True, timeout=20, check=False
        )
        first_line = (out.stdout or out.stderr).strip().splitlines()[:1]
        return out.returncode == 0, first_line[0] if first_line else path
    except (subprocess.TimeoutExpired, OSError) as e:
        return False, str(e)


def _format_bytes(n: int) -> str:
    return f"{n / 1024 / 1024:.1f} MB"


def _check_db() -> tuple[tuple[bool, str], tuple[bool, str]]:
    """Supabase에 연결해 필수 테이블을 확인하고, DB 용량을 무료 플랜 한도와 비교한다."""
    url = get_settings().database_url
    try:
        with closing(connect()) as conn:
            missing = [
                t
                for t in REQUIRED_TABLES
                if conn.execute("SELECT to_regclass(%s) AS r", (f"public.{t}",)).fetchone()["r"]
                is None
            ]
            size = conn.execute("SELECT pg_database_size(current_database()) AS n").fetchone()["n"]
    except DatabaseConfigError as e:
        return (False, str(e)), (False, "-")
    except psycopg.Error as e:
        return (False, redact(str(e), url)), (False, "-")
    if missing:
        connection = (False, f"테이블 없음: {', '.join(missing)}")
    else:
        connection = (True, f"연결 OK · 테이블 {len(REQUIRED_TABLES)}개 확인")
    percent = size / FREE_TIER_DB_BYTES * 100
    usage = (
        size < FREE_TIER_DB_BYTES,
        f"{_format_bytes(size)} / {_format_bytes(FREE_TIER_DB_BYTES)} ({percent:.1f}%)",
    )
    return connection, usage


@app.command()
def doctor() -> None:
    """요약 파이프라인에 필요한 도구와 설정을 점검한다."""
    checks = {
        "claude (요약 엔진)": _check_cli("claude", ["--version"]),
        "aside (자막 폴백)": _check_cli("aside", ["--version"]),
    }
    connection, usage = _check_db()
    checks["Supabase 연결"] = connection
    checks["DB 용량 (무료 500MB)"] = usage

    table = Table(title="ytsum doctor")
    table.add_column("항목")
    table.add_column("상태")
    table.add_column("내용")
    for name, (ok, detail) in checks.items():
        table.add_row(name, "[green]OK[/]" if ok else "[red]FAIL[/]", detail)
    console.print(table)

    if not all(ok for ok, _ in checks.values()):
        raise typer.Exit(code=1)


STAGE_LABELS = {
    "metadata": "메타데이터",
    "transcript": "자막",
    "summarize": "요약",
    "enrich": "보충",
    "save": "저장",
}


def render_summary(result: ProcessResult) -> None:
    """요약 결과를 터미널에 보기 좋게 출력한다."""
    video, s = result.video, result.summary
    meta_bits = [b for b in (s.channel_title, format_duration(video.duration_sec)) if b]
    if video.is_live_archive:
        meta_bits.append("라이브 다시보기")
    if s.content_type:
        meta_bits.append(s.content_type)
    if s.confidence is not None:
        meta_bits.append(f"신뢰도 {s.confidence:.2f}")
    console.print()
    console.print(
        Panel(f"[bold]{video.title}[/]\n[dim]{' · '.join(meta_bits)}[/]", border_style="cyan")
    )
    console.print(Panel(s.tldr, title="TL;DR", border_style="green"))
    console.print("\n[bold]핵심 포인트[/]")
    for point in s.key_points:
        console.print(f"  • {point}")
    for section in s.sections:
        badge = " [yellow]🔎 보충됨[/]" if section.get("enriched") else ""
        console.print(f"\n[bold cyan]## {section['title']}[/]{badge}")
        console.print(Markdown(section["body"]))
    if s.sources:
        console.print("\n[bold]참고 출처[/]")
        for src in s.sources:
            console.print(f"  • {src['title']} [dim]{src['url']}[/]")
    if s.keywords:
        console.print(f"\n[dim]키워드: {', '.join(s.keywords)}[/]")
    console.print(f"[dim]https://www.youtube.com/watch?v={video.youtube_video_id}[/]")


@app.command()
def summarize(
    url: str = typer.Argument(
        ..., help="YouTube 영상 URL (공유 문구처럼 URL이 섞인 텍스트도 가능)"
    ),
    force: bool = typer.Option(False, "--force", help="이미 요약된 영상도 자막부터 다시 처리"),
    no_enrich: bool = typer.Option(False, "--no-enrich", help="부족한 내용 웹 보충 단계를 생략"),
) -> None:
    """영상 1편을 요약해 Supabase에 저장하고 결과를 출력한다."""
    parsed = find_youtube_url(url)
    if parsed is None:
        console.print("[red]YouTube URL을 찾을 수 없습니다.[/]")
        raise typer.Exit(code=2)
    if parsed.kind != "video" or not parsed.video_id:
        console.print(
            "[red]채널 URL입니다.[/] 영상 URL을 입력하세요. (채널 구독은 `ytsum add --subscribe`)"
        )
        raise typer.Exit(code=2)

    state = {"status": None}

    def on_progress(ev: ProgressEvent) -> None:
        label = STAGE_LABELS[ev.stage]
        status = state["status"]
        if ev.state == "start":
            if status is not None:
                status.update(f"{label} 중... {ev.detail}".strip())
        elif ev.state == "done":
            detail = f" [dim]{ev.detail}[/]" if ev.detail else ""
            console.print(f"[green]✓[/] {label}{detail}")
        else:
            console.print(f"[yellow]–[/] {label} [dim]{ev.detail}[/]")

    try:
        with console.status("준비 중...") as status:
            state["status"] = status
            result = process_video(
                parsed.video_id,
                source="cli",
                force=force,
                on_progress=on_progress,
                enrich=not no_enrich,
            )
    except UsageLimitError as e:
        console.print(f"[red]Claude 사용량 한도에 도달했습니다.[/] 나중에 다시 시도하세요. ({e})")
        raise typer.Exit(code=3) from e
    except PipelineError as e:
        console.print(f"[red]실패:[/] {e}")
        raise typer.Exit(code=1) from e

    if result.reused:
        console.print("[yellow]이미 요약된 영상입니다.[/] (다시 만들려면 --force)")
    elif result.processing_sec is not None:
        console.print(f"[dim]처리 시간 {result.processing_sec}초[/]")
    if result.enrich_note:
        console.print(f"[yellow]경고:[/] {result.enrich_note}")
    render_summary(result)


# ───────────────────────── 대기열·구독·배치 ─────────────────────────

STATUS_COLORS = {
    "pending": "yellow",
    "processing": "cyan",
    "done": "green",
    "failed": "red",
    "skipped": "dim",
}


def _status(value: str) -> str:
    return f"[{STATUS_COLORS.get(value, 'white')}]{value}[/]"


@app.command()
def add(
    text: str = typer.Argument(..., help="YouTube URL 또는 URL이 섞인 공유 문구"),
    subscribe: bool = typer.Option(False, "--subscribe", help="영상 대신 채널 구독으로 예약"),
) -> None:
    """공유 시트 대신 CLI로 대기열에 등록한다 (다음 `ytsum sync`에서 처리)."""
    with open_repo() as repo:
        try:
            result = enqueue(repo, text, "subscribe" if subscribe else "summarize")
        except QueueError as e:
            console.print(f"[red]등록할 수 없습니다:[/] {e}")
            raise typer.Exit(code=2) from e
    color = {"queued": "green", "already_queued": "yellow", "already_summarized": "cyan"}
    console.print(f"[{color[result.result]}]{result.result}[/] {result.message}")
    if result.item:
        label = result.item.title or result.item.url
        console.print(f"[dim]{result.item.kind} · {label} · id {result.item.id}[/]")
    if result.video_id:
        console.print(f"[dim]video id {result.video_id}[/]")


@app.command()
def queue() -> None:
    """대기 중·처리 중·실패한 예약과 영상을 보여준다."""
    with open_repo() as repo:
        requests = repo.list_share_requests(["pending", "processing", "failed"], oldest_first=True)
        videos = repo.list_videos_by_status(["pending", "failed", *IN_FLIGHT_STATUSES])
    if not requests and not videos:
        console.print("[green]대기열이 비어 있습니다.[/]")
        return
    if requests:
        table = Table(title=f"예약 ({len(requests)})")
        for col in ("종류", "상태", "제목/URL", "등록", "오류"):
            table.add_column(col)
        for r in requests:
            table.add_row(
                r.kind, _status(r.status), r.title or r.url, r.created_at[:16], r.error or ""
            )
        console.print(table)
    if videos:
        table = Table(title=f"영상 ({len(videos)})")
        for col in ("상태", "출처", "제목", "오류"):
            table.add_column(col)
        for v in videos:
            table.add_row(_status(v.status), v.source, v.title, v.error or "")
        console.print(table)
        if any(v.status in IN_FLIGHT_STATUSES for v in videos):
            console.print(
                "[dim]처리 중 상태로 오래 멈춘 영상은 `ytsum retry --stuck`으로 되돌릴 수 있습니다.[/]"
            )


@app.command()
def retry(
    stuck: bool = typer.Option(
        False, "--stuck", help="2시간 넘게 처리 중에 멈춘 영상도 대기로 되돌림"
    ),
) -> None:
    """실패한 영상·예약을 대기(pending)로 되돌려 다음 sync에서 다시 처리하게 한다."""
    with open_repo() as repo:
        videos = repo.reset_failed_videos()
        requests = repo.reset_failed_share_requests()
        stuck_count = repo.reset_stuck_videos() if stuck else 0
    msg = f"실패 영상 {videos}편, 실패 예약 {requests}건을 대기로 되돌렸습니다."
    if stuck:
        msg += f" (멈춘 영상 {stuck_count}편)"
    console.print(msg)


@channel_app.command("list")
def channel_list() -> None:
    """구독 채널 목록."""
    with open_repo() as repo:
        channels = repo.list_channels()
    if not channels:
        console.print("구독 채널이 없습니다. `ytsum add --subscribe <채널 URL>` 후 `ytsum sync`.")
        return
    table = Table(title=f"구독 채널 ({len(channels)})")
    for col in ("채널", "핸들", "채널 ID", "활성", "마지막 확인", "요약"):
        table.add_column(col)
    for c in channels:
        table.add_row(
            c.display_title + (f" [dim]({c.title})[/]" if c.custom_title else "") + (" [magenta]LIVE[/]" if c.include_live else ""),
            c.handle or "",
            c.youtube_channel_id,
            "[green]ON[/]" if c.is_active else "[dim]OFF[/]",
            (c.last_checked_at or "-")[:16],
            str(c.summary_count),
        )
    console.print(table)


@channel_app.command("remove")
def channel_remove(
    ref: str = typer.Argument(..., help="내부 id, UC... 채널 ID 또는 @handle"),
) -> None:
    """채널 구독을 삭제한다 (이미 만든 영상·요약은 남는다)."""
    with open_repo() as repo:
        channel = repo.find_channel(ref)
        if channel is None:
            console.print(f"[red]채널을 찾을 수 없습니다:[/] {ref}")
            raise typer.Exit(code=1)
        repo.delete_channel(channel.id)
    console.print(f"[green]삭제했습니다:[/] {channel.title} (요약은 유지됨)")


@app.command("backfill-channels")
def backfill_channels() -> None:
    """채널명이 없는 영상(구독 채널 아님)의 채널명을 메타데이터에서 채운다."""
    filled = failed = 0
    with open_repo() as repo:
        targets = repo.list_videos_missing_channel_title()
        if not targets:
            console.print("채울 영상이 없습니다.")
            return
        for video in targets:
            try:
                meta = fetch_metadata(video.youtube_video_id)
            except (MetadataError, httpx.HTTPError) as e:  # 조회 실패는 건너뛰고 계속한다
                failed += 1
                console.print(f"[yellow]건너뜀:[/] {escape(video.title)} ({escape(str(e))})")
                continue
            if not meta.channel_title:
                failed += 1
                continue
            repo.set_video_channel_title(video.id, meta.channel_title)
            filled += 1
    console.print(
        f"[green]채널명 {filled}편 채움[/], 실패·건너뜀 {failed}편 (대상 {len(targets)}편)"
    )


class CliSyncReporter(SyncReporter):
    """sync 진행을 Rich로 표시한다: `[2/5] 제목 — 자막 ✓ → 요약 ✓ → 보충 ✓ → 저장 ✓`."""

    def __init__(self) -> None:
        self._status = None
        self._prefix = ""
        self._marks: dict[str, str] = {}

    def info(self, message: str) -> None:
        console.print(f"[dim]{escape(message)}[/]")

    def warn(self, message: str) -> None:
        console.print(f"[yellow]경고:[/] {escape(message)}")

    def video_start(self, index: int, total: int, title: str) -> None:
        self._prefix = f"[{index}/{total}] {title}"
        self._marks = {}
        self._status = console.status(escape(self._prefix))
        self._status.start()

    def video_progress(self, event: ProgressEvent) -> None:
        if event.stage == "metadata":
            return
        label = STAGE_LABELS[event.stage]
        if event.state == "start":
            if self._status:
                self._status.update(
                    f"{escape(self._prefix)} — {label} 중... {escape(event.detail)}"
                )
        else:
            self._marks[label] = "[green]✓[/]" if event.state == "done" else "[yellow]–[/]"

    def video_end(self, index: int, total: int, outcome: VideoOutcome) -> None:
        if self._status:
            self._status.stop()
            self._status = None
        head = f"[{index}/{total}] {escape(outcome.title)}"
        if outcome.status == "done":
            stages = " → ".join(f"{k} {v}" for k, v in self._marks.items())
            took = f" [dim]({outcome.seconds}초)[/]" if outcome.seconds is not None else ""
            console.print(f"{head} — {stages}{took}")
            if outcome.detail:
                console.print(f"    [yellow]경고:[/] {escape(outcome.detail)}")
        elif outcome.status == "deferred":
            console.print(f"{head} — [yellow]보류[/] [dim]{escape(outcome.detail)}[/]")
        else:
            console.print(f"{head} — [red]✗ 실패[/] {escape(outcome.detail)}")


def _render_dry_run(report: SyncReport, options: SyncOptions) -> None:
    if not report.plan:
        console.print("[green]처리할 항목이 없습니다.[/]")
    else:
        table = Table(title="sync 계획 (dry-run — 아무것도 변경하지 않았습니다)")
        for col in ("#", "종류", "출처", "제목", "비고"):
            table.add_column(col)
        n = 0
        for item in report.plan:
            if item.kind == "video":
                n += 1
                over = options.limit is not None and n > options.limit
                note = f"{item.note} (limit 초과 — 이번엔 제외)" if over else item.note
                table.add_row(str(n), "영상", item.source, item.title, note)
            else:
                table.add_row("-", "구독", item.source, item.title, item.note)
        console.print(table)
    for w in report.warnings:
        console.print(f"[yellow]경고:[/] {escape(w)}")


def _render_report(report: SyncReport) -> None:
    table = Table(title="sync 결과")
    table.add_column("항목")
    table.add_column("건수", justify="right")
    table.add_row("[green]성공[/]", str(report.count("done")))
    table.add_row("[red]실패[/]", str(report.count("failed") + report.requests_failed))
    table.add_row("[yellow]보류(라이브 등)[/]", str(report.count("deferred")))
    table.add_row("[dim]건너뜀(Shorts·라이브 다시보기·기존 영상)[/]", str(report.rss_skipped))
    table.add_row("남은 영상", str(report.remaining_videos))
    table.add_row("남은 예약", str(report.remaining_requests))
    console.print(table)
    if report.subscribed:
        console.print(f"새로 구독: {', '.join(report.subscribed)}")
    for o in report.outcomes:
        if o.status == "failed":
            console.print(f"[red]✗[/] {escape(o.title)}: {escape(o.detail)}")


@app.command()
def sync(
    dry_run: bool = typer.Option(
        False, "--dry-run", help="처리 대상만 출력 (claude 호출·저장 없음)"
    ),
    limit: int | None = typer.Option(None, "--limit", min=1, help="이번 실행에서 요약할 최대 편수"),
    no_enrich: bool = typer.Option(False, "--no-enrich", help="부족한 내용 웹 보충 단계를 생략"),
) -> None:
    """대기열 예약 + 구독 채널 새 영상을 한 번에 배치 요약한다."""
    options = SyncOptions(dry_run=dry_run, limit=limit, enrich=not no_enrich)
    lock_path = get_settings().resolved_config_path.parent / "sync.lock"
    try:
        with open_repo() as repo:
            if dry_run:
                report = run_sync(repo, options, CliSyncReporter(), cache_metadata=False)
            else:
                with sync_lock(lock_path):
                    report = run_sync(repo, options, CliSyncReporter())
    except SyncBusyError as e:
        console.print(f"[red]{e}[/] 끝난 뒤 다시 실행하세요.")
        raise typer.Exit(code=1) from e

    if dry_run:
        _render_dry_run(report, options)
        return
    _render_report(report)
    if report.usage_limited:
        console.print(
            "\n[red]Claude 사용량 한도에 도달해 중단했습니다.[/] "
            "남은 영상·예약은 대기 상태로 남아 있으니 한도가 풀린 뒤 `ytsum sync`를 다시 실행하세요."
        )
        if report.usage_limit_message:
            console.print(f"[dim]{escape(report.usage_limit_message)}[/]")
        raise typer.Exit(code=3)
    if report.count("failed") or report.requests_failed:
        console.print("[dim]실패한 항목은 `ytsum retry`로 대기열에 되돌릴 수 있습니다.[/]")


@app.command("migrate-sqlite")
def migrate_sqlite(
    db: Annotated[
        Path | None,
        typer.Option(
            "--db", help="이관할 SQLite 파일 (기본 ~/.ytsum/ytsum.db, 읽기 전용으로 열림)"
        ),
    ] = None,
    dry_run: bool = typer.Option(False, "--dry-run", help="건수만 계산하고 아무것도 저장하지 않음"),
) -> None:
    """기존 로컬 SQLite 데이터를 Supabase로 1회 이관한다 (이미 있는 행은 건너뜀, 원본은 그대로)."""
    db = db or LEGACY_DB_PATH
    try:
        src = migration.open_readonly(db)
    except migration.SqliteSourceError as e:
        console.print(f"[red]{escape(str(e))}[/]")
        raise typer.Exit(code=1) from e
    with closing(src), open_repo() as repo:
        stats = migration.migrate(src, repo.conn, dry_run=dry_run)

    table = Table(title="migrate-sqlite" + (" (dry-run — 저장하지 않았습니다)" if dry_run else ""))
    for col in ("테이블", "원본", "추가", "건너뜀"):
        table.add_column(col, justify="right" if col != "테이블" else "left")
    for st in stats:
        table.add_row(st.table, str(st.source), str(st.inserted), str(st.skipped))
    console.print(table)
    if not dry_run:
        console.print(f"[dim]원본 {db}은(는) 수정하지 않았습니다. 백업으로 보관하세요.[/]")


def mask_token(token: str) -> str:
    """토큰 앞 4자 + 뒤 4자만 남긴다. 너무 짧으면 전부 가린다."""
    if len(token) < 16:
        return "*" * len(token)
    return f"{token[:4]}…{token[-4:]}"


@app.command("intake-token")
def intake_token(
    copy: bool = typer.Option(False, "--copy", help="전체 토큰을 클립보드(pbcopy)로 복사"),
) -> None:
    """공유 확장·앱이 intake 함수에 쓰는 토큰을 확인한다 (전체 값은 화면에 출력하지 않음)."""
    path = get_settings().resolved_config_path
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, ValueError):
        data = {}
    token = data.get("intake_token") if isinstance(data, dict) else None
    if not isinstance(token, str) or not token:
        console.print(f"[red]intake_token이 없습니다.[/] {path}에 `intake_token`을 저장하세요.")
        raise typer.Exit(code=1)
    if copy:
        try:
            subprocess.run(["pbcopy"], input=token.encode(), check=True, timeout=10)
        except (OSError, subprocess.SubprocessError) as e:
            console.print(f"[red]클립보드 복사에 실패했습니다:[/] {escape(str(e))}")
            raise typer.Exit(code=1) from e
        console.print("[green]전체 토큰을 클립보드에 복사했습니다.[/]")
    else:
        console.print(f"토큰: [yellow]{mask_token(token)}[/]")
        console.print("[dim]전체 값은 `ytsum intake-token --copy`로 클립보드에 복사하세요.[/]")
    console.print(f"[dim]저장 위치: {path} (intake_token)[/]")


@app.command()
def version() -> None:
    """ytsum 버전을 출력한다."""
    from importlib.metadata import version as pkg_version

    console.print(pkg_version("ytsum"))


if __name__ == "__main__":
    app()
