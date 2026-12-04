"""ytsum 설정 로딩. 값은 ~/.ytsum/.env 또는 환경 변수(YTSUM_*)에서 읽는다. 모두 기본값이 있어 설정 없이도 동작한다."""

from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

CONFIG_DIR = Path.home() / ".ytsum"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="YTSUM_",
        env_file=CONFIG_DIR / ".env",
        extra="ignore",
    )

    database_url: str | None = (
        None  # Supabase Postgres 연결 문자열 (YTSUM_DATABASE_URL, Session pooler)
    )
    cache_dir: Path = CONFIG_DIR / "cache"
    config_path: Path = CONFIG_DIR / "config.json"  # intake 토큰 등 (ytsum intake-token이 읽음)
    claude_model: str = "opus"
    claude_timeout_sec: int = 900  # claude -p 1회 호출 제한 시간
    aside_profile: str | None = None  # Aside 브라우저 프로필 ID (선택)
    # 시크릿 창에서 재생 불가(회원 전용 등)·사용 불가면 로그인된 일반 창으로 재시도
    aside_logged_in: bool = True

    @property
    def resolved_config_path(self) -> Path:
        return self.config_path.expanduser()

    @property
    def resolved_cache_dir(self) -> Path:
        return self.cache_dir.expanduser()


# 이전 로컬 SQLite 파일 위치 (migrate-sqlite의 기본 입력)
LEGACY_DB_PATH = CONFIG_DIR / "ytsum.db"


@lru_cache
def get_settings() -> Settings:
    return Settings()
