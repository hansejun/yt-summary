# YT Summary 데이터 접근 계약 (v2, Supabase)

Phase C(PLAN §14) 이후 앱·공유 확장은 **Supabase**를 직접 사용한다. 로컬 API(`ytsum`)는 제거됨.
구현을 바꿀 때는 이 문서를 먼저 고친다.

## 공통

- 프로젝트: `https://zlfchatydncgmnfvbule.supabase.co` (전용 프로젝트 `yt-summary`, 서울)
- 앱 인증: Supabase Auth 이메일 매직 링크(1계정, 가입 차단). 리디렉트 `com.hansejun.ytsummary://login-callback`
- 접근 제어: RLS + `app_owner`에 등록된 사용자만 읽기·쓰기 (anon은 모든 테이블·뷰 접근 불가)
- Mac `ytsum` CLI: `YTSUM_DATABASE_URL`(Session pooler)로 Postgres 직접 연결 — RLS 우회
- 스키마: `supabase/migrations/20261203000000_init.sql`
- 시각: `timestamptz` (PostgREST 응답은 ISO 8601)
- intake 오류 응답: HTTP 상태 코드 + `{"error": {"code": "<snake_case>", "message": "<한국어 설명>"}}`
  - `401 unauthorized`, `405 method_not_allowed`, `422 invalid_request`, `500 internal`

## 객체

### SummaryListItem
```json
{
  "video_id": "uuid",
  "youtube_video_id": "dQw4w9WgXcQ",
  "title": "영상 제목",
  "channel_title": "구독 채널명, 없으면 영상 메타데이터의 채널명, 둘 다 없으면 null",
  "thumbnail_url": "https://i.ytimg.com/vi/.../hqdefault.jpg",
  "duration_sec": 3600,
  "published_at": "ISO 또는 null",
  "is_live_archive": false,
  "tldr": "한눈 요약",
  "content_type": "talk",
  "enriched": false,
  "is_read": false,
  "is_bookmarked": false,
  "created_at": "ISO"
}
```

### SummaryDetail (= SummaryListItem + 아래 필드)
```json
{
  "key_points": ["..."],
  "sections": [{"title": "소주제", "body": "마크다운", "enriched": false}],
  "keywords": ["..."],
  "sources": [{"title": "참고 문서 제목", "url": "https://..."}],
  "confidence": 0.85,
  "description": "영상 설명란 원문 또는 null",
  "youtube_url": "https://www.youtube.com/watch?v=..."
}
```

### QueueItem
```json
{
  "id": "uuid",
  "kind": "summarize | subscribe",
  "url": "공유된 원본 URL",
  "youtube_video_id": "ID 또는 null",
  "title": "미리보기 제목 또는 null",
  "thumbnail_url": "또는 null",
  "status": "pending | processing | done | failed",
  "video_id": "처리 후 연결된 영상 uuid 또는 null (done이면 요약 상세로 이동 가능)",
  "error": "실패 사유 또는 null",
  "created_at": "ISO",
  "handled_at": "ISO 또는 null"
}
```

### Channel
```json
{
  "id": "uuid",
  "youtube_channel_id": "UC...",
  "title": "채널명",
  "handle": "@handle 또는 null",
  "thumbnail_url": "또는 null",
  "is_active": true,
  "last_checked_at": "ISO 또는 null",
  "summary_count": 12
}
```

## 앱의 데이터 접근 (PostgREST, 로그인 세션 필요)

| 용도 | 대상 | 방법 |
|------|------|------|
| 피드·북마크·안읽음 | 뷰 `summary_feed` (SummaryListItem + SummaryDetail 필드) | `order=created_at.desc,video_id.desc`, `limit`+1로 다음 페이지 판단. 커서 = 마지막 행 `(created_at, video_id)`를 base64url JSON으로 인코딩. 필터 `channel_id`, `is_bookmarked=true`, `is_read=false` |
| 상세 | 뷰 `summary_feed` | `video_id=eq.{id}` |
| 읽음·북마크 | 테이블 `summaries` | `is_read`, `is_bookmarked` 컬럼만 update 가능 (그 외 컬럼은 권한 없음) |
| 대기열 | 테이블 `share_requests` | select (기본 status `pending,processing,failed`, 최신순), delete는 `status='pending'`인 행만 허용 → 0행이면 409 처리 |
| 예약 추가 | Edge Function `intake` | 아래 참고 (앱은 로그인 access token으로 호출) |
| 채널 | 뷰 `channel_list` (Channel + `summary_count`) / 테이블 `channels` | 목록은 뷰, `is_active` update·delete는 테이블 (영상·요약은 남고 채널 연결만 해제) |

자막 원문(`transcripts`)은 앱에서 접근하지 않는다.

## Edge Function `intake` — 예약 등록

`POST https://zlfchatydncgmnfvbule.supabase.co/functions/v1/intake` (JWT 자동 검증 끔, 함수가 직접 인증)

- 인증 (둘 중 하나)
  - 공유 확장: `Authorization: Bearer <INTAKE_TOKEN>` — 함수 secret. Mac의 `~/.ytsum/config.json`의 `intake_token`과 같은 값 (`ytsum intake-token --copy`로 복사)
  - 앱: `Authorization: Bearer <로그인 access token>` — 사용자가 `app_owner`에 있어야 함
- 요청: `{"url": "공유 URL 또는 URL이 포함된 텍스트", "kind": "summarize" | "subscribe"}` (`kind` 기본 summarize)
- 응답: `201` `{"result": "queued" | "already_queued" | "already_summarized", "item": QueueItem | null, "video_id": "already_summarized일 때 uuid"}`

### intake 세부 규칙
- `url`은 공유 시트가 넘긴 텍스트 그대로일 수 있다 → 본문에서 첫 번째 YouTube URL을 찾아 파싱
- 지원 형식: `youtu.be/{id}`, `youtube.com/watch?v={id}`, `/live/{id}`, `/shorts/{id}`, `m.youtube.com`, `/@handle`, `/channel/UC...`
- `kind=summarize`인데 채널 URL이면 `422 invalid_request` (메시지: "영상 URL이 아닙니다")
- `kind=subscribe`에 영상 URL이 오면 그 영상의 채널을 구독 대상으로 삼는다
- YouTube URL이 없으면 `422 invalid_request`
- 미리보기(`title`, `thumbnail_url`)는 oEmbed로 채우되, 실패해도 등록은 성공시킨다 (타임아웃 5초)
