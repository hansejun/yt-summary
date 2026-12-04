"""자막 추출: 라이브러리 → Aside 폴백 체인."""

from collections.abc import Sequence

from ytsum.transcript.aside import AsideProvider
from ytsum.transcript.base import (
    CaptionsNotReadyError,
    NoCaptionsError,
    Transcript,
    TranscriptError,
    TranscriptProvider,
    TranscriptUnavailable,
)
from ytsum.transcript.clean import clean_transcript
from ytsum.transcript.library import LibraryProvider


def default_providers() -> list[TranscriptProvider]:
    return [LibraryProvider(), AsideProvider()]


def get_transcript(
    video_id: str, providers: Sequence[TranscriptProvider] | None = None
) -> Transcript:
    """프로바이더를 순서대로 시도하고, 정리된(clean) 자막을 반환한다.

    모두 실패하면 프로바이더별 사유를 담은 TranscriptUnavailable을 던진다.
    """
    reasons: dict[str, str] = {}
    no_captions = False
    not_ready = False
    for provider in providers if providers is not None else default_providers():
        try:
            raw = provider.fetch(video_id)
        except TranscriptError as e:
            reasons[provider.name] = str(e)
            no_captions = no_captions or isinstance(e, NoCaptionsError)
            not_ready = not_ready or isinstance(e, CaptionsNotReadyError)
            continue
        cleaned = clean_transcript(raw.text)
        if not cleaned:
            reasons[provider.name] = "정리 후 자막이 비어 있습니다"
            continue
        return raw.model_copy(update={"text": cleaned})
    raise TranscriptUnavailable(reasons, no_captions=no_captions, not_ready=not_ready)


__all__ = [
    "AsideProvider",
    "CaptionsNotReadyError",
    "LibraryProvider",
    "NoCaptionsError",
    "Transcript",
    "TranscriptError",
    "TranscriptProvider",
    "TranscriptUnavailable",
    "clean_transcript",
    "get_transcript",
]
