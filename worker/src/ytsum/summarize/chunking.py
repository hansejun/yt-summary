"""긴 자막 분할. 설명란 챕터가 있으면 챕터 경계를 우선하고, 없으면 길이로 나눈다."""

import itertools
import math
import re
from dataclasses import dataclass

# 한국어/영어 혼합 자막 기준 보수적 추정 (글자 수 / 2.5)
CHARS_PER_TOKEN = 2.5
SINGLE_PASS_MAX_TOKENS = 150_000  # 이보다 길면 분할 요약
CHUNK_TARGET_TOKENS = 100_000
OVERLAP_CHARS = 1_500

_CHAPTER_RE = re.compile(
    r"^\s*[\(\[]?(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[\)\]]?\s*[-–—:.\]|]*\s*(.+?)\s*$", re.MULTILINE
)


@dataclass(frozen=True)
class Chapter:
    start_sec: int
    title: str


@dataclass(frozen=True)
class Chunk:
    index: int
    text: str
    title: str | None = None


def estimate_tokens(text: str) -> int:
    return math.ceil(len(text) / CHARS_PER_TOKEN)


def needs_split(text: str, max_tokens: int = SINGLE_PASS_MAX_TOKENS) -> bool:
    return estimate_tokens(text) > max_tokens


def parse_chapters(description: str) -> list[Chapter]:
    """설명란의 `00:00 제목` / `1:02:03 제목` 줄에서 챕터를 추출한다.

    시작 시각이 0초부터 오름차순이고 3개 이상일 때만 챕터로 인정한다 (YouTube 규칙과 동일).
    """
    chapters: list[Chapter] = []
    for m in _CHAPTER_RE.finditer(description or ""):
        hours, minutes, seconds, title = m.groups()
        start = int(hours or 0) * 3600 + int(minutes) * 60 + int(seconds)
        if chapters and start <= chapters[-1].start_sec:
            return []
        chapters.append(Chapter(start, title))
    if len(chapters) < 3 or chapters[0].start_sec != 0:
        return []
    return chapters


def _split_long(text: str, max_chars: int, overlap: int) -> list[str]:
    """문단 경계에서 max_chars 이하로 자르고, 이전 조각의 끝 overlap 글자를 다음 조각 앞에 붙인다."""
    if len(text) <= max_chars:
        return [text]
    paragraphs = text.split("\n\n")
    pieces: list[str] = []
    buf = ""
    for para in paragraphs:
        # 문단 하나가 한도를 넘으면 공백 기준으로 강제 분할
        while len(para) > max_chars:
            cut = para.rfind(" ", 0, max_chars)
            cut = cut if cut > 0 else max_chars
            if buf:
                pieces.append(buf)
                buf = ""
            pieces.append(para[:cut])
            para = para[cut:].lstrip()
        if buf and len(buf) + len(para) + 2 > max_chars:
            pieces.append(buf)
            buf = para
        else:
            buf = f"{buf}\n\n{para}" if buf else para
    if buf:
        pieces.append(buf)

    if overlap <= 0:
        return pieces
    result = [pieces[0]]
    for prev, cur in itertools.pairwise(pieces):
        tail = prev[-overlap:]
        tail = tail[tail.find(" ") + 1 :] if " " in tail else tail
        result.append(f"{tail}\n\n{cur}")
    return result


def _chapter_segments(
    text: str, chapters: list[Chapter], duration_sec: int
) -> list[tuple[str, str]]:
    """챕터 시작 시각을 글자 위치로 환산(길이에 비례)해 (제목, 본문) 구간으로 나눈다.

    자막에는 타임스탬프가 없으므로 비례 추정이며, 가까운 문단 경계로 맞춘다.
    """
    boundaries: list[int] = []
    for ch in chapters:
        pos = int(len(text) * min(ch.start_sec / duration_sec, 1.0))
        snap = text.rfind("\n\n", 0, pos)
        boundaries.append(0 if ch.start_sec == 0 else max(snap + 2 if snap >= 0 else pos, 0))
    boundaries.append(len(text))
    segments = []
    for ch, start, end in zip(chapters, boundaries, boundaries[1:], strict=False):
        body = text[start:end].strip()
        if body:
            segments.append((ch.title, body))
    return segments


def split_transcript(
    text: str,
    *,
    duration_sec: int | None = None,
    description: str = "",
    target_tokens: int = CHUNK_TARGET_TOKENS,
    overlap_chars: int = OVERLAP_CHARS,
) -> list[Chunk]:
    """긴 자막을 요약 가능한 조각으로 나눈다. 챕터가 있고 길이를 알면 챕터 경계 우선."""
    max_chars = int(target_tokens * CHARS_PER_TOKEN)
    chapters = parse_chapters(description) if duration_sec else []

    if chapters and duration_sec:
        segments = _chapter_segments(text, chapters, duration_sec)
        chunks: list[Chunk] = []
        buf_titles: list[str] = []
        buf_text = ""
        for title, body in segments:
            if len(body) > max_chars:  # 챕터 하나가 너무 길면 길이로 다시 분할
                if buf_text:
                    chunks.append(Chunk(len(chunks), buf_text, " / ".join(buf_titles)))
                    buf_titles, buf_text = [], ""
                for i, piece in enumerate(_split_long(body, max_chars, overlap_chars), 1):
                    chunks.append(Chunk(len(chunks), piece, f"{title} ({i})"))
                continue
            if buf_text and len(buf_text) + len(body) + 2 > max_chars:
                chunks.append(Chunk(len(chunks), buf_text, " / ".join(buf_titles)))
                buf_titles, buf_text = [], ""
            buf_titles.append(title)
            buf_text = (
                f"## {title}\n\n{body}" if not buf_text else f"{buf_text}\n\n## {title}\n\n{body}"
            )
        if buf_text:
            chunks.append(Chunk(len(chunks), buf_text, " / ".join(buf_titles)))
        return chunks

    return [Chunk(i, piece) for i, piece in enumerate(_split_long(text, max_chars, overlap_chars))]
