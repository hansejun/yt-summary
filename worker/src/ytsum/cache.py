"""영상별 중간 결과 캐시: ~/.ytsum/cache/{youtube_video_id}/{metadata,transcript,summary}.json"""

import json
from pathlib import Path
from typing import Any

from ytsum.config import get_settings


class VideoCache:
    def __init__(self, youtube_video_id: str, root: Path | None = None):
        base = root or get_settings().resolved_cache_dir
        self.dir = base / youtube_video_id

    def _path(self, name: str) -> Path:
        return self.dir / f"{name}.json"

    def read(self, name: str) -> dict[str, Any] | None:
        path = self._path(name)
        if not path.exists():
            return None
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return None  # 깨진 캐시는 없는 것으로 취급
        return data if isinstance(data, dict) else None

    def write(self, name: str, data: dict[str, Any]) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        tmp = self._path(name).with_suffix(".tmp")
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(self._path(name))  # 쓰기 도중 끊겨도 깨진 파일이 남지 않게 교체
