"""claude -p 실행기 테스트 (가짜 subprocess, 실제 claude 호출 없음)."""

import json

import pytest

from ytsum.summarize import claude as claude_mod
from ytsum.summarize.models import SummaryResult, summary_json_schema

VALID = {
    "tldr": "요약",
    "key_points": ["a", "b", "c"],
    "sections": [{"title": "t", "body": "b"}],
    "keywords": ["k"],
    "content_type": "talk",
    "gaps": [{"reason": "visual_only", "detail": "화면"}],
    "confidence": 1.7,
}


class FakeProc:
    def __init__(self, stdout="", stderr="", returncode=0):
        self.stdout, self.stderr, self.returncode = stdout, stderr, returncode


@pytest.fixture
def fake_claude(monkeypatch):
    calls = []
    queue: list[FakeProc] = []

    def fake_run(cmd, **kwargs):
        calls.append((cmd, kwargs))
        return queue.pop(0)

    monkeypatch.setattr(claude_mod.shutil, "which", lambda name: "/usr/bin/claude")
    monkeypatch.setattr(claude_mod.subprocess, "run", fake_run)
    return calls, queue


def ok(structured=None, result="텍스트", **extra):
    body = {
        "is_error": False,
        "subtype": "success",
        "result": result,
        "structured_output": structured,
        "duration_ms": 1234,
        "modelUsage": {"claude-opus-test": {}},
        **extra,
    }
    return FakeProc(json.dumps(body))


def test_스키마는_strict():
    schema = summary_json_schema()

    def objects(node):
        if isinstance(node, dict):
            if "properties" in node:
                yield node
            for v in node.values():
                yield from objects(v)
        elif isinstance(node, list):
            for v in node:
                yield from objects(v)

    found = list(objects(schema))
    assert len(found) >= 3
    for obj in found:
        assert obj["additionalProperties"] is False
        assert obj["required"] == list(obj["properties"])
    assert set(schema["$defs"]["ContentType"]["enum"]) >= {"tutorial", "live", "other"}


def test_명령_구성():
    cmd = claude_mod.build_command(
        "/c", model="opus", system_prompt="SYS", tools="WebSearch", json_schema={"a": 1}
    )
    assert cmd[:2] == ["/c", "-p"]
    assert cmd[cmd.index("--tools") + 1] == "WebSearch"
    assert "--no-session-persistence" in cmd
    assert cmd[cmd.index("--system-prompt") + 1] == "SYS"
    assert cmd[cmd.index("--json-schema") + 1] == '{"a":1}'
    assert "--json-schema" not in claude_mod.build_command("/c", model="m", system_prompt="s")


def test_tools가_있으면_allowedTools도_전달한다():
    cmd = claude_mod.build_command("/c", model="m", system_prompt="s", tools="WebSearch,WebFetch")
    assert cmd[cmd.index("--tools") + 1] == "WebSearch,WebFetch"
    assert cmd[cmd.index("--allowedTools") + 1] == "WebSearch,WebFetch"


def test_tools가_비면_allowedTools를_넣지_않는다():
    cmd = claude_mod.build_command("/c", model="m", system_prompt="s")
    assert cmd[cmd.index("--tools") + 1] == ""
    assert "--allowedTools" not in cmd


def test_permission_denials를_파싱하고_경고한다(fake_claude, caplog):
    _, queue = fake_claude
    denials = [{"tool_name": "WebSearch", "tool_use_id": "1"}, {"tool_name": "WebFetch"}]
    queue.append(ok(None, permission_denials=denials))
    with caplog.at_level("WARNING", logger=claude_mod.logger.name):
        resp = claude_mod.run_claude("p", system_prompt="s", tools="WebSearch,WebFetch")
    assert resp.permission_denials == ["WebSearch", "WebFetch"]
    assert "WebSearch" in caplog.text


def test_permission_denials가_비면_경고하지_않는다(fake_claude, caplog):
    _, queue = fake_claude
    queue.append(ok(None, permission_denials=[]))
    with caplog.at_level("WARNING", logger=claude_mod.logger.name):
        resp = claude_mod.run_claude("p", system_prompt="s")
    assert resp.permission_denials == [] and not caplog.records


def test_구조화_출력을_검증하고_confidence를_보정한다(fake_claude):
    calls, queue = fake_claude
    queue.append(ok(VALID))
    result, resp = claude_mod.run_structured(
        "본문", system_prompt="s", schema_model=SummaryResult, json_schema=summary_json_schema()
    )
    assert result.confidence == 1.0 and resp.model == "claude-opus-test"
    cmd, kwargs = calls[0]
    assert kwargs["input"] == "본문"
    assert cmd[cmd.index("--tools") + 1] == ""
    assert "ANTHROPIC_API_KEY" not in kwargs["env"]


def test_검증_실패시_한번_재시도(fake_claude):
    calls, queue = fake_claude
    queue += [ok({"tldr": "x"}), ok(VALID)]
    result, _ = claude_mod.run_structured(
        "p", system_prompt="s", schema_model=SummaryResult, json_schema={}
    )
    assert result.tldr == "요약" and len(calls) == 2


def test_재시도도_실패하면_오류(fake_claude):
    _, queue = fake_claude
    queue += [ok({"tldr": "x"}), ok(None)]
    with pytest.raises(claude_mod.SummaryValidationError):
        claude_mod.run_structured(
            "p", system_prompt="s", schema_model=SummaryResult, json_schema={}
        )


def test_사용량_한도를_감지한다(fake_claude):
    _, queue = fake_claude
    body = {"is_error": True, "subtype": "success", "result": "Claude AI usage limit reached|1700"}
    queue.append(FakeProc(json.dumps(body), returncode=1))
    with pytest.raises(claude_mod.UsageLimitError):
        claude_mod.run_claude("p", system_prompt="s")


def test_stderr의_rate_limit도_감지한다(fake_claude):
    _, queue = fake_claude
    queue.append(FakeProc("", "Error: 429 rate limit exceeded", 1))
    with pytest.raises(claude_mod.UsageLimitError):
        claude_mod.run_claude("p", system_prompt="s")


def test_일반_오류는_ClaudeError(fake_claude):
    _, queue = fake_claude
    queue.append(FakeProc(json.dumps({"is_error": True, "result": "boom"}), returncode=1))
    with pytest.raises(claude_mod.ClaudeError) as exc:
        claude_mod.run_claude("p", system_prompt="s")
    assert not isinstance(exc.value, claude_mod.UsageLimitError)
