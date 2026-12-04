"""자막 공통 타입: Transcript 모델, 오류, TranscriptProvider 프로토콜."""

from typing import Literal, Protocol

from pydantic import BaseModel

TranscriptMethod = Literal["caption_manual", "caption_auto", "aside"]


class Transcript(BaseModel):
    text: str
    language: str | None = None
    method: TranscriptMethod


class TranscriptError(Exception):
    """프로바이더 하나가 자막을 가져오지 못했을 때."""


class NoCaptionsError(TranscriptError):
    """영상에 자막이 확실히 없을 때 (자막 비활성화/트랙 없음). 일시적 실패와 구분한다."""


class CaptionsNotReadyError(TranscriptError):
    """라이브 다시보기를 YouTube가 아직 처리 중이라 자막 트랙이 없을 때 (나중에 다시 시도 — 보류)."""


class TranscriptUnavailable(Exception):
    """모든 프로바이더가 실패했을 때. reasons에 프로바이더별 사유를 담는다.

    no_captions가 True면 일시적 실패가 아니라 자막이 정말 없는 영상이다.
    not_ready가 True면 자막이 아직 만들어지지 않은 라이브 다시보기다 (보류 후 재시도).
    """

    def __init__(
        self, reasons: dict[str, str], no_captions: bool = False, not_ready: bool = False
    ):
        self.reasons = reasons
        self.no_captions = no_captions and not not_ready
        self.not_ready = not_ready
        detail = "; ".join(f"{name}: {why}" for name, why in reasons.items())
        super().__init__(f"자막을 가져올 수 없습니다 ({detail})")


class TranscriptProvider(Protocol):
    name: str

    def fetch(self, video_id: str) -> Transcript:
        """자막을 가져온다. 실패하면 TranscriptError를 던진다."""
        ...


# 언어 선호 순서: 한국어 → 영어 → 그 외 (자막 원문 언어는 유지, 요약만 한국어)
PREFERRED_LANGUAGES = ("ko", "en")


def rank_track(language_code: str, is_generated: bool) -> int:
    """자막 트랙 우선순위 (작을수록 먼저). 수동 ko/en/any → 자동 ko/en/any."""
    base = language_code.lower().split("-")[0]
    lang_rank = PREFERRED_LANGUAGES.index(base) if base in PREFERRED_LANGUAGES else 2
    return (3 if is_generated else 0) + lang_rank
