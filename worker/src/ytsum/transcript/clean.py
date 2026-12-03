"""자막 텍스트 정리: 효과음 태그 제거, 공백 정리, 자동 자막의 중복 제거, 문단 병합."""

import html
import re

# [음악], [Music], [박수], [Applause] 같은 대괄호 태그 (숫자로 시작하면 각주로 보고 유지)
_TAG_RE = re.compile(r"\[[^\W\d_][^\[\]\n]{0,24}\]")
_NOTE_RE = re.compile(r"♪[^♪\n]*♪|[♪♫]+")
_SPEAKER_RE = re.compile(r">>+\s*")
_WS_RE = re.compile(r"\s+")
# 같은 어구(1~6단어)가 3번 이상 연속 반복되면 한 번으로 줄임
_REPEAT_RE = re.compile(r"(?<!\S)(\S+(?:\s+\S+){0,5}?)(?:\s+\1(?!\S)){2,}")

PARAGRAPH_TARGET_CHARS = 500


def _normalize_line(line: str) -> str:
    line = html.unescape(line)
    line = _TAG_RE.sub(" ", line)
    line = _NOTE_RE.sub(" ", line)
    line = _SPEAKER_RE.sub("", line)
    return _WS_RE.sub(" ", line).strip()


def _dedupe_lines(lines: list[str]) -> list[str]:
    """연속된 동일 줄, 그리고 롤링 자막(앞 줄을 포함하며 이어지는 줄)을 하나로 합친다."""
    result: list[str] = []
    for line in lines:
        if not result:
            result.append(line)
            continue
        prev = result[-1]
        if line == prev or prev.endswith(line):
            continue
        if line.startswith(prev):
            result[-1] = line  # 롤링: 이전 줄이 현재 줄의 앞부분
            continue
        result.append(line)
    return result


def _merge_paragraphs(lines: list[str]) -> list[str]:
    paragraphs: list[str] = []
    current: list[str] = []
    size = 0
    for line in lines:
        current.append(line)
        size += len(line) + 1
        ends_sentence = line.endswith((".", "?", "!", "。", "…", "다", "요"))
        if size >= PARAGRAPH_TARGET_CHARS and (ends_sentence or size >= PARAGRAPH_TARGET_CHARS * 2):
            paragraphs.append(" ".join(current))
            current, size = [], 0
    if current:
        paragraphs.append(" ".join(current))
    return paragraphs


def clean_transcript(text: str) -> str:
    """원본 자막 텍스트를 요약 입력용으로 정리한다. 문단은 빈 줄로 구분한다."""
    lines = [_normalize_line(raw) for raw in text.splitlines()]
    lines = [line for line in lines if line]
    lines = _dedupe_lines(lines)
    lines = [_REPEAT_RE.sub(r"\1", line) for line in lines]
    return "\n\n".join(_merge_paragraphs(lines))
