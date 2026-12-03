"""Aside 브라우저 CLI(`aside repl`) 기반 자막 폴백 프로바이더.

주의: Aside 앱에 시크릿 창이 열려 있고 브라우저가 연결돼 있어야 동작한다.
"""

import json
import shutil
import subprocess

from ytsum.config import get_settings
from ytsum.transcript.base import Transcript, TranscriptError

ASIDE_TIMEOUT_SEC = 130  # aside repl 자체 제한(120초)보다 약간 길게

# 페이지 컨텍스트에서 실행할 JS. __VIDEO_ID__ 자리에 JSON 문자열 리터럴을 넣는다.
# 결과는 JSON 한 줄로만 출력한다: {"ok":true,"text":...,"language":...,"via":"track|panel"}
_SCRIPT_TEMPLATE = r"""
const videoId = __VIDEO_ID__;
const out = (o) => console.log(JSON.stringify(o));
let page;
try {
  page = await openTab('https://www.youtube.com/watch?v=' + videoId);
  const result = await page.evaluate(async () => {
    const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
    for (let i = 0; i < 40 && !window.ytInitialPlayerResponse; i++) await sleep(500);
    const resp = window.ytInitialPlayerResponse;
    const tracks = resp?.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
    const rank = (t) => {
      const base = (t.languageCode || '').toLowerCase().split('-')[0];
      const lang = base === 'ko' ? 0 : base === 'en' ? 1 : 2;
      return (t.kind === 'asr' ? 3 : 0) + lang;
    };
    if (tracks.length) {
      const best = [...tracks].sort((a, b) => rank(a) - rank(b))[0];
      try {
        const r = await fetch(best.baseUrl + '&fmt=json3');
        const j = await r.json();
        const text = (j.events || [])
          .filter((e) => e.segs)
          .map((e) => e.segs.map((s) => s.utf8 || '').join('').trim())
          .filter(Boolean)
          .join('\n');
        if (text.trim()) {
          return { ok: true, text, language: best.languageCode, via: 'track' };
        }
      } catch (e) { /* 패널 방식으로 폴백 */ }
    }
    // 폴백: "스크립트 표시" 패널 읽기
    const expand = document.querySelector('#description-inner #expand, tp-yt-paper-button#expand');
    if (expand) expand.click();
    await sleep(800);
    const btn = [...document.querySelectorAll(
      'ytd-video-description-transcript-section-renderer button, button'
    )].find((b) => /transcript|스크립트/i.test(b.getAttribute('aria-label') || b.textContent || ''));
    if (btn) btn.click();
    for (let i = 0; i < 20; i++) {
      if (document.querySelector('ytd-transcript-segment-renderer')) break;
      await sleep(500);
    }
    const segs = [...document.querySelectorAll('ytd-transcript-segment-renderer')];
    const text = segs
      .map((s) => (s.querySelector('.segment-text') || s).textContent.replace(/\s+/g, ' ').trim())
      .filter(Boolean)
      .join('\n');
    if (text.trim()) return { ok: true, text, language: null, via: 'panel' };
    return { ok: false, error: '자막 트랙과 스크립트 패널을 모두 찾지 못했습니다' };
  });
  out(result);
} catch (e) {
  out({ ok: false, error: String((e && e.message) || e) });
} finally {
  try { if (page) await page.close(); } catch (e) {}
}
"""


def build_script(video_id: str) -> str:
    return _SCRIPT_TEMPLATE.replace("__VIDEO_ID__", json.dumps(video_id))


def build_command(aside_bin: str, profile: str | None) -> list[str]:
    cmd = [aside_bin, "repl", "--incognito"]
    if profile:
        cmd += ["--profile", profile]
    return [*cmd, "--file", "-"]


def parse_output(stdout: str) -> Transcript:
    """aside repl 표준출력에서 결과 JSON 한 줄을 찾아 Transcript로 변환한다 (순수 함수)."""
    payload: dict | None = None
    for line in reversed(stdout.strip().splitlines()):
        line = line.strip()
        if line.startswith("{") and line.endswith("}"):
            try:
                payload = json.loads(line)
                break
            except json.JSONDecodeError:
                continue
    if payload is None:
        raise TranscriptError("aside 출력에서 결과 JSON을 찾지 못했습니다")
    if not payload.get("ok"):
        raise TranscriptError(str(payload.get("error") or "알 수 없는 오류"))
    text = str(payload.get("text") or "")
    if not text.strip():
        raise TranscriptError("자막 내용이 비어 있습니다")
    return Transcript(text=text, language=payload.get("language"), method="aside")


class AsideProvider:
    name = "aside"

    def __init__(self, profile: str | None = None, aside_bin: str | None = None):
        self.profile = profile if profile is not None else get_settings().aside_profile
        self.aside_bin = aside_bin

    def fetch(self, video_id: str) -> Transcript:
        aside_bin = self.aside_bin or shutil.which("aside")
        if not aside_bin:
            raise TranscriptError("aside CLI를 찾을 수 없습니다 (~/.local/bin/aside)")
        try:
            proc = subprocess.run(
                build_command(aside_bin, self.profile),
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

        try:
            return parse_output(proc.stdout)
        except TranscriptError as e:
            if proc.returncode != 0:
                err = (proc.stderr or proc.stdout).strip().splitlines()
                hint = err[-1] if err else f"종료 코드 {proc.returncode}"
                raise TranscriptError(
                    f"aside 실패: {hint} (Aside 앱에 시크릿 창이 열려 있어야 합니다)"
                ) from e
            raise
