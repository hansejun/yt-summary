"""API 토큰 관리와 Bearer 인증. 토큰은 ~/.ytsum/config.json의 `api_token`에 둔다."""

import json
import os
import secrets
from pathlib import Path
from typing import Any

from fastapi import Request

from ytsum.api.errors import ApiError


def _read_config(path: Path) -> dict[str, Any]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (FileNotFoundError, ValueError):
        return {}
    return data if isinstance(data, dict) else {}


def _write_config(path: Path, data: dict[str, Any]) -> None:
    """0600 권한으로 원자적으로 쓴다 (토큰이 다른 사용자에게 읽히지 않게)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.chmod(tmp, 0o600)
    tmp.replace(path)


def load_or_create_token(path: Path, *, rotate: bool = False) -> str:
    """저장된 토큰을 읽는다. 없거나 rotate면 새로 만들어 저장한다."""
    data = _read_config(path)
    token = data.get("api_token")
    if rotate or not isinstance(token, str) or not token:
        token = secrets.token_urlsafe(24)
        data["api_token"] = token
        _write_config(path, data)
    elif path.stat().st_mode & 0o077:  # 예전에 느슨한 권한으로 만들어졌다면 조인다
        os.chmod(path, 0o600)
    return token


def require_token(request: Request) -> None:
    """`Authorization: Bearer <token>` 검사 (상수 시간 비교). /health 외 모든 라우터에 건다."""
    header = request.headers.get("authorization", "")
    scheme, _, supplied = header.partition(" ")
    expected: str = request.app.state.token
    if scheme.lower() != "bearer" or not secrets.compare_digest(
        supplied.strip().encode(), expected.encode()
    ):
        raise ApiError(
            401,
            "unauthorized",
            "인증에 실패했습니다. 토큰을 확인해 주세요.",
            headers={"WWW-Authenticate": "Bearer"},
        )
