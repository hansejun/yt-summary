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

## Edge Function `youtube` — 채널 검색·영상 목록·채널 추가

`POST https://zlfchatydncgmnfvbule.supabase.co/functions/v1/youtube` (JWT 자동 검증 끔, 함수가 직접 인증)

- 인증: `Authorization: Bearer <로그인 access token>` — `app_owner`에 있는 사용자만. 인테이크 토큰은 받지 않는다.
- YouTube Data API v3 키는 함수 secret `YOUTUBE_API_KEY`에만 있다 (앱·레포에 없음, 로그에 남기지 않음).
- 요청 본문의 `action`으로 동작을 고른다.

### `search_channels` — 채널 검색
- 요청: `{"action": "search_channels", "q": "검색어(1~100자)"}`
- 응답 `200`: `{"items": [ChannelSearchResult]}` (최대 10개, 한국 지역·한국어 우선)
  - `youtube_channel_id`, `title`, `handle`(@핸들 | null), `description`, `thumbnail_url`
  - `subscriber_count`(비공개면 null), `video_count`
  - `registered`: 앱에 등록된 채널이면 `{"id": uuid, "is_active": bool}`, 아니면 null
- 할당량: `search.list` 1회 + `channels.list` 1회. 검색은 하루 100회 한도.

### `channel_videos` — 채널의 최근 영상
- 요청: `{"action": "channel_videos", "channel_id": "UC…", "filter": "all" | "video" | "live", "page_token": "다음 페이지 토큰(선택)"}`
  - 탭마다 공개 목록과 회원 전용 목록을 함께 읽어 **게시 시각 최신순으로 합친다**.
  - `video`: 일반 영상만 — `UULF`(공개) + `UUMF`(회원 전용). 쇼츠·라이브 제외
  - `live`: 라이브 다시보기·예정·진행 중 — `UULV` + `UUMV`
  - `all`: 업로드 전체 — `UU` + `UUMO`
  - 한 페이지 20개. `page_token`은 목록별 (페이지 토큰, 페이지 안 위치)를 담은 불투명 문자열이다. 잘못된 값이면 `422`.
- 응답 `200`: `{"channel": ChannelInfo | null, "items": [YoutubeVideo], "next_page_token": string | null}`
  - `channel`은 첫 페이지(토큰 없음)에서만 준다: `youtube_channel_id`, `title`, `handle`, `thumbnail_url`, `registered`
  - `YoutubeVideo`
    - `youtube_video_id`, `title`, `url`, `thumbnail_url`, `published_at`, `duration_sec`
    - `kind`: `video` | `live` | `short`
    - `available`: 예정·진행 중 라이브면 false (요약 불가)
    - `state`: `new` | `queued` | `processing` | `summarized` | `skipped` | `failed`
      - 요약이 있으면 `summarized`, 대기열(pending/processing summarize)에 있으면 `queued`/`processing`, 그 밖에는 DB의 영상 상태
    - `video_id`: `summarized`일 때 요약 uuid
    - `members_only`: 채널 멤버십 회원 전용 영상이면 true
- 해당 종류 영상·멤버십이 없는 채널(재생목록 404)은 그 목록을 빈 것으로 본다.
- 회원 전용 영상이 `videos.list`에 없으면 재생목록 정보(제목·썸네일·게시 시각)로 채운다.
- 할당량: 페이지마다 `playlistItems.list` 2회 + `videos.list` 1회 (각 1단위).

### `add_channel` — 채널 추가
- 요청: `{"action": "add_channel", "channel_id": "UC…", "auto_collect": true | false}`
- 응답: `{"result": "added" | "activated" | "exists", "channel_id": uuid}`
  - `201 added`: 새로 등록 (`is_active` = `auto_collect`)
  - `200 activated`: 이미 있던 비활성 채널을 `auto_collect: true`로 켬
  - `200 exists`: 이미 있음 (자동 수집 끄기는 하지 않는다)
- 새로 추가(`added`)하면, 채널 없이 요약해 둔 영상 중 채널명(`videos.channel_title`)이 같은 영상을 이 채널에 연결한다.
- 영상만 골라 요약할 때 앱은 채널을 추가하지 않고 `intake`에 영상 URL만 예약한다. 피드의 채널명은 영상 메타데이터에서 온다.

### 오류
- `401 unauthorized`: 토큰 없음·소유자 아님
- `422 invalid_request`: 잘못된 action·필드
- `404 not_found`: 없는 채널
- `429 quota_exceeded`: YouTube API 하루 사용량 초과 (태평양 자정에 초기화)
- `502 youtube_error`: YouTube API 오류·시간 초과(10초)
