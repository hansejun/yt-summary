"""오류 응답 봉투 `{"error": {"code", "message"}}`와 예외 핸들러."""

import logging
from typing import Any

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

logger = logging.getLogger("ytsum.api")

_STATUS_CODES = {
    401: ("unauthorized", "인증에 실패했습니다. 토큰을 확인해 주세요."),
    404: ("not_found", "요청한 항목을 찾을 수 없습니다."),
    405: ("invalid_request", "허용되지 않는 요청 방식입니다."),
    409: ("conflict", "현재 상태에서는 처리할 수 없는 요청입니다."),
    422: ("invalid_request", "요청 형식이 올바르지 않습니다."),
}


class ApiError(Exception):
    def __init__(
        self, status: int, code: str, message: str, *, headers: dict[str, str] | None = None
    ) -> None:
        super().__init__(message)
        self.status = status
        self.code = code
        self.message = message
        self.headers = headers


def error_response(
    status: int, code: str, message: str, headers: dict[str, str] | None = None
) -> JSONResponse:
    return JSONResponse(
        {"error": {"code": code, "message": message}}, status_code=status, headers=headers
    )


def _validation_message(errors: list[dict[str, Any]]) -> str:
    parts = []
    for err in errors[:3]:
        loc = ".".join(str(p) for p in err.get("loc", ()) if p not in ("body", "query", "path"))
        parts.append(f"{loc}: {err.get('msg', '')}" if loc else str(err.get("msg", "")))
    return "요청 형식이 올바르지 않습니다. " + "; ".join(parts) if parts else _STATUS_CODES[422][1]


def install_error_handlers(app: FastAPI) -> None:
    @app.exception_handler(ApiError)
    async def _api_error(_: Request, exc: ApiError) -> JSONResponse:
        return error_response(exc.status, exc.code, exc.message, exc.headers)

    @app.exception_handler(StarletteHTTPException)
    async def _http_error(_: Request, exc: StarletteHTTPException) -> JSONResponse:
        code, message = _STATUS_CODES.get(
            exc.status_code, ("internal", "서버 오류가 발생했습니다.")
        )
        return error_response(exc.status_code, code, message, getattr(exc, "headers", None))

    @app.exception_handler(RequestValidationError)
    async def _validation_error(_: Request, exc: RequestValidationError) -> JSONResponse:
        return error_response(
            422, "invalid_request", _validation_message([dict(e) for e in exc.errors()])
        )

    @app.exception_handler(Exception)
    async def _unhandled(_: Request, exc: Exception) -> JSONResponse:
        logger.exception("처리되지 않은 오류", exc_info=exc)
        return error_response(500, "internal", "서버 내부 오류가 발생했습니다.")
