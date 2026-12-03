# ytsum 로컬 API 계약 (v1)

`ytsum serve`(FastAPI)가 제공하고, Flutter 앱과 iOS Share Extension이 사용한다.
서버 구현과 앱 구현은 **이 문서를 기준으로 맞춘다.** 바꿀 때는 이 문서를 먼저 고친다.

## 공통

- 기본 주소: `http://<Mac 이름>.local:8787` (시뮬레이터: `http://127.0.0.1:8787`)
- 인증: 모든 요청(단, `GET /health` 제외)에 `Authorization: Bearer <token>`
  - 토큰은 `~/.ytsum/config.json`의 `api_token` (없으면 `ytsum serve` 첫 실행 시 생성 후 터미널에 출력)
- 요청·응답 본문: JSON, UTF-8, 필드명 `snake_case`
- 시각: ISO 8601 UTC 문자열 (예: `2026-12-03T07:40:00.000Z`)
- 오류 응답: HTTP 상태 코드 + `{"error": {"code": "<snake_case>", "message": "<한국어 설명>"}}`
  - `401 unauthorized`, `404 not_found`, `422 invalid_request`, `409 conflict`, `500 internal`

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

## 엔드포인트

| 메서드 | 경로 | 요청 | 응답 |
|--------|------|------|------|
| GET | `/health` | — | `{"status": "ok", "version": "0.1.0"}` (인증 불필요) |
| GET | `/summaries` | 쿼리: `limit`(기본 20, 최대 50), `cursor`, `channel_id`, `bookmarked`(`true`), `unread`(`true`) | `{"items": [SummaryListItem], "next_cursor": "문자열 또는 null"}` — 최신(`created_at` 내림차순)순 |
| GET | `/summaries/{video_id}` | — | `SummaryDetail` |
| PATCH | `/summaries/{video_id}` | `{"is_read"?: bool, "is_bookmarked"?: bool}` | `SummaryDetail` |
| GET | `/queue` | 쿼리: `status`(쉼표 구분, 기본 `pending,processing,failed`) | `{"items": [QueueItem], "pending_count": 3}` — 최신순 |
| POST | `/queue` | `{"url": "공유 URL 또는 URL이 포함된 텍스트", "kind": "summarize" \| "subscribe"}` | `201` `{"result": "queued" \| "already_queued" \| "already_summarized", "item": QueueItem \| null, "video_id": "already_summarized일 때 uuid"}` |
| DELETE | `/queue/{id}` | — | `204` (`pending`만 가능, 그 외 `409 conflict`) |
| GET | `/channels` | — | `{"items": [Channel]}` |
| PATCH | `/channels/{id}` | `{"is_active": bool}` | `Channel` |
| DELETE | `/channels/{id}` | — | `204` (영상·요약은 남기고 채널 연결만 해제) |

### POST /queue 세부 규칙
- `url`은 공유 시트가 넘긴 텍스트 그대로일 수 있다 → 본문에서 첫 번째 YouTube URL을 찾아 파싱
- 지원 형식: `youtu.be/{id}`, `youtube.com/watch?v={id}`, `/live/{id}`, `/shorts/{id}`, `m.youtube.com`, `/@handle`, `/channel/UC...`
- `kind=summarize`인데 채널 URL이면 `422 invalid_request` (메시지: "영상 URL이 아닙니다")
- `kind=subscribe`에 영상 URL이 오면 그 영상의 채널을 구독 대상으로 삼는다
- YouTube URL이 없으면 `422 invalid_request`
- 미리보기(`title`, `thumbnail_url`)는 oEmbed로 채우되, 실패해도 등록은 성공시킨다 (타임아웃 5초)
