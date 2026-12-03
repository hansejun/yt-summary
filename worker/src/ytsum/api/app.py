"""FastAPI 앱 팩토리. 테스트에서는 settings/repo_factory/token/preview를 주입한다."""

import logging
from importlib.metadata import PackageNotFoundError, version

from fastapi import Depends, FastAPI

from ytsum.api.auth import load_or_create_token, require_token
from ytsum.api.deps import RepoFactory, default_repo_factory
from ytsum.api.errors import install_error_handlers
from ytsum.api.routers import channels, queue, summaries
from ytsum.api.schemas import Health
from ytsum.config import Settings, get_settings
from ytsum.services.queue import PreviewFn


def _package_version() -> str:
    try:
        return version("ytsum")
    except PackageNotFoundError:
        return "0.0.0"


def create_app(
    settings: Settings | None = None,
    repo_factory: RepoFactory | None = None,
    *,
    token: str | None = None,
    preview: PreviewFn | None = None,
) -> FastAPI:
    settings = settings or get_settings()
    app = FastAPI(title="ytsum API", version=_package_version(), docs_url=None, redoc_url=None)
    app.state.token = token or load_or_create_token(settings.resolved_config_path)
    app.state.repo_factory = repo_factory or default_repo_factory(settings)
    app.state.preview = preview  # None이면 실제 oEmbed 조회

    install_error_handlers(app)

    @app.get("/health", tags=["health"])
    def health() -> Health:
        return Health(version=_package_version())

    auth = [Depends(require_token)]
    app.include_router(summaries.router, dependencies=auth)
    app.include_router(queue.router, dependencies=auth)
    app.include_router(channels.router, dependencies=auth)
    return app


def create_default_app() -> FastAPI:
    """uvicorn --factory 진입점."""
    logging.getLogger("ytsum.api").setLevel(logging.INFO)
    return create_app()
