"""Aside 브라우저 CLI(`aside repl`) 기반 자막 폴백 프로바이더.

- 먼저 시크릿 창(로그인 없음)으로 시도한다.
- 회원 전용처럼 재생할 수 없거나 시크릿 창을 쓸 수 없으면, 로그인된 일반 창으로 다시 시도한다
  (`YTSUM_ASIDE_LOGGED_IN=false`로 끌 수 있음. 일반 창을 쓰면 해당 계정 시청 기록에 남을 수 있다).
- Aside 앱에 창이 하나도 없어 브라우저가 연결되지 않으면 앱을 띄우고 한 번 더 시도한다.
- YouTube 자막 파일은 플레이어가 만드는 pot 토큰이 있어야 내용이 오므로,
  트랙 주소로 바로 받지 못하면 플레이어 자막을 켜서 실제 요청 주소로 다시 받는다.
"""

import json
import shutil
import subprocess
import time

from ytsum.config import get_settings
from ytsum.transcript.base import CaptionsNotReadyError, Transcript, TranscriptError

ASIDE_TIMEOUT_SEC = 130  # aside repl 자체 제한(120초)보다 약간 길게
APP_LAUNCH_WAIT_SEC = 6  # Aside 앱 창을 띄운 뒤 브라우저가 연결될 때까지 기다리는 시간

# 페이지 컨텍스트에서 실행할 JS. __VIDEO_ID__ 자리에 JSON 문자열 리터럴을 넣는다.
# 결과는 JSON 한 줄로만 출력한다: {"ok":true,"text":...,"language":...,"via":"track|panel"}
_SCRIPT_TEMPLATE = r"""
const videoId = __VIDEO_ID__;
const out = (o) => console.log(JSON.stringify(o));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
// 페이지 안 실행(evaluate)은 짧게 끊는다: 한 번에 오래 걸리면 CDP 명령이 시간 초과된다
let page;
async function main() {
  page = await openTab('https://www.youtube.com/watch?v=' + videoId);
  let info = null;
  for (let i = 0; i < 40 && !info; i++) {
    info = await page.evaluate(() => {
      const resp = window.ytInitialPlayerResponse;
      if (!resp) return null;
      const tracks = resp.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
      const rank = (t) => {
        const base = (t.languageCode || '').toLowerCase().split('-')[0];
        const lang = base === 'ko' ? 0 : base === 'en' ? 1 : 2;
        return (t.kind === 'asr' ? 3 : 0) + lang;
      };
      const best = [...tracks].sort((a, b) => rank(a) - rank(b))[0] || null;
      return {
        status: resp.playabilityStatus?.status || null,
        postLive: !!resp.videoDetails?.isPostLiveDvr,
        best: best && { url: best.baseUrl, lang: best.languageCode },
      };
    });
    if (!info) await wait(500);
  }
  if (!info) return { ok: false, error: '영상 정보를 읽지 못했습니다' };
  if (info.status && info.status !== 'OK') {
    // 회원 전용·로그인 필요 등: 로그인된 창에서 다시 시도할 수 있다
    return { ok: false, unplayable: true, error: '재생할 수 없는 영상입니다 (' + info.status + ')' };
  }
  if (!info.best && info.postLive) {
    // 끝난 지 얼마 안 된 라이브: YouTube가 다시보기를 처리한 뒤에야 자막을 만든다
    return { ok: false, pending: true, error: '라이브 다시보기를 YouTube가 아직 처리 중이라 자막이 없습니다' };
  }
  // 자막 파일(json3)을 받아 텍스트로. pot 토큰 없이 요청하면 200 + 빈 본문이 온다
  const grab = (url) => page.evaluate(async (url) => {
    const u = new URL(url, location.href);
    u.searchParams.set('fmt', 'json3');
    const r = await fetch(u.toString(), { credentials: 'include' });
    const body = await r.text();
    if (!body.trim()) return '';
    return (JSON.parse(body).events || [])
      .filter((e) => e.segs)
      .map((e) => e.segs.map((s) => s.utf8 || '').join('').trim())
      .filter(Boolean)
      .join('\n');
  }, url);

  if (info.best) {
    // 1) 트랙 주소로 바로 요청 (예전 방식)
    try {
      const text = await grab(info.best.url);
      if (text.trim()) return { ok: true, text, language: info.best.lang, via: 'track' };
    } catch (e) { /* 플레이어 방식으로 */ }
    // 2) 플레이어 자막을 켜고, 플레이어가 보낸 요청(pot 토큰 포함) 주소로 다시 받는다
    await page.evaluate(() => {
      // 요청 기록 버퍼(기본 250개)가 차면 새 요청이 기록되지 않으므로 늘리고 비운다
      try { performance.setResourceTimingBufferSize(10000); } catch (e) {}
      try { performance.clearResourceTimings(); } catch (e) {}
      const p = document.getElementById('movie_player');
      if (p) {
        try { p.mute(); } catch (e) {}
        try { p.playVideo(); } catch (e) {}
      }
      // 이미 켜져 있으면 껐다 켜서 자막 요청을 새로 보내게 한다
      const b = document.querySelector('.ytp-subtitles-button');
      if (b && b.getAttribute('aria-pressed') === 'true') b.click();
    });
    await wait(700);
    await page.evaluate((lang) => {
      const p = document.getElementById('movie_player');
      try { p && p.setOption('captions', 'track', { languageCode: lang }); } catch (e) {}
      const b = document.querySelector('.ytp-subtitles-button');
      if (b && b.getAttribute('aria-pressed') !== 'true') b.click();
    }, info.best.lang);
    let url = null;
    for (let i = 0; i < 40 && !url; i++) {
      await wait(500);
      url = await page.evaluate(() => performance.getEntriesByType('resource')
        .map((x) => x.name)
        .find((n) => n.includes('/api/timedtext') && n.includes('pot=')) || null);
    }
    await page.evaluate(() => { try { document.getElementById('movie_player').pauseVideo(); } catch (e) {} });
    if (url) {
      const text = await grab(url);
      const lang = new URL(url).searchParams.get('lang') || info.best.lang;
      if (text.trim()) return { ok: true, text, language: lang, via: 'player' };
    }
  }
  // 3) 폴백: "스크립트 표시" 패널 읽기
  await page.evaluate(() => {
    const expand = document.querySelector('#description-inner #expand, tp-yt-paper-button#expand');
    if (expand) expand.click();
  });
  await wait(800);
  await page.evaluate(() => {
    const btn = [...document.querySelectorAll(
      'ytd-video-description-transcript-section-renderer button, button'
    )].find((b) => /transcript|스크립트/i.test(b.getAttribute('aria-label') || b.textContent || ''));
    if (btn) btn.click();
  });
  for (let i = 0; i < 20; i++) {
    const has = await page.evaluate(() => !!document.querySelector('ytd-transcript-segment-renderer'));
    if (has) break;
    await wait(500);
  }
  const text = await page.evaluate(() => [...document.querySelectorAll('ytd-transcript-segment-renderer')]
    .map((s) => (s.querySelector('.segment-text') || s).textContent.replace(/\s+/g, ' ').trim())
    .filter(Boolean)
    .join('\n'));
  if (text.trim()) return { ok: true, text, language: null, via: 'panel' };
  return { ok: false, error: '자막 트랙과 스크립트 패널을 모두 찾지 못했습니다' };
}
try {
  const r = await main();
  if (r.ok && r.text) {
    // 긴 출력이 한 줄로 나가면 잘리거나 섞일 수 있어 나눠서 출력한다
    const CHUNK = 8000;
    const n = Math.ceil(r.text.length / CHUNK);
    for (let i = 0; i < n; i++) out({ part: i, data: r.text.slice(i * CHUNK, (i + 1) * CHUNK) });
    out({ ok: true, parts: n, language: r.language, via: r.via });
  } else {
    out(r);
  }
} catch (e) {
  out({ ok: false, error: String((e && e.message) || e) });
} finally {
  try { if (page) await page.close(); } catch (e) {}
}
"""


class AsideUnplayableError(TranscriptError):
    """창 종류 때문에 재생할 수 없음 (예: 회원 전용을 시크릿 창에서 열었을 때)."""


class AsideUnavailableError(TranscriptError):
    """aside가 브라우저에 연결하지 못함 (창 없음·시크릿 창 없음 등)."""


# 브라우저 연결 실패를 뜻하는 aside 오류 문구
_NOT_CONNECTED_HINTS = ("not connected to the daemon", "incognito window")


def is_not_connected(output: str) -> bool:
    low = output.lower()
    return any(h in low for h in _NOT_CONNECTED_HINTS)


def build_script(video_id: str) -> str:
    return _SCRIPT_TEMPLATE.replace("__VIDEO_ID__", json.dumps(video_id))


def build_command(aside_bin: str, profile: str | None, *, incognito: bool = True) -> list[str]:
    cmd = [aside_bin, "repl"]
    if incognito:
        cmd.append("--incognito")
    if profile:
        cmd += ["--profile", profile]
    return [*cmd, "--file", "-"]


def parse_output(stdout: str) -> Transcript:
    """aside repl 표준출력에서 결과 JSON을 찾아 Transcript로 변환한다 (순수 함수).

    본문은 `{"part": i, "data": ...}` 줄들로 나뉘어 오고, 마지막 `{"ok": true, "parts": n}` 줄이 결과다.
    (예전 형식처럼 결과 줄에 `text`가 바로 있어도 읽는다.)
    """
    payload: dict | None = None
    parts: dict[int, str] = {}
    for line in stdout.strip().splitlines():
        line = line.strip()
        if not (line.startswith("{") and line.endswith("}")):
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(obj, dict):
            continue
        if "part" in obj and "data" in obj:
            parts[int(obj["part"])] = str(obj["data"])
        elif "ok" in obj:
            payload = obj
    if payload is None:
        raise TranscriptError("aside 출력에서 결과 JSON을 찾지 못했습니다")
    if payload.get("ok") and "parts" in payload:
        n = int(payload["parts"])
        missing = [i for i in range(n) if i not in parts]
        if missing:
            raise TranscriptError(f"aside 출력 일부가 빠졌습니다 ({len(missing)}/{n})")
        payload["text"] = "".join(parts[i] for i in range(n))
    if not payload.get("ok"):
        error = str(payload.get("error") or "알 수 없는 오류")
        if payload.get("unplayable"):
            raise AsideUnplayableError(error)
        if payload.get("pending"):
            raise CaptionsNotReadyError(error)
        raise TranscriptError(error)
    text = str(payload.get("text") or "")
    if not text.strip():
        raise TranscriptError("자막 내용이 비어 있습니다")
    return Transcript(text=text, language=payload.get("language"), method="aside")


class AsideProvider:
    name = "aside"

    def __init__(
        self,
        profile: str | None = None,
        aside_bin: str | None = None,
        *,
        logged_in_fallback: bool | None = None,
        launch_app: bool = True,
    ):
        settings = get_settings()
        self.profile = profile if profile is not None else settings.aside_profile
        self.aside_bin = aside_bin
        self.logged_in_fallback = (
            settings.aside_logged_in if logged_in_fallback is None else logged_in_fallback
        )
        self.launch_app = launch_app
        self._launched = False

    def fetch(self, video_id: str) -> Transcript:
        aside_bin = self.aside_bin or shutil.which("aside")
        if not aside_bin:
            raise TranscriptError("aside CLI를 찾을 수 없습니다 (~/.local/bin/aside)")
        try:
            return self._run(aside_bin, video_id, incognito=True)
        except (AsideUnplayableError, AsideUnavailableError) as e:
            if not self.logged_in_fallback:
                raise
            first = e
        try:
            return self._run(aside_bin, video_id, incognito=False)
        except CaptionsNotReadyError as e:
            raise CaptionsNotReadyError(f"로그인 창: {e}") from e
        except TranscriptError as e:
            raise TranscriptError(f"시크릿 창: {first}; 로그인 창: {e}") from e

    def _run(self, aside_bin: str, video_id: str, *, incognito: bool) -> Transcript:
        proc = self._exec(aside_bin, video_id, incognito)
        out = (proc.stdout or "") + "\n" + (proc.stderr or "")
        if proc.returncode != 0 and is_not_connected(out) and self._launch_once():
            proc = self._exec(aside_bin, video_id, incognito)
            out = (proc.stdout or "") + "\n" + (proc.stderr or "")
        try:
            return parse_output(proc.stdout or "")
        except TranscriptError as e:
            if proc.returncode != 0:
                err = (proc.stderr or proc.stdout or "").strip().splitlines()
                hint = err[-1] if err else f"종료 코드 {proc.returncode}"
                if is_not_connected(out):
                    raise AsideUnavailableError(
                        f"aside 실패: {hint} (Aside 앱에 창이 열려 있어야 합니다)"
                    ) from e
                raise TranscriptError(f"aside 실패: {hint}") from e
            raise

    def _exec(self, aside_bin: str, video_id: str, incognito: bool):
        try:
            return subprocess.run(
                build_command(aside_bin, self.profile, incognito=incognito),
                input=build_script(video_id),
                capture_output=True,
                text=True,
                timeout=ASIDE_TIMEOUT_SEC,
                check=False,
            )
        except subprocess.TimeoutExpired as e:
            raise TranscriptError("aside 실행 시간 초과") from e
        except OSError as e:
            raise TranscriptError(f"aside 실행 실패: {e}") from e

    def _launch_once(self) -> bool:
        """Aside 앱 창을 띄운다 (실행당 한 번). 띄웠으면 True."""
        if not self.launch_app or self._launched or not shutil.which("open"):
            return False
        self._launched = True
        try:
            subprocess.run(["open", "-a", "Aside"], capture_output=True, timeout=15, check=False)
        except (OSError, subprocess.TimeoutExpired):
            return False
        time.sleep(APP_LAUNCH_WAIT_SEC)
        return True
