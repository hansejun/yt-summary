"""ytsum 명령 진입점: doctor(환경 점검), summarize(영상 1편 요약)."""

import shutil
import sqlite3
import subprocess
from contextlib import closing

import httpx
import typer
from rich.console import Console
from rich.markdown import Markdown
from rich.markup import escape
from rich.panel import Panel
from rich.table import Table

from ytsum.config import get_settings
from ytsum.db.repository import IN_FLIGHT_STATUSES, SqliteRepository
from ytsum.db.sqlite import connect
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

# 점검 대상 테이블 (db/schema.sql과 일치해야 함)
REQUIRED_TABLES = ("channels", "videos", "transcripts", "summaries", "share_requests")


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


def _check_db() -> tuple[bool, str]:
    """SQLite DB를 열고(없으면 생성) 스키마와 필수 테이블을 확인한다."""
    path = get_settings().resolved_db_path
    try:
        with closing(connect(path)) as conn:
            rows = conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'").fetchall()
            mode = conn.execute("PRAGMA journal_mode").fetchone()[0]
    except sqlite3.Error as e:
        return False, f"{path}: {e}"
    missing = set(REQUIRED_TABLES) - {r["name"] for r in rows}
    if missing:
        return False, f"테이블 없음: {', '.join(sorted(missing))}"
    return True, f"{path} ({mode})"


@app.command()
def doctor() -> None:
    """요약 파이프라인에 필요한 도구와 설정을 점검한다."""
    checks = {
        "claude (요약 엔진)": _check_cli("claude", ["--version"]),
        "aside (자막 폴백)": _check_cli("aside", ["--version"]),
        "sqlite (저장소)": _check_db(),
    }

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
    """영상 1편을 요약해 SQLite에 저장하고 결과를 출력한다."""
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
    with closing(connect()) as conn:
        try:
            result = enqueue(
                SqliteRepository(conn), text, "subscribe" if subscribe else "summarize"
            )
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
    with closing(connect()) as conn:
        repo = SqliteRepository(conn)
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
    with closing(connect()) as conn:
        repo = SqliteRepository(conn)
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
    with closing(connect()) as conn:
        channels = SqliteRepository(conn).list_channels()
    if not channels:
        console.print("구독 채널이 없습니다. `ytsum add --subscribe <채널 URL>` 후 `ytsum sync`.")
        return
    table = Table(title=f"구독 채널 ({len(channels)})")
    for col in ("채널", "핸들", "채널 ID", "활성", "마지막 확인", "요약"):
        table.add_column(col)
    for c in channels:
        table.add_row(
            c.title,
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
    with closing(connect()) as conn:
        repo = SqliteRepository(conn)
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
    with closing(connect()) as conn:
        repo = SqliteRepository(conn)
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
    lock_path = get_settings().resolved_db_path.parent / "sync.lock"
    try:
        with closing(connect()) as conn:
            repo = SqliteRepository(conn)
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


@app.command()
def serve(
    host: str = typer.Option("0.0.0.0", "--host", help="바인딩 주소 (같은 Wi-Fi 접속은 0.0.0.0)"),
    port: int = typer.Option(8787, "--port", help="포트"),
    show_token: bool = typer.Option(False, "--show-token", help="토큰 전체를 시작 안내에 표시"),
) -> None:
    """로컬 HTTP API를 띄운다 (Flutter 앱·공유 확장이 사용, docs/api.md)."""
    import uvicorn

    from ytsum.api.app import create_app
    from ytsum.api.auth import load_or_create_token
    from ytsum.api.net import lan_ipv4_addresses, local_hostname

    settings = get_settings()
    config_path = settings.resolved_config_path
    created = not config_path.exists()
    token = load_or_create_token(config_path)

    urls = [f"http://127.0.0.1:{port}  [dim](시뮬레이터)[/]"]
    if host in ("0.0.0.0", "::"):
        if name := local_hostname():
            urls.append(f"http://{name}:{port}  [dim](iPhone 권장)[/]")
        urls += [f"http://{ip}:{port}" for ip in lan_ipv4_addresses()]
    elif host not in ("127.0.0.1", "localhost"):
        urls.append(f"http://{host}:{port}")

    shown = token if (show_token or created) else f"{token[:4]}…{token[-4:]}"
    lines = [
        "[bold]접속 주소[/]",
        *(f"  {u}" for u in urls),
        "",
        f"[bold]토큰[/]  [yellow]{shown}[/]",
        f"  [dim]{config_path} (전체 토큰: `ytsum token`)[/]",
        "  앱 설정의 '서버 주소'와 '토큰'에 붙여넣고, 공유 확장에도 같은 값을 입력하세요.",
        "",
        "[dim]iPhone은 이 Mac과 같은 Wi-Fi에 연결되어 있어야 합니다. Ctrl+C로 종료.[/]",
    ]
    console.print(Panel("\n".join(lines), title="ytsum serve", border_style="cyan"))

    try:
        uvicorn.run(
            create_app(settings, token=token),
            host=host,
            port=port,
            log_level="info",
            access_log=True,
        )
    except OSError as e:  # 포트 사용 중 등
        console.print(f"[red]서버를 시작하지 못했습니다:[/] {escape(str(e))}")
        raise typer.Exit(code=1) from e


@app.command()
def token(
    rotate: bool = typer.Option(False, "--rotate", help="새 토큰을 발급한다 (기존 토큰은 무효)"),
) -> None:
    """API 토큰을 출력한다."""
    from ytsum.api.auth import load_or_create_token

    path = get_settings().resolved_config_path
    value = load_or_create_token(path, rotate=rotate)
    if rotate:
        console.print("[green]새 토큰을 발급했습니다.[/] 실행 중인 `ytsum serve`를 다시 시작하고,")
        console.print("앱 설정과 공유 확장의 토큰도 바꿔 주세요.")
    console.print(value, soft_wrap=True, highlight=False)


@app.command()
def version() -> None:
    """ytsum 버전을 출력한다."""
    from importlib.metadata import version as pkg_version

    console.print(pkg_version("ytsum"))


if __name__ == "__main__":
    app()
