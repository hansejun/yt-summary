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


def test_aside_비정상_종료는_안내_메시지(monkeypatch):
    monkeypatch.setattr(
        aside_mod.subprocess, "run", lambda *a, **k: FakeProc("", "browser not connected", 1)
    )
    with pytest.raises(TranscriptError, match="시크릿 창"):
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
