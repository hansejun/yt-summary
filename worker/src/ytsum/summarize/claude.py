"""Claude Code CLI(`claude -p`) 실행기. 구독 요금제로 동작하며 API 키는 쓰지 않는다."""

import json
import logging
import os
import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass, field
from typing import Any

from pydantic import BaseModel, ValidationError

from ytsum.config import get_settings

logger = logging.getLogger(__name__)

# 사용량·속도 제한을 가리키는 문구 (is_error 응답의 result 또는 stderr에서 탐지)
_LIMIT_RE = re.compile(
    r"usage limit|rate.?limit|limit reached|hit your limit|too many requests|quota|"
    r"\b429\b|사용량 한도|한도에 도달",
    re.IGNORECASE,
)


class ClaudeError(Exception):
    """claude -p 호출 실패."""


class UsageLimitError(ClaudeError):
    """구독 사용량/속도 한도에 걸렸을 때. 배치는 즉시 중단하고 남은 영상은 대기 상태로 둔다."""


class SummaryValidationError(ClaudeError):
    """structured_output이 스키마 검증을 통과하지 못했을 때 (재시도 후에도)."""


@dataclass
class ClaudeResponse:
    result: str = ""
    structured_output: Any = None
    duration_ms: int | None = None
    model: str | None = None
    raw: dict = field(default_factory=dict)
    # 권한 거부된 도구 이름 목록 (비어 있지 않으면 웹 보충 등이 실제로 동작하지 않은 것)
    permission_denials: list[str] = field(default_factory=list)


def is_usage_limit_text(text: str) -> bool:
    return bool(_LIMIT_RE.search(text or ""))


def build_command(
    claude_bin: str,
    *,
    model: str,
    system_prompt: str,
    tools: str = "",
    json_schema: dict | None = None,
) -> list[str]:
    """`claude -p` 인자 목록 (프롬프트 본문은 stdin으로 전달).

    --tools ""는 모든 도구 비활성화, L3 보충 단계에서는 "WebSearch,WebFetch"를 넘긴다.
    headless -p 모드에서는 --tools만으로는 권한 거부되므로 --allowedTools도 함께 전달한다.
    시스템 프롬프트는 수 KB 수준이라 --system-prompt 인자로 직접 전달한다.
    """
    cmd = [
        claude_bin,
        "-p",
        "--model",
        model,
        "--tools",
        tools,
        "--no-session-persistence",
        "--output-format",
        "json",
        "--system-prompt",
        system_prompt,
    ]
    if tools:
        cmd += ["--allowedTools", tools]
    if json_schema is not None:
        cmd += ["--json-schema", json.dumps(json_schema, ensure_ascii=False, separators=(",", ":"))]
    return cmd


def extract_permission_denials(data: dict) -> list[str]:
    """응답의 permission_denials에서 거부된 도구 이름만 뽑는다 (형식이 달라도 예외 없이)."""
    denials = data.get("permission_denials")
    if not isinstance(denials, list):
        return []
    names: list[str] = []
    for d in denials:
        name = d.get("tool_name") if isinstance(d, dict) else d
        names.append(str(name))
    return names


def parse_response(stdout: str) -> dict:
    """`--output-format json` 표준출력을 result 객체 dict로 파싱한다."""
    data = json.loads(stdout)
    if isinstance(data, list):  # 이벤트 배열로 나오는 경우 마지막 result 이벤트 사용
        results = [d for d in data if isinstance(d, dict) and d.get("type") == "result"]
        if not results:
            raise ValueError("result 이벤트가 없습니다")
        data = results[-1]
    if not isinstance(data, dict):
        raise TypeError("예상치 못한 출력 형식")
    return data


def run_claude(
    prompt: str,
    *,
    system_prompt: str,
    model: str | None = None,
    tools: str = "",
    json_schema: dict | None = None,
    timeout: int | None = None,
) -> ClaudeResponse:
    """claude -p를 한 번 실행한다. 실패는 ClaudeError, 한도 초과는 UsageLimitError."""
    settings = get_settings()
    # 사용자 셸의 `claude`는 zsh 함수 래퍼이므로 실제 바이너리를 직접 호출한다
    claude_bin = shutil.which("claude")
    if not claude_bin:
        raise ClaudeError("claude CLI를 PATH에서 찾을 수 없습니다")

    cmd = build_command(
        claude_bin,
        model=model or settings.claude_model,
        system_prompt=system_prompt,
        tools=tools,
        json_schema=json_schema,
    )
    env = {k: v for k, v in os.environ.items() if k != "ANTHROPIC_API_KEY"}  # 구독 요금제 강제

    try:
        # 프로젝트 CLAUDE.md 등이 섞이지 않도록 빈 임시 디렉터리에서 실행
        with tempfile.TemporaryDirectory(prefix="ytsum-claude-") as cwd:
            proc = subprocess.run(
                cmd,
                input=prompt,
                capture_output=True,
                text=True,
                timeout=timeout or settings.claude_timeout_sec,
                cwd=cwd,
                env=env,
                check=False,
            )
    except subprocess.TimeoutExpired as e:
        raise ClaudeError(f"claude 실행 시간 초과 ({e.timeout:.0f}초)") from e
    except OSError as e:
        raise ClaudeError(f"claude 실행 실패: {e}") from e

    try:
        data = parse_response(proc.stdout)
    except (ValueError, TypeError):
        message = (proc.stderr or proc.stdout or "").strip()
        if is_usage_limit_text(message):
            raise UsageLimitError(message[:300]) from None
        raise ClaudeError(
            f"claude 출력을 해석할 수 없습니다 (종료 코드 {proc.returncode}): {message[:300]}"
        ) from None

    result_text = str(data.get("result") or "")
    if data.get("is_error") or proc.returncode != 0:
        detail = result_text or (proc.stderr or "").strip() or str(data.get("subtype") or "")
        if is_usage_limit_text(f"{detail}\n{proc.stderr}"):
            raise UsageLimitError(detail[:300])
        raise ClaudeError(f"claude 오류 ({data.get('subtype') or proc.returncode}): {detail[:300]}")

    usage = data.get("modelUsage")
    model_name = next(iter(usage)) if isinstance(usage, dict) and usage else None
    denials = extract_permission_denials(data)
    if denials:
        logger.warning("claude 도구 권한 거부됨: %s", ", ".join(sorted(set(denials))))
    return ClaudeResponse(
        result=result_text,
        structured_output=data.get("structured_output"),
        duration_ms=data.get("duration_ms"),
        model=model_name,
        raw=data,
        permission_denials=denials,
    )


def run_structured[T: BaseModel](
    prompt: str,
    *,
    system_prompt: str,
    schema_model: type[T],
    json_schema: dict,
    model: str | None = None,
    tools: str = "",
    timeout: int | None = None,
    max_attempts: int = 2,
) -> tuple[T, ClaudeResponse]:
    """구조화 출력을 pydantic으로 검증한다. 검증 실패 시 1회 재시도한다."""
    last_error: Exception | None = None
    for _ in range(max_attempts):
        resp = run_claude(
            prompt,
            system_prompt=system_prompt,
            model=model,
            tools=tools,
            json_schema=json_schema,
            timeout=timeout,
        )
        try:
            if resp.structured_output is None:
                raise ValueError("structured_output이 비어 있습니다")
            return schema_model.model_validate(resp.structured_output), resp
        except (ValidationError, ValueError) as e:
            last_error = e
    raise SummaryValidationError(f"요약 결과 검증 실패: {last_error}")
