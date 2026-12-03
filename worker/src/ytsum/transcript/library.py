"""youtube-transcript-api(>=1.0, 인스턴스 API) 기반 자막 프로바이더."""

from youtube_transcript_api import (
    NoTranscriptFound,
    TranscriptsDisabled,
    YouTubeTranscriptApi,
    YouTubeTranscriptApiException,
)

from ytsum.transcript.base import NoCaptionsError, Transcript, TranscriptError, rank_track


class LibraryProvider:
    name = "library"

    def fetch(self, video_id: str) -> Transcript:
        try:
            transcript_list = YouTubeTranscriptApi().list(video_id)
            tracks = list(transcript_list)
            if not tracks:
                raise NoCaptionsError("사용 가능한 자막 트랙이 없습니다")
            # 수동 ko/en/any → 자동 ko/en/any 순으로 가장 앞선 트랙 선택
            best = min(tracks, key=lambda t: rank_track(t.language_code, t.is_generated))
            fetched = best.fetch()
        except (TranscriptsDisabled, NoTranscriptFound) as e:
            raise NoCaptionsError(f"{type(e).__name__}: 자막이 없습니다") from e
        except YouTubeTranscriptApiException as e:
            # 예외 메시지는 여러 줄(안내문 포함)이므로 첫 줄 위주로 요약한다
            first = str(e).strip().splitlines()
            raise TranscriptError(f"{type(e).__name__}: {first[0] if first else ''}") from e
        except Exception as e:  # 네트워크 등 라이브러리 밖 오류도 폴백으로 넘기기 위해 변환
            raise TranscriptError(f"{type(e).__name__}: {e}") from e

        text = "\n".join(s.text for s in fetched.snippets)
        if not text.strip():
            raise TranscriptError("자막 내용이 비어 있습니다")
        return Transcript(
            text=text,
            language=fetched.language_code,
            method="caption_auto" if fetched.is_generated else "caption_manual",
        )
