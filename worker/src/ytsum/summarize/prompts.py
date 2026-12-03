"""프롬프트 로더. 설치 방식(wheel / `uv tool install -e`)에 관계없이 prompts/*.md를 찾는다."""

from functools import cache
from importlib.resources import files
from pathlib import Path


def _prompts_dir() -> Path:
    # 1) wheel 빌드 시 ytsum/prompts 로 포함된 경우
    packaged = Path(str(files("ytsum").joinpath("prompts")))
    if packaged.is_dir():
        return packaged
    # 2) editable/소스 실행: worker/prompts (src/ytsum/summarize/prompts.py 기준 3단계 위)
    return Path(__file__).resolve().parents[3] / "prompts"


@cache
def load_prompt(name: str) -> str:
    """prompts/{name}.md 내용을 반환한다."""
    return (_prompts_dir() / f"{name}.md").read_text(encoding="utf-8").strip()
