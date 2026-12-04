"""자막 프로바이더 테스트: 우선순위, aside 명령/출력 파싱, 폴백 체인 (실제 네트워크·aside 없음)."""

import json
import subprocess

import pytest

from ytsum.transcript import NoCaptionsError, Transcript, TranscriptError, get_transcript
from ytsum.transcript import aside as aside_mod
from ytsum.transcript.base import TranscriptUnavailable, rank_track


def test_트랙_우선순위():
    tracks = [("ja", False), ("en", True), ("ko", True), ("en-US", False), ("ko", False)]
    ordered = sorted(tracks, key=lambda t: rank_track(*t))
    assert ordered == [("ko", False), ("en-US", False), ("ja", False), ("ko", True), ("en", True)]


def test_aside_명령_구성():
    assert aside_mod.build_command("/x/aside", None) == [
        "/x/aside",
        "repl",
        "--incognito",
        "--file",
        "-",
    ]
    assert aside_mod.build_command("/x/aside", "p1") == [
        "/x/aside",
        "repl",
        "--incognito",
        "--profile",
        "p1",
        "--file",
        "-",
    ]


def test_aside_스크립트에_영상ID가_안전하게_들어간다():
    script = aside_mod.build_script('ab"c')
    assert 'const videoId = "ab\\"c";' in script
    assert "__VIDEO_ID__" not in script


def test_aside_출력_파싱():
    payload = json.dumps({"ok": True, "text": "안녕\n하세요", "language": "ko", "via": "track"})
    t = aside_mod.parse_output(f"로그 한 줄\n{payload}\n")
    assert t.method == "aside" and t.language == "ko" and t.text == "안녕\n하세요"


def test_aside_나눠진_출력을_이어붙인다():
    lines = [
        "✔︎ Opened a new tab",
        json.dumps({"part": 1, "data": "하세요"}),
        json.dumps({"part": 0, "data": "안녕\n"}),
        json.dumps({"ok": True, "parts": 2, "language": "ko", "via": "player"}),
        "[ok | 4649ms]",
    ]
    t = aside_mod.parse_output("\n".join(lines))
    assert t.text == "안녕\n하세요" and t.language == "ko"


def test_aside_나눠진_출력이_빠지면_실패():
    out = "\n".join([json.dumps({"part": 0, "data": "a"}), json.dumps({"ok": True, "parts": 2})])
    with pytest.raises(TranscriptError, match="빠졌습니다"):
        aside_mod.parse_output(out)


def test_aside_실패_출력은_TranscriptError():
    with pytest.raises(TranscriptError, match="없"):
        aside_mod.parse_output(json.dumps({"ok": False, "error": "트랙 없음"}))
    with pytest.raises(TranscriptError):
        aside_mod.parse_output("JSON 없음")


class FakeProc:
    def __init__(self, stdout="", stderr="", returncode=0):
        self.stdout, self.stderr, self.returncode = stdout, stderr, returncode


def test_aside_프로바이더가_subprocess로_실행한다(monkeypatch):
    seen = {}

    def fake_run(cmd, **kwargs):
        seen["cmd"], seen["input"] = cmd, kwargs["input"]
        return FakeProc(json.dumps({"ok": True, "text": "본문", "language": "en"}))

    monkeypatch.setattr(aside_mod.subprocess, "run", fake_run)
    out = aside_mod.AsideProvider(profile="p9", aside_bin="/bin/aside").fetch("abcdefghijk")
    assert out.text == "본문"
    assert seen["cmd"][:4] == ["/bin/aside", "repl", "--incognito", "--profile"]
    assert "abcdefghijk" in seen["input"]


def test_aside_비정상_종료는_마지막_오류줄을_알려준다(monkeypatch):
    monkeypatch.setattr(
        aside_mod.subprocess, "run", lambda *a, **k: FakeProc("", "알 수 없는 오류", 1)
    )
    with pytest.raises(TranscriptError, match="알 수 없는 오류"):
        aside_mod.AsideProvider(aside_bin="/bin/aside", launch_app=False).fetch("abcdefghijk")


def test_aside_명령_일반창():
    cmd = aside_mod.build_command("/x/aside", None, incognito=False)
    assert "--incognito" not in cmd and cmd[:2] == ["/x/aside", "repl"]


def test_재생불가_출력은_전용_예외():
    with pytest.raises(aside_mod.AsideUnplayableError):
        aside_mod.parse_output(json.dumps({"ok": False, "unplayable": True, "error": "x"}))


def test_회원전용은_로그인된_일반창으로_다시_시도한다(monkeypatch):
    calls = []

    def fake_run(cmd, **kwargs):
        calls.append(cmd)
        if "--incognito" in cmd:
            return FakeProc(json.dumps({"ok": False, "unplayable": True, "error": "UNPLAYABLE"}))
        return FakeProc(json.dumps({"ok": True, "text": "회원 전용 자막", "language": "ko"}))

    monkeypatch.setattr(aside_mod.subprocess, "run", fake_run)
    out = aside_mod.AsideProvider(aside_bin="/bin/aside", launch_app=False).fetch("abcdefghijk")
    assert out.text == "회원 전용 자막"
    assert ["--incognito" in c for c in calls] == [True, False]


def test_일반창_재시도를_끄면_그대로_실패(monkeypatch):
    monkeypatch.setattr(
        aside_mod.subprocess,
        "run",
        lambda *a, **k: FakeProc(json.dumps({"ok": False, "unplayable": True, "error": "UNPLAYABLE"})),
    )
    p = aside_mod.AsideProvider(aside_bin="/bin/aside", logged_in_fallback=False, launch_app=False)
    with pytest.raises(aside_mod.AsideUnplayableError):
        p.fetch("abcdefghijk")


def test_자막이_없으면_일반창으로_재시도하지_않는다(monkeypatch):
    calls = []

    def fake_run(cmd, **kwargs):
        calls.append(cmd)
        return FakeProc(json.dumps({"ok": False, "error": "자막 트랙과 스크립트 패널을 모두 찾지 못했습니다"}))

    monkeypatch.setattr(aside_mod.subprocess, "run", fake_run)
    with pytest.raises(TranscriptError, match="찾지 못했습니다"):
        aside_mod.AsideProvider(aside_bin="/bin/aside", launch_app=False).fetch("abcdefghijk")
    assert len(calls) == 1


def test_연결이_안_되면_앱을_띄우고_한번_더_시도(monkeypatch):
    calls = []
    not_connected = 'Error: Aside Browser profile ... is not connected to the daemon.'

    def fake_run(cmd, **kwargs):
        calls.append(cmd)
        if cmd[0] == "open":
            return FakeProc()
        if sum(1 for c in calls if c[0] != "open") == 1:
            return FakeProc("", not_connected, 1)
        return FakeProc(json.dumps({"ok": True, "text": "본문", "language": "ko"}))

    monkeypatch.setattr(aside_mod.subprocess, "run", fake_run)
    monkeypatch.setattr(aside_mod.shutil, "which", lambda n: "/usr/bin/" + n)
    monkeypatch.setattr(aside_mod.time, "sleep", lambda s: None)
    out = aside_mod.AsideProvider(aside_bin="/bin/aside").fetch("abcdefghijk")
    assert out.text == "본문"
    assert ["open", "-a", "Aside"] in calls


def test_앱을_띄워도_연결이_안_되면_일반창도_시도하고_사유를_모은다(monkeypatch):
    not_connected = 'is not connected to the daemon'
    monkeypatch.setattr(
        aside_mod.subprocess, "run", lambda cmd, **k: FakeProc("", not_connected, 1)
    )
    monkeypatch.setattr(aside_mod.shutil, "which", lambda n: "/usr/bin/" + n)
    monkeypatch.setattr(aside_mod.time, "sleep", lambda s: None)
    with pytest.raises(TranscriptError, match="시크릿 창: .*로그인 창: .*창이 열려 있어야"):
        aside_mod.AsideProvider(aside_bin="/bin/aside").fetch("abcdefghijk")


def test_aside_타임아웃(monkeypatch):
    def boom(*a, **k):
        raise subprocess.TimeoutExpired("aside", 1)

    monkeypatch.setattr(aside_mod.subprocess, "run", boom)
    with pytest.raises(TranscriptError, match="시간 초과"):
        aside_mod.AsideProvider(aside_bin="/bin/aside").fetch("abcdefghijk")


class StubProvider:
    def __init__(self, name, result):
        self.name, self.result = name, result

    def fetch(self, video_id):
        if isinstance(self.result, Exception):
            raise self.result
        return self.result


def test_체인은_첫_성공을_정리해서_반환한다():
    good = Transcript(text="[음악]\n안녕\n안녕\n반갑습니다", method="caption_auto", language="ko")
    out = get_transcript("x", [StubProvider("a", TranscriptError("실패")), StubProvider("b", good)])
    assert out.text == "안녕 반갑습니다" and out.method == "caption_auto"


def test_모두_실패하면_사유를_모아_던진다():
    providers = [
        StubProvider("library", NoCaptionsError("자막 없음")),
        StubProvider("aside", TranscriptError("연결 안 됨")),
    ]
    with pytest.raises(TranscriptUnavailable) as exc:
        get_transcript("x", providers)
    assert exc.value.reasons == {"library": "자막 없음", "aside": "연결 안 됨"}
    assert exc.value.no_captions is True
    assert "library" in str(exc.value) and "aside" in str(exc.value)


def test_자막_미생성_출력은_보류_예외():
    with pytest.raises(aside_mod.CaptionsNotReadyError):
        aside_mod.parse_output(json.dumps({"ok": False, "pending": True, "error": "처리 중"}))


def test_로그인창에서_자막_미생성이면_보류_예외를_유지한다(monkeypatch):
    def fake_run(cmd, **kwargs):
        if "--incognito" in cmd:
            return FakeProc(json.dumps({"ok": False, "unplayable": True, "error": "UNPLAYABLE"}))
        return FakeProc(json.dumps({"ok": False, "pending": True, "error": "처리 중"}))

    monkeypatch.setattr(aside_mod.subprocess, "run", fake_run)
    with pytest.raises(aside_mod.CaptionsNotReadyError, match="로그인 창"):
        aside_mod.AsideProvider(aside_bin="/bin/aside", launch_app=False).fetch("abcdefghijk")


def test_자막_미생성은_no_captions보다_우선한다():
    from ytsum.transcript import CaptionsNotReadyError

    class P:
        def __init__(self, name, err):
            self.name, self.err = name, err

        def fetch(self, vid):
            raise self.err

    with pytest.raises(TranscriptUnavailable) as ei:
        get_transcript(
            "abcdefghijk",
            [P("library", NoCaptionsError("없음")), P("aside", CaptionsNotReadyError("처리 중"))],
        )
    assert ei.value.not_ready and not ei.value.no_captions
