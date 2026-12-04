# YT Summary — 프로젝트 계획서 (v0.6, 로컬 완료 → 클라우드 이전)

> 상태: **로컬 단계(Phase L) 완료, 실기기 검증 완료** — 다음은 **Phase C: Supabase 이전** (§14)
> 작성일: 2026-12-03 · v0.6 갱신: 2026-12-03 (Phase C 계획 추가)

---

## 1. 목표

YouTube 앱에서 보던 영상(오래된 긴 영상·라이브 다시보기 포함)을 **공유 버튼 → 내 앱**으로 보내 요약 예약하고, 등록한 채널의 새 영상과 함께 **영상을 보지 않아도 내용을 알 수 있는 한국어 요약**으로 만들어 iOS 앱에서 읽는다.

**사용 흐름 (로컬 단계)**
1. 💻 Mac에서 `ytsum serve`를 켜 둔다 (로컬 API 서버)
2. 📱 같은 Wi-Fi에서 YouTube 영상 → **공유** → **YT Summary** → "요약 예약" → Mac의 대기열에 등록
3. 💻 원할 때 `ytsum sync` 한 번 실행 → 예약 영상 + 구독 채널 새 영상을 **한꺼번에 배치 요약**
4. 📱 앱에서 요약 읽기 (Mac 로컬 API에서 조회)

모든 데이터와 처리는 **Mac 안에서만** 이루어진다. 클라우드 DB·cron·유료 API는 쓰지 않고, 요약은 **Claude Code 구독 요금제**(`claude -p`)로 처리한다.

## 2. 진행 원칙

- **로컬에서 전체 흐름을 먼저 완성**한다 (파이프라인 → 로컬 API → 앱 → 공유)
- DB는 **SQLite** (`~/.ytsum/ytsum.db`), 클라우드 DB·설치 작업은 이번 단계에서 제외
- 나중에 클라우드로 옮기기 쉽도록 **저장소 계층과 앱 데이터 소스를 인터페이스로 분리**
- 클라우드 이전(Supabase 등)은 로컬 단계 완료 후 **별도 마이그레이션 계획**으로 작성 (§11)

## 3. 확정된 결정 사항

| 항목 | 결정 | 비고 |
|------|------|------|
| 영상 등록 | **iOS 공유 시트가 주 경로** (YouTube 공유 → 내 앱 → 대기열) | CLI에서 URL 직접 넘기기는 테스트용 |
| 실행 방식 | **Mac에서 `ytsum sync` 수동 배치 실행** | 자동 cron 없음 |
| 저장소 | **SQLite** (WAL 모드) | 클라우드 이전은 §11 |
| 앱 ↔ 데이터 | **Mac 로컬 API 서버** (`ytsum serve`, 같은 Wi-Fi) | 나중에 데이터 소스만 교체 |
| 요약 엔진 | **Claude Code CLI** (`claude -p`, 구독 요금제, Opus) | API 키·API 비용 없음 |
| 보충 에이전트 | Claude Code의 **WebSearch / WebFetch** 도구 | 같은 구독으로 처리 |
| 자막 추출 | ① `youtube-transcript-api` → ② **Aside CLI** (`aside repl`) 폴백 | 가정용 IP라 차단 위험 낮음 |
| 대상 영상 | 채널 자동 감지: 일반 업로드만 / **공유로 예약: 라이브 다시보기·긴 영상·Shorts 모두** | |
| 채널 첫 구독 | **최신 1편만 요약**, 나머지 기존 영상은 `skipped` | |
| 플랫폼 | **iOS 전용** (Flutter), 무료 Apple ID | 7일마다 재설치 |
| 알림 | 없음 | 터미널 출력 + 앱에서 확인 |
| 요약 언어/분량 | 항상 한국어, 영상 길이에 비례 | |
| 앱 MVP | 피드·상세·대기열·채널·**북마크** | 검색은 후속 |
| 디자인 | SaaS 톤, 포인트 컬러 **인디고/바이올렛** | |
| 비용 | **0원** (구독료 외) | |

---

## 4. 시스템 아키텍처 (로컬 단계)

```
 ┌─────────────── iPhone (같은 Wi-Fi) ───────────────┐
 │  YouTube 앱 ──공유──▶ [Share Extension]            │
 │                       (요약 예약 / 채널 구독)         │
 │  [Flutter 앱] 피드·상세·대기열·채널·북마크            │
 └──────────────┬──────────────────────┬────────────┘
                │ HTTP + 토큰            │ HTTP + 토큰
                ▼                       ▼
 ┌──────────────────────── Mac ───────────────────────────┐
 │  ytsum serve  (FastAPI, :8787)                           │
 │     └─ 대기열 등록 / 요약 조회 / 북마크·읽음 / 채널 관리     │
 │                    │                                     │
 │                    ▼                                     │
 │            SQLite  ~/.ytsum/ytsum.db  (WAL)              │
 │                    ▲                                     │
 │  $ ytsum sync ─────┘                                     │
 │     1) 대기열 + RSS로 처리할 영상 수집                       │
 │     2) 자막: youtube-transcript-api → aside repl 폴백       │
 │     3) claude -p 로 요약 (구조화 JSON)                     │
 │     4) 부족하면 claude -p + WebSearch로 보충                │
 │     5) SQLite 저장, 터미널에 결과 표시                       │
 └──────────────────────────────────────────────────────────┘
```

- `serve`와 `sync`는 **별개 프로세스**로 같은 SQLite 파일을 쓴다 → WAL 모드 + `busy_timeout`으로 동시 접근 처리
- Mac이 꺼져 있거나 다른 네트워크면 앱·공유가 동작하지 않음 (로컬 단계의 알려진 한계, 클라우드 이전 때 해소)

---

## 5. CLI 설계 (`ytsum`)

Python 3.12 + `uv`. **평소에는 `ytsum serve`(켜 두기)와 `ytsum sync`(필요할 때) 두 개만 쓴다.**

| 명령 | 동작 |
|------|------|
| `ytsum serve` | 로컬 API 서버 실행 (앱·Share Extension 접속용) |
| `ytsum sync` | ① 대기열(예약 영상·채널 구독) 처리 ② 구독 채널 RSS 새 영상 감지 → **전부 한 번에 배치 요약** |
| `ytsum queue` | 대기 중인 예약·실패 영상 확인 |
| `ytsum retry` | 실패한 영상을 대기열로 되돌림 |

`sync` 옵션: `--dry-run`(처리 대상만 출력), `--limit N`(최대 편수), `--no-enrich`(보충 생략)

보조 명령 (테스트·디버그용)

| 명령 | 동작 |
|------|------|
| `ytsum add <URL> [--subscribe]` | 공유 시트 대신 CLI로 대기열에 등록 (앱 완성 전 테스트용) |
| `ytsum summarize <URL> [--force]` | 대기열을 거치지 않고 1편 바로 요약 |
| `ytsum channel list` / `remove <id>` | 채널 목록·삭제 |
| `ytsum doctor` | 도구·DB·설정 점검 |

**진행 표시:** 영상별 `자막 ✓ → 요약 ✓ → 보충 ✓ → 저장 ✓`, 끝에 성공/실패 요약.

---

## 6. ⭐ 요약 파이프라인 — 기술 설계

### 6.1 처리 대상 수집
1. **대기열 (최우선):** `share_requests`의 `pending` 항목
   - `summarize`: 공유한 영상 → **필터 없이 처리** (라이브 다시보기·긴 영상·Shorts 모두)
   - `subscribe`: 채널 등록 → 최신 1편 요약
   - 이미 요약된 영상을 다시 공유하면 중복 처리하지 않고 `done`
2. **새 영상 감지:** 채널별 RSS `https://www.youtube.com/feeds/videos.xml?channel_id={ID}`
   - 키·쿼터 불필요, 채널당 최근 15개
   - 자동 감지에서는 Shorts·라이브 제외
   - 오랫동안 `sync`를 안 해서 15개 넘게 쌓였을 수 있음 → 마지막 확인 시각과 비교해 경고
3. **(보조) CLI 직접 지정:** `ytsum summarize <URL>`

배치 순서: 예약 영상 → 채널 새 영상. 사용량 한도로 멈추면 남은 항목은 대기열에 그대로 남는다.

영상 메타데이터(제목, 길이, 설명란, 라이브 여부)는 oEmbed·RSS·영상 페이지에서 가져온다. (L1에서 방법 확정)

### 6.2 자막 추출 — 폴백 체인

| 단계 | 방법 | 비고 |
|------|------|------|
| T1 | `youtube-transcript-api` — 수동 자막 → 자동 생성 자막 (ko/en 우선) | 무료, 가장 빠름 |
| T2 | **`aside repl`** — 영상 페이지를 열고 "스크립트 표시" 패널 텍스트를 읽음 | Playwright 스타일 JS, 에이전트 없이 결정적 실행, 120초 제한. Aside 앱의 **시크릿 창이 열려 있어야** 동작 |
| T3 | 실패 처리 | `failed`로 기록, `ytsum retry`로 재시도 |

- `TranscriptProvider` 인터페이스로 추상화
- 자막이 아예 없는 영상: 설명란 + 제목만으로 요약하되 `confidence`를 낮게 표시

### 6.3 요약 생성 — `claude -p`

**호출 방식 (검증 완료)**
```
claude -p --model opus --tools "" --no-session-persistence --output-format json \
  --system-prompt "<요약 규칙>" --json-schema '<스키마>'   # 입력은 stdin
```
- 결과는 응답 JSON의 `structured_output` 필드 (스키마 검증된 객체) → pydantic으로 한 번 더 검증, 실패 시 1회 재시도
- 요약 단계는 도구 없음, 보충 단계만 `--tools "WebSearch,WebFetch"`
- 참고: 호출당 시스템 오버헤드 약 7.5K 토큰(캐시됨)

**전처리**
- 자동 자막의 중복 문장·`[음악]` 태그 제거, 줄 병합
- 함께 전달: 제목, 채널명, 설명란(챕터·링크), 길이, 업로드일, 라이브 여부

**긴 영상·라이브 다시보기**
- 대부분(~3시간)은 **한 번에** 처리
- 자막이 매우 길면(약 15만 토큰 초과) **구간 분할 → 구간별 요약 → 통합 요약**, 설명란 챕터가 있으면 챕터 경계로 분할
- 라이브 다시보기: "본론 위주, 채팅 응대·잡담 생략" 규칙 추가

**분량 규칙:** ~10분: 섹션 2~3개 / 10~40분: 3~6개 / 40분~2시간: 5~10개 / 2시간+: 챕터 단위

**출력 스키마 (초안)**
```json
{
  "tldr": "3~5문장 한눈 요약",
  "key_points": ["핵심 포인트 3~7개"],
  "sections": [{ "title": "소주제", "body": "세부 내용 (마크다운)" }],
  "keywords": ["태그"],
  "content_type": "tutorial | news | review | talk | interview | live | vlog | other",
  "gaps": [{ "reason": "visual_only | unclear_reference | low_quality_transcript | missing_context",
             "detail": "무엇이 부족한지" }],
  "confidence": 0.0
}
```

### 6.4 부족한 내용 보충 — 에이전트 단계

**트리거** (하나라도 해당): `gaps` 비어있지 않음 / 자막이 영상 길이 대비 비정상적으로 짧음 / `confidence` < 0.6

- `claude -p`에 WebSearch / WebFetch만 허용해 한 번 더 실행
- 입력: 1차 요약 JSON + gaps + 설명란 링크
- 지시: 부족한 부분만 보강, 확인 안 되는 내용은 추측 금지, 참고 링크는 `sources`에 기록
- 보강 섹션은 `enriched: true` → 앱에서 "🔎 보충됨" 배지
- 영상당 보충 최대 1회

### 6.5 구독 사용량 한도 대응
- 한도 초과 응답을 감지하면 **즉시 멈추고** 남은 영상은 대기 상태로 유지 → 다음 `sync`에서 이어서 처리
- `--limit`으로 한 번에 처리할 편수 조절, 영상별 처리 시간·자막 길이 기록

### 6.6 처리 상태
```
pending → fetching_transcript → summarizing → (enriching) → done
        ↘ skipped (자동 감지에서 제외된 영상)
실패: failed (ytsum retry로 재시도)
```
- 단계 결과를 `~/.ytsum/cache/{videoId}/`에도 저장 → 중간에 끊겨도 자막을 다시 받지 않음

---

## 7. 데이터 모델 (SQLite)

`~/.ytsum/ytsum.db`, 스키마는 `worker/src/ytsum/db/schema.sql`. 앱 실행 시 자동 적용(멱등).

| 테이블 | 주요 컬럼 |
|--------|----------|
| `channels` | id, youtube_channel_id(unique), title, handle, thumbnail_url, is_active, last_checked_at |
| `videos` | id, channel_id(null 허용), youtube_video_id(unique), title, description, published_at, duration_sec, thumbnail_url, is_live_archive, status, error, source(`rss`/`share`/`cli`) |
| `transcripts` | video_id, language, method(`caption_manual`/`caption_auto`/`aside`), text, char_count |
| `summaries` | video_id, tldr, key_points(JSON), sections(JSON), keywords(JSON), content_type, sources(JSON), enriched, confidence, model, processing_sec, is_read, is_bookmarked |
| `share_requests` | id, kind(`summarize`/`subscribe`), url, youtube_video_id, title, thumbnail_url, status(`pending`/`processing`/`done`/`failed`), video_id, error, handled_at |

- ID는 UUID 문자열(TEXT), 시각은 ISO 8601 UTC 문자열, JSON은 TEXT → 나중에 Postgres(`uuid`/`timestamptz`/`jsonb`)로 그대로 옮기기 쉬움
- 같은 영상의 대기 중 요약 예약은 하나만 (부분 unique 인덱스)
- 접근은 `Repository` 인터페이스 → 지금은 `SqliteRepository`, 클라우드 이전 때 구현체만 추가

---

## 8. 로컬 API (`ytsum serve`)

FastAPI + uvicorn, 기본 포트 8787, 같은 Wi-Fi에서 접속 (`http://<Mac 이름>.local:8787`).

| 메서드 | 경로 | 용도 |
|--------|------|------|
| GET | `/health` | 연결 확인 |
| GET | `/summaries?cursor=&channel=&bookmarked=` | 피드 (최신순, 커서 페이지네이션) |
| GET | `/summaries/{videoId}` | 요약 상세 |
| PATCH | `/summaries/{videoId}` | 읽음·북마크 토글 |
| GET / POST | `/queue` | 대기열 조회 / **예약 등록** (Share Extension이 호출) |
| DELETE | `/queue/{id}` | 예약 취소 (`pending`만) |
| GET / PATCH / DELETE | `/channels`, `/channels/{id}` | 채널 목록·활성 토글·삭제 |

- 인증: `~/.ytsum/config`의 **고정 토큰**을 `Authorization: Bearer` 헤더로 (앱 설정에서 한 번 입력)
- `POST /queue`는 URL만 받아 파싱·oEmbed 미리보기·중복 확인까지 처리하고 결과(`queued` / `already_queued` / `already_summarized`)를 반환
- 선택 기능: `POST /sync` — 앱에서 Mac의 sync를 원격 실행 (L6 이후 검토)

---

## 9. iOS 앱 (Flutter)

### 9.1 화면

| 화면 | 내용 |
|------|------|
| 피드 (홈) | 최신 요약 카드 — 썸네일, 채널, 제목, TL;DR 2줄, 읽음 표시, 라이브 배지. 채널 필터 칩, 당겨서 새로고침 |
| 요약 상세 | TL;DR 카드 → 핵심 포인트 → 섹션별 세부 내용 → 출처 → "YouTube에서 보기", 북마크 버튼 |
| 대기열 (예약) | 예약한 영상·채널 목록 — 썸네일, 제목, 상태(대기/처리 중/실패). 스와이프로 **예약 취소**. "다음 `ytsum sync` 때 N개 처리 예정" |
| 북마크 | 북마크한 요약 모아보기 |
| 채널 관리 | 등록 채널 목록, 활성 토글, 삭제 |
| 설정 | **서버 주소·토큰 입력**, 연결 테스트, 테마 |

연결 실패 시 "Mac의 `ytsum serve`에 연결할 수 없습니다 (같은 Wi-Fi인지 확인)" 안내.

### 9.2 로컬 네트워크 접속 관련 iOS 설정
- `Info.plist`: `NSAppTransportSecurity > NSAllowsLocalNetworking = YES` (로컬 HTTP 허용), `NSLocalNetworkUsageDescription` (로컬 네트워크 권한 안내 문구)
- 첫 접속 시 iOS가 "로컬 네트워크 접근 허용" 권한을 물어봄
- 메인 앱과 Share Extension 모두 같은 설정 필요

### 9.3 무료 Apple ID 제약과 대응

| 제약 | 대응 |
|------|------|
| 앱 서명 7일 만료 | 주 1회 Xcode로 재설치 |
| App Group 등 capability 제한 가능 | Share Extension이 메인 앱과 데이터 공유 없이 로컬 API를 직접 호출 (서버 주소·토큰은 익스텐션 자체 설정 화면에서 한 번 입력) |
| 원격 푸시 불가 | 알림 기능 없음 → 영향 없음 |

### 9.4 공유 연동 (Share Extension) — 핵심 등록 경로

**흐름 예시: 라이브 다시보기 예약**
1. YouTube 앱에서 라이브 다시보기 재생 → **공유**
2. iOS 공유 시트에서 **YT Summary** 선택 (처음 한 번은 "더 보기"에서 즐겨찾기 추가)
3. 썸네일·제목·채널 미리보기 + **[요약 예약]** / **[이 채널 구독]**
4. [요약 예약] → `POST /queue` → "예약됨 · 다음 sync 때 요약됩니다" 표시 후 닫힘
5. Mac에서 `ytsum sync` 실행 시 배치에 포함

**구현**
- 네이티브 Swift(SwiftUI) Share Extension — Flutter 엔진을 올리지 않아 가볍고 메모리 제한에 안전
- 미리보기: YouTube oEmbed (키 불필요)
- 중복: "이미 예약됨 / 이미 요약됨" 표시
- Mac 연결 실패 시 오류 표시 + 재시도 버튼
- 지원 URL: `youtu.be/{id}`, `youtube.com/watch?v=`, `/live/{id}`, `/shorts/{id}`, `/@handle`, `/channel/UC...`

### 9.5 디자인 — "세련된 SaaS 느낌"
- 레퍼런스: Linear, Vercel, Raycast / 포인트 컬러: **인디고·바이올렛**
- 다크 모드 우선 + 라이트, 뉴트럴 그레이 + 단일 포인트 컬러
- 타이포: Pretendard(한글) + Inter(영문·숫자)
- 1px 보더, 미세한 그림자, 넉넉한 여백, 8pt 그리드, radius 12~16
- 스켈레톤 로딩, 부드러운 전환, 햅틱 / 디자인 토큰은 `core/design_system`

### 9.6 아키텍처 (Clean Architecture, feature-first)

```
app/lib/
├── main.dart
├── app/                    # 앱 루트, go_router, 테마
├── core/
│   ├── design_system/      # 토큰, 공통 위젯
│   ├── network/            # API 클라이언트 (dio), 서버 주소·토큰
│   ├── error/              # Failure / Exception 매핑
│   └── utils/              # YouTube URL 파서 등
└── features/
    ├── feed/
    │   ├── data/           # datasources(remote: 로컬 API), models(DTO), repositories(impl)
    │   ├── domain/         # entities, repositories(interface), usecases
    │   └── presentation/   # providers, pages, widgets
    ├── summary/
    ├── queue/
    ├── bookmarks/
    ├── channels/
    └── settings/
app/ios/ShareExtension/     # Swift Share Extension
```
- Riverpod(riverpod_generator), go_router, freezed + json_serializable, dio
- 의존 방향: presentation → domain ← data
- **클라우드 이전 대비:** 지금은 `LocalApiDataSource` 하나, 나중에 `SupabaseDataSource`를 추가하고 DI만 교체

---

## 10. 레포 구조

```
yt-summary/
├── PLAN.md
├── app/                       # Flutter (iOS) — L5에서 생성
├── worker/                    # ytsum (Python 3.12, uv)
│   ├── src/ytsum/
│   │   ├── cli.py             # 명령 정의 (typer)
│   │   ├── config.py
│   │   ├── collect/           # 대기열·RSS 수집
│   │   ├── transcript/        # TranscriptProvider: library / aside
│   │   ├── summarize/         # claude -p 호출, 분할 요약, 보충
│   │   ├── db/                # schema.sql, Repository, SqliteRepository
│   │   └── api/               # ytsum serve (FastAPI) — L4
│   ├── prompts/               # summarize.md, enrich.md, merge.md
│   └── tests/
└── supabase/                  # ⏸ 보류 — 클라우드 이전 때 참고용 (현재 미사용)
```

---

## 11. 마일스톤

### Phase L — 로컬 완성 (지금)

| 단계 | 내용 | 완료 기준 |
|------|------|----------|
| L0 | 로컬 기반 | SQLite 스키마·`Repository`, `ytsum doctor`가 claude·aside·DB 모두 OK |
| L1 | 단일 영상 요약 | `ytsum summarize <URL>` → 자막(T1/T2) → 요약 JSON → SQLite 저장. 2시간+ 라이브 다시보기 1편 포함 |
| L2 | 대기열·sync 배치 | `ytsum add`로 넣은 예약 + 채널 RSS를 `ytsum sync` 한 번으로 처리, 한도 시 중단·재개 |
| L3 | 보충 에이전트 | gaps 있는 영상에서 WebSearch 보충, 출처 저장 |
| L4 | 로컬 API | `ytsum serve` — §8 엔드포인트, 토큰 인증, sync와 동시 실행 시 문제 없음 |
| L5 | 앱 MVP | 피드·상세·대기열(예약 취소)·북마크·채널·설정, 디자인 시스템, 실기기에서 Mac API 접속 |
| L6 | 공유 연동 | Share Extension → `POST /queue` → sync 배치 포함을 실기기에서 확인 |

### Phase C — 클라우드 이전 (Supabase)
상세 계획과 단계(C0–C6)는 **§14** 참고.

## 12. 리스크

| 리스크 | 대응 |
|--------|------|
| Claude 구독 사용량 한도 | 한도 감지 시 중단·재개, `--limit`, 긴 영상 분할 |
| `claude -p` 출력 흔들림 | `--json-schema` + pydantic 검증 + 1회 재시도 |
| 자막 라이브러리 차단·변경 | Aside 폴백, 로컬 캐시 |
| Aside 연결 조건 (시크릿 창 필요) | `doctor`와 T2 실패 메시지에서 안내 |
| 앱·공유가 Mac이 켜져 있고 같은 Wi-Fi일 때만 동작 | 로컬 단계의 알려진 한계 → Phase C에서 해소 |
| `serve`·`sync` 동시 쓰기 | SQLite WAL + busy_timeout, 짧은 트랜잭션 |
| 무료 Apple ID 제약 | L5 시작 전 Share Extension 서명·설치 검증 |
| Xcode 15.4 / Flutter 3.27 노후 | L5 전에 업데이트 필요 (지금은 보류) |

## 13. 현재 상태 (2026-12-03)

**L0–L6 구현 완료** (시뮬레이터 기준). worker 테스트 176개 통과, ruff 통과, Swift ShareCore 단위·실서버 테스트 통과, Flutter 실서버 테스트 11개 통과.

**실동작 검증 결과**
- 요약: 19초 영상, 18분 강의, 3시간 라이브 다시보기(자동 자막 16만 자 → 12개 섹션, 144초), Google I/O '24 기조연설 1시간 52분(보충 포함 76초)
- 보충 에이전트: WebSearch/WebFetch로 섹션 보충과 출처 저장 확인 (`--allowedTools` 필요)
- 채널 구독: 3Blue1Brown 구독 → RSS sync에서 최신 1편만 요약
- 앱(iPhone 15 Pro 시뮬레이터, 실서버 모드): 설정의 토큰 저장과 연결 테스트, 피드, 상세(TL;DR·섹션·보충 아이콘), 읽음 처리, 북마크 토글과 북마크 탭, 대기열, 채널 관리
- 공유: Safari → 공유 시트 → YT Summary → 첫 실행 서버 설정 → 미리보기 → "요약 예약" → `POST /queue` 201 → `ytsum sync`가 처리 → 피드 반영

**검증 중 고친 버그**
- `ytsum serve`에서 간헐적 500: 요청별 SQLite 연결을 만든 스레드와 쓰는 스레드가 달라 생긴 오류 → `check_same_thread=False`
- 공유·CLI 영상의 채널명 누락("채널 없음") → `videos.channel_title` 컬럼과 자동 마이그레이션 추가, `ytsum backfill-channels`로 기존 데이터 보정

**실기기 검증 (iPhone 17, iOS 27.0.1)**
- 도구 업데이트: Xcode 15.4 → 27.2, Flutter 3.27.1 → 3.50.1 (테마 API 변경 2건 수정, 앱 테스트 51개 통과)
- 무료 Apple ID(Personal Team) 서명, 번들 ID `com.hansejun.ytSummary` / `.ShareExtension`
- 앱: 같은 Wi-Fi에서 `http://<Mac 이름>.local:8787` 접속, 피드·대기열 조회 확인
- 공유: YouTube 앱 → YT Summary → 요약 예약·채널 구독 → `POST /queue` 201 확인
- 검증 중 수정: 가짜 데이터 모드에서도 연결 테스트가 실제 서버에 요청하도록 변경, 공유 확장 설정에 "127.0.0.1은 시뮬레이터 전용" 안내 추가

**알려진 한계**
- Aside 자막 폴백은 실제 호출에서 미검증 (시크릿 창에서 "Profile not connected")
- 앱 아이콘 미적용 (기본 아이콘)
- 앱은 서버 오류 상태를 자동으로 다시 불러오지 않음. "다시 시도"를 눌러야 함
- 무료 서명이라 7일마다 재설치 필요
- (해소됨) 앱·공유가 Mac·같은 Wi-Fi에 묶이던 한계 → Phase C에서 Supabase로 이전

---

**Phase C 진행 결과 (2026-12-03)**
- C1 스키마: 로컬 Postgres에서 RLS 테스트 13개 통과(`supabase/tests/rls_test.sql`) → 원격 적용, `app_owner` 등록, anon은 모든 테이블·뷰 42501 거부 확인
- C2 worker: `PostgresRepository`(psycopg 3), `migrate-sqlite`·`intake-token` 명령, `doctor`에 Supabase 연결·용량 점검. `ytsum serve`·FastAPI·SQLite 저장소 제거. 테스트 170개(로컬 `ytsum_test` DB, 원격 접속 방지 가드) 통과
- C3 이관: channels 2 · videos 34 · transcripts 8 · summaries 8 · share_requests 5 — 원본과 건수 일치. SQLite 원본과 백업(`ytsum.db.backup-20261203`) 보관
- C4 intake: 배포 후 실호출 8가지(401·405·422·queued·already_queued·subscribe) 통과, 앱 로그인 토큰 경로 `already_summarized` 확인, Deno 단위 테스트 34개
- C5 앱: 매직 링크 로그인, `SupabaseDataSource`, 로컬 API·서버 설정 제거, 테스트 66개 통과, 실기기 설치
- 종단(Mac 측): intake(공유 토큰)로 예약 → `ytsum sync`(28초, 보충 포함) → 소유자 세션의 `summary_feed`에 반영 확인
- C6 앱 종단(시뮬레이터, 같은 빌드): 앱에서 "로그인 링크 보내기" → 실제 PKCE 메일 링크(`?code=`)로 앱 복귀 → 로그인 → 피드(9개·채널 칩)·대기열(이관 데이터+새 완료 항목)·상세 표시, 읽음·북마크가 Supabase에 저장됨 확인
- C6 로컬 코드 제거 완료 (옛 `:8787` 설정 무시용 이전 처리만 유지). worker 170 · 앱 66 · Deno 34 · Swift ShareCore 테스트 통과
- C6 공유 확장 종단(시뮬레이터, 같은 빌드): Safari YouTube 페이지 → 공유 시트 "YT Summary" → 설정에 인테이크 토큰 붙여넣기·저장 → 미리보기(제목·채널·썸네일) → "요약 예약" → "예약됨 · 다음 sync 때 요약됩니다" 표시, Supabase `share_requests`에 `summarize/pending` 행 생성 확인(공용 인터넷 경로라 LAN 의존 없음, 확인 후 테스트 행 삭제)
- 공유 확장 개선: 매번 토큰 입력을 요구하던 문제 → 빌드 때 인테이크 토큰을 확장에 포함(`ShareExtension.xcconfig` + gitignore된 `IntakeSecrets.xcconfig`, `app/ios/scripts/write_intake_secrets.sh`로 생성). 직접 저장한 토큰이 있으면 우선
- C6 실기기 종단 ✅: iPhone에서 메일 링크 로그인 → 셀룰러 IP(106.101.x)로 세션 갱신·피드·대기열·상세 조회 로그 확인. 셀룰러에서 YouTube 공유 → 토큰 입력 없이 "예약됨" → intake 201, `share_requests` pending(a9-CHOYNpVM) → Mac `ytsum sync`(78초) → `summary_feed` 반영

---

## 14. Phase C — Supabase 이전 계획

### 14.1 목표와 범위

**목표**: 데이터를 Supabase(Postgres)로 옮겨, **Mac이 꺼져 있거나 집 밖(셀룰러)에서도** 앱으로 요약을 읽고 공유로 예약할 수 있게 한다. 요약 생성은 계속 Mac의 `claude -p`(구독 요금제)로 한다.

**바뀌는 사용 흐름**
1. 📱 어디서든 YouTube → 공유 → YT Summary → "요약 예약" → **Supabase 대기열**에 등록
2. 💻 Mac에서 원할 때 `ytsum sync` 실행 (수동 유지) → Supabase에서 대기열·구독 채널을 읽어 요약 후 저장
3. 📱 어디서든 앱에서 요약 읽기 (Supabase 직접 조회)

**확정된 결정 (2026-12-03 인터뷰)**

| 항목 | 결정 |
|------|------|
| Supabase 프로젝트 | **전용 프로젝트 `yt-summary`** (ref `zlfchatydncgmnfvbule`, 서울 `ap-northeast-2`). 기존 "hansejun's Project"는 다른 서비스 데이터가 있어 사용하지 않음 |
| 앱 인증 | Supabase Auth **이메일 1계정, 비밀번호 없는 매직 링크** — iPhone 메일에서 링크를 누르면 `com.hansejun.ytsummary://login-callback`으로 앱이 열리며 로그인, 세션 유지. 신규 가입 차단, RLS로 본인만 접근 (무료 플랜은 메일 템플릿을 바꿀 수 없어 6자리 코드 방식 대신 링크 방식) |
| 공유 확장 | **intake Edge Function + 개인 토큰** (확장에 로그인 없음, 주소+토큰만 입력) |
| 로컬 방식 | **완전 교체** — SQLite 저장소, `ytsum serve`(FastAPI), 앱의 로컬 API 데이터 소스 제거 |
| sync 실행 | **수동 유지** (launchd 자동 실행은 하지 않음) |

**범위 밖**: 알림, 다중 사용자, 요약을 클라우드에서 생성하는 것, 앱 스토어 배포

### 14.2 목표 아키텍처

```
┌─────────── iPhone ───────────┐          ┌──────────────── Supabase ────────────────┐
│ Flutter 앱                    │  HTTPS   │ Auth (이메일 1계정, 가입 차단)            │
│  supabase_flutter (로그인 세션)├────────▶│ Postgres + RLS                            │
│  피드·상세·북마크·채널·대기열  │          │  channels / videos / transcripts /        │
│                               │          │  summaries / share_requests / app_owner   │
│ Share Extension (Swift)       │  HTTPS   │  summary_feed 뷰                           │
│  intake URL + 개인 토큰       ├────────▶│ Edge Function `intake`                     │
└───────────────────────────────┘          │  토큰 확인 → URL 파싱 → 중복 확인 → INSERT │
                                           └──────────────────▲────────────────────────┘
┌──────────── Mac ─────────────┐                              │ Postgres 직접 연결
│ ytsum CLI (sync/summarize/…)  ├──────────────────────────────┘ (DATABASE_URL, RLS 우회)
│  claude -p, 자막, RSS         │
└───────────────────────────────┘
```

### 14.3 데이터베이스

- `supabase/migrations/20261203000000_init.sql`은 **아직 원격에 적용하지 않았으므로** 적용 전에 직접 고친다 (새 마이그레이션을 쌓지 않음).
- 변경 사항
  - `videos.channel_title text` 추가 (로컬에서 추가한 컬럼 반영)
  - `summaries.keywords`: `text[]` → `jsonb` (SQLite·앱과 같은 JSON 배열로 통일)
  - **`app_owner(user_id uuid primary key references auth.users)`** 테이블 추가, RLS 정책을 `using (true)` 대신 `exists (select 1 from app_owner where user_id = auth.uid())`로 강화 (가입 차단이 풀려도 남의 계정은 접근 불가)
  - **`summary_feed` 뷰** (`security_invoker = true`): summaries + videos + channels 조인, `coalesce(channels.title, videos.channel_title)`로 채널명 결정 → 앱 피드·북마크·상세 조회에 사용
  - 피드 커서 페이지네이션용 인덱스 유지 (`summaries.created_at desc`)
- 정책 요약: 앱(authenticated + 소유자)은 피드·채널·대기열 **읽기**, 요약 읽음·북마크 **수정**, 채널 활성 토글·삭제, `pending` 예약 **삭제(취소)**. 예약 **추가는 intake 함수만**(service_role). 자막 원문은 정책 없음(앱에서 안 씀).

### 14.4 worker (Mac CLI)

- **`PostgresRepository`** 추가: 기존 `Repository` 프로토콜을 그대로 구현 (psycopg 3, 직접 SQL). `pipeline`·`collect`·`services`는 프로토콜만 쓰므로 수정 최소화.
- 연결: `~/.ytsum/.env`의 `YTSUM_DATABASE_URL` (Supabase **Session pooler** 연결 문자열, `postgres` 역할로 RLS 우회). 저장소에 커밋하지 않는다.
- **제거**: `SqliteRepository`·`schema.sql`·`db/sqlite.py`, `api/`(FastAPI), CLI `serve`·`token`, 의존성 fastapi·uvicorn
- **추가 명령**
  - `ytsum migrate-sqlite [--db ~/.ytsum/ytsum.db] [--dry-run]`: 기존 SQLite 데이터를 Supabase로 **1회 이관**. UUID 유지, ISO 문자열 → `timestamptz`, JSON 텍스트 → `jsonb`, 0/1 → boolean. 이미 있는 행은 건너뜀(멱등). SQLite 파일은 지우지 않고 백업으로 남긴다.
  - `ytsum doctor`: DB 항목을 "Supabase 연결·스키마 확인"으로 교체
- `ytsum queue`/`add`/`channels` 등 기존 명령은 Postgres 저장소로 그대로 동작
- **테스트**: Homebrew `postgresql@18`(이미 설치됨, Docker 없음)로 테스트용 로컬 DB를 띄워 같은 마이그레이션 SQL을 적용하고 저장소·파이프라인 테스트를 돌린다. `auth` 스키마 의존 부분(app_owner FK·정책)은 테스트용 최소 `auth.users` 스텁으로 대체.

### 14.5 intake Edge Function (`supabase/functions/intake`)

- `POST /functions/v1/intake`, 헤더 `Authorization: Bearer <INTAKE_TOKEN>` (함수 secret, JWT 검증 끔)
- 본문 `{ url, kind? }` → 지금 `POST /queue`와 **같은 규칙**: URL 파싱(youtu.be, watch, live, shorts, @handle, channel/UC…), 중복 확인(대기 중 → `already_queued`, 요약 완료 → `already_summarized`), oEmbed로 제목·썸네일 미리보기, `share_requests` INSERT
- 응답 형식은 현재 API(`docs/api.md`의 `POST /queue`)와 동일하게 유지 → 확장 코드 변경 최소화
- 앱의 대기열 화면 "+ URL 예약"도 같은 함수를 쓴다 (파싱·중복 규칙을 한 곳에만 둠, 앱은 로그인 JWT로 호출하고 함수가 소유자 여부 확인)
- Deno 단위 테스트(URL 파싱·중복 판정) + 배포 후 curl 확인

### 14.6 Flutter 앱

- `supabase_flutter` 도입. Supabase URL·publishable(anon) 키는 `--dart-define-from-file=env.json` (`app/env.json`은 gitignore, `env.example.json`만 커밋)
- **로그인 화면** 추가: 이메일 입력 → "로그인 링크 보내기"(`signInWithOtp`, `shouldCreateUser: false`, `emailRedirectTo: com.hansejun.ytsummary://login-callback`) → 메일의 링크를 누르면 앱이 열리며 로그인. iOS URL 스킴 `com.hansejun.ytsummary` 등록, 세션 자동 유지. 로그인 전에는 라우터가 로그인 화면으로 보냄
- **`SupabaseDataSource`**: 기존 data source 인터페이스 구현 — 피드(`summary_feed`, `created_at` 커서), 상세, 읽음·북마크 PATCH, 채널 조회·토글·삭제, 대기열 조회·취소, 예약 추가(intake 함수 호출)
- **제거**: `LocalApiDataSource`, 서버 주소·토큰 설정, 연결 테스트. `FakeDataSource`는 위젯 테스트·데모용으로 유지
- 설정 화면: 로그인 계정 표시·로그아웃, 공유 확장용 **intake 주소와 토큰 안내**, 테마, 가짜 데이터 모드
- iOS 로컬 네트워크 설정(`NSAllowsLocalNetworking`, 로컬 네트워크 권한 문구)은 더 필요 없으므로 제거

### 14.7 Share Extension

- 설정 항목: 서버 주소 → **intake 주소**(`https://<project>.supabase.co/functions/v1/intake`), 토큰 → **intake 토큰**
- 요청 경로만 `/queue` → intake 주소로 변경, 응답 처리는 그대로
- 오류 문구를 "Mac 연결" → "서버 연결(인터넷 확인)"으로 변경, 로컬 네트워크 관련 Info.plist 항목 제거

### 14.8 계정·비밀 값 설정 (C0 완료, CLI·Management API로 처리)

| 항목 | 상태 |
|------|------|
| 전용 프로젝트 생성 | ✅ `yt-summary` (서울), CLI link 완료 |
| 가입 차단 | ✅ `disable_signup = true` |
| 앱 계정 | ✅ 이메일 1개, 비밀번호 없음(매직 링크), 이메일 인증 완료 상태로 생성 |
| 로그인 리디렉트 | ✅ `uri_allow_list = com.hansejun.ytsummary://login-callback` |
| DB 연결 문자열 | ✅ 새 DB 비밀번호를 생성해 `~/.ytsum/.env`의 `YTSUM_DATABASE_URL`에만 저장 (Session pooler, 화면 출력 없음) |
| 마이그레이션 적용 | C1에서 `supabase db push` |

- intake 토큰은 생성 후 `supabase secrets set`으로 등록하고, 화면에 출력하지 않고 클립보드로 전달한다.
- `app_owner`에는 C1에서 본인 user id를 넣는다 (이메일로 조회해 등록).
- 무료 플랜 기본 메일 발송은 시간당 횟수 제한이 있음 → 로그인은 처음 한 번이면 되므로 문제 없음

### 14.9 단계 (C0–C6)

| 단계 | 내용 | 완료 기준 |
|------|------|----------|
| C0 ✅ | 준비 | 전용 프로젝트·가입 차단·계정 생성·DB 연결 문자열 저장 (§14.8), 로컬 테스트용 Postgres(`ytsum_test`) 기동 |
| C1 ✅ | 스키마 | init 마이그레이션 수정(§14.3) → 로컬 Postgres 적용 테스트 → `supabase db push`, `app_owner` 등록 |
| C2 ✅ | worker 저장소 | `PostgresRepository` + 테스트 통과, `ytsum doctor` OK, `ytsum summarize <URL>` 1편이 Supabase에 저장 |
| C3 ✅ | 데이터 이관 | `ytsum migrate-sqlite`로 기존 요약·채널·대기열 이관, 건수 일치 확인 |
| C4 ✅ | intake 함수 | 배포 후 curl로 `queued`/`already_queued`/`already_summarized`/잘못된 토큰 401 확인 |
| C5 ✅ | 앱 | 로그인 → 피드·상세·북마크·채널·대기열이 Supabase 데이터로 동작, 앱 테스트 통과, 실기기 설치 |
| C6 ✅ | 공유·종단 검증 | **셀룰러(Wi-Fi 끔)**에서 공유 예약 → Mac `ytsum sync` → 앱 피드 반영. 로컬 코드(`serve`·SQLite·로컬 API) 제거 후 전체 테스트 통과 |

순서는 C0 → C1 → C2 → C3, C4는 C1 이후 C2와 병행 가능, C5는 C1·C4 이후, C6는 마지막.

### 14.10 리스크

| 리스크 | 대응 |
|--------|------|
| Supabase 무료 프로젝트는 **7일간 활동이 없으면 일시 중지** | 정기적으로 앱·sync 사용, 중지되면 대시보드에서 재개. 이관 후에도 SQLite 백업 보관 |
| 무료 DB 용량 500MB | 자막 원문이 가장 큼(긴 라이브 16만 자 ≈ 수백 KB) → 용량 확인 명령을 `doctor`에 추가, 필요 시 오래된 자막 삭제 |
| intake 토큰 유출 시 대기열 스팸 | 토큰은 확장 설정에만 저장, 노출 시 `supabase secrets set`으로 교체. 함수는 URL 형식 검증 |
| anon 키가 앱에 포함됨 | anon 키는 공개 전제 값. RLS + `app_owner` + 가입 차단으로 보호 |
| 로컬 코드 제거 후 회귀 | 제거는 C6에서 마지막에, 전체 테스트·실기기 검증 뒤에 진행 |

## 15. 사용성 기능 6종 (2026-12-04)

| # | 기능 | 구현 |
|---|------|------|
| 1 | 요약 삭제 | 피드 카드 왼쪽 스와이프 또는 상세 `…` → "요약 삭제". `summaries` 행 삭제 시 트리거 `summaries_mark_removed`가 영상을 `skipped`로 바꿔 자동 수집이 다시 요약하지 않음(다시 공유하면 재요약 가능) |
| 2 | 정렬 | 피드·북마크·채널 상세의 정렬 버튼: "요약한 순 최신"(기본) / "업로드 순 최신". 뷰 컬럼 `uploaded_sort_at = coalesce(published_at, created_at)`, 키셋 커서에 정렬 컬럼 포함 |
| 3 | 업로드 날짜 | 카드 하단 "`yyyy.MM.dd 업로드 · N시간 전 요약`", 상세 메타 칩(업로드일·길이·읽는 시간·요약 시각) |
| 4 | 채널별 라이브 포함 | `channels.include_live` 토글. 켜면 `ytsum sync`가 끝난 라이브 다시보기도 대기열에 넣음. **켠 이후 새로 발견된 영상부터 적용**(이미 skipped 된 라이브는 재평가하지 않음) |
| 5 | 채널 탭 | 하단 탭 5개(피드/대기열/채널/북마크/설정). 채널 상세: 자동 수집·라이브 토글, 이름 변경(`channels.custom_title`, 피드 채널명에도 반영, "원래 이름으로" 복원), 일반 영상/라이브 내부 탭 |
| 6 | 가독성 | TL;DR 첫 문장 굵게 + 나머지 글머리표, 핵심 포인트는 제목(굵게)+설명 분리, 섹션 3개 이상이면 목차(탭하면 이동), 섹션 번호 배지, 본문 줄간격 1.75 |

- 마이그레이션 `20261204000000_channel_options_and_summary_delete.sql` (원격 적용 완료). 앱이 수정할 수 있는 채널 컬럼은 `is_active`, `include_live`, `custom_title`로 제한.
- 검증: RLS 테스트 24/24, worker 172 passed, 앱 테스트 90 passed, 시뮬레이터에서 실데이터로 채널 탭·상세·정렬·업로드일·상세 가독성 확인.
- 시뮬레이터 실데이터 종단 확인 (2026-12-04):
  - 정렬: "업로드 순"으로 바꾸면 11.26 → 11.22 → 11.15 … 2017 → 2012 → 2005 순서로 DB와 일치, 채널 상세에도 같은 정렬 적용.
  - 이름 변경: 별칭 저장 → 제목·"원래 이름 …"·카드 채널명 반영, DB `custom_title`·`summary_feed.channel_title`·`ytsum channel list` 반영 → "원래 이름으로"로 복원 확인.
  - 라이브 토글: 앱에서 켜면 DB `include_live=t`. 실제 라이브 다시보기(`xSZIHunBL9U`)를 판정하면 꺼짐=skipped, 켜짐=pending. 확인 후 다시 끔.
  - 요약 삭제: 임시 요약 2건으로 스와이프 삭제·상세 메뉴 삭제 각각 확인 → 영상 `skipped`("사용자가 요약을 삭제함"), 실제 요약 10건은 그대로. 임시 행은 정리함.

## 16. sync 자동 실행 (2026-12-04)

- macOS launchd(LaunchAgent `com.hansejun.ytsum.sync`)가 **2시간마다** `ytsum sync`를 실행한다.
- 등록·변경: `worker/scripts/install_schedule.sh [분]` (기본 120), 해제: `--uninstall`.
- macOS 개인정보 보호로 백그라운드 작업은 `~/Desktop`의 레포를 읽을 수 없어서, 등록 스크립트가 worker를 `uv tool install`로 복사 설치(`~/.local/bin/ytsum`)하고 실행 스크립트를 `~/.ytsum/bin/`에 둔다. **worker 코드를 고친 뒤에는 등록 스크립트를 다시 실행해야 예약 실행에 반영된다.**
- 로그: `~/.ytsum/logs/sync.log` (5MB 넘으면 `.1`로 회전). 비밀값은 ytsum이 `~/.ytsum/.env`에서 읽는다.
- Mac이 켜져 있고 로그인돼 있어야 실행된다. 잠자기 중 놓친 실행은 깨어난 뒤 한 번 실행되고, 실행이 길어져도 겹쳐 돌지 않는다(launchd + `sync.lock`).
- 확인: 등록 직후 수동 실행 exit 0, 같은 백그라운드 환경에서 `claude -p`·`aside` 동작 확인.

## 17. 채널 검색·영상 골라 요약 (2026-12-04)

- **YouTube Data API v3 프록시** Edge Function `youtube`를 추가했다 (계약: [docs/api.md](docs/api.md)).
  - API 키는 함수 secret `YOUTUBE_API_KEY`에만 둔다. 앱 소유자 JWT만 받는다.
  - `intake`와 같이 쓰는 관리자 클라이언트·소유자 판정은 `supabase/functions/_shared/admin.ts`로 옮겼다.
- **일반/라이브 구분**은 채널별 자동 재생목록을 쓴다: `UULF`(일반, 쇼츠·라이브 제외), `UULV`(라이브), `UU`(전체).
  - API에는 쇼츠 표시가 없고 1~3분 쇼츠도 있어 길이로는 거를 수 없다. `UULF`가 실데이터에서 정확했다.
  - 업로드 목록 앞쪽 200편에 라이브가 없어 필터로 찾으면 0건이 되던 문제도 `UULV`로 해결.
- **앱**
  - 채널 탭 🔍 → 채널 검색 → **자동 수집으로 추가** / **영상만 골라서 요약**.
  - YouTube 채널 화면: 일반 영상/라이브 탭, 영상별 상태 칩과 **요약**/**다시 요약** 버튼, **더 보기** 페이지 이동.
  - 미등록 채널의 영상을 요약하면 채널을 자동 수집 없이 등록한 뒤 예약한다.
  - 채널 상세 우측 상단에서도 같은 화면으로 간다.
  - 검색은 하루 100회 한도라 입력 중에는 호출하지 않고 검색 버튼을 눌렀을 때만 호출한다.
- **검증**
  - 테스트: Flutter 103개(단위·위젯 13개 추가), Deno 44개 통과.
  - 실제 API: 검색 시 등록 채널 표시, 일반·라이브 목록과 상태 확인. `add_channel`의 added → exists, 없는 채널 404 확인. 테스트 행은 삭제했다.
  - 시뮬레이터에서 실데이터로 검색 → 채널 → 탭 이동을 확인했다.

## 18. 회원 전용 영상·영상 예약 시 채널 미등록 (2026-12-04)

- **회원 전용 영상 표시**
  - 탭을 따로 두지 않고, 일반 영상·라이브 탭이 각각 공개 목록과 회원 전용 목록(`UUMF`, `UUMV`)을 함께 읽는다.
  - 두 목록은 게시 시각 최신순으로 병합하고, 회원 전용 영상에는 "회원 전용" 배지를 붙인다.
  - 페이지 토큰에는 목록별 (페이지 토큰, 위치)를 담는다.
  - 다음 페이지가 남은 목록을 다 쓰면 그 페이지는 거기서 끊는다. 순서가 어긋나지 않게 하려는 것이다.
- **영상만 예약할 때 채널을 등록하지 않는다**
  - 이전에는 미등록 채널을 자동 수집 없이 등록해서, 채널 화면 상단이 "설정"으로 바뀌었다.
  - 이제는 영상 메타데이터의 채널명(`videos.channel_title`)으로 피드에 표시한다.
  - 나중에 채널을 추가하면 채널명이 같은 기존 영상을 그 채널에 연결한다.
- **회원 전용 라이브 자막 실패 원인과 해결**
  1. 기본 자막 라이브러리는 로그인이 없어 회원 전용 영상에서 `VideoUnplayable`로 실패한다.
  2. Aside 폴백은 시크릿 창이 필요한데 열려 있지 않았다. 시크릿 창은 로그인이 없으니 열려 있었어도 실패했다.
  3. YouTube 자막 파일(timedtext)은 플레이어가 만드는 `pot` 토큰이 없으면 200에 빈 본문을 준다. 그래서 자막 트랙 주소로 바로 받는 기존 방식은 로그인 창에서도 실패했다.
  - 해결
    - Aside는 시크릿 창 → (재생 불가·창 없음이면) 로그인된 일반 창 순서로 시도한다.
    - 창이 없어 연결되지 않으면 `open -a Aside`로 띄우고 한 번 더 시도한다.
    - 자막은 플레이어 자막을 켜서 `pot`이 붙은 실제 요청 주소로 다시 받는다.
    - 한 번의 페이지 실행이 길면 CDP 명령이 시간 초과돼서, 페이지 안 실행을 짧은 단계로 나눴다.
    - 긴 본문은 8천 자씩 나눠 출력하고 worker에서 다시 이어 붙인다.
  - `YTSUM_ASIDE_LOGGED_IN=false`로 일반 창 시도를 끌 수 있다. 끄면 회원 전용은 요약되지 않는다.
- **검증**
  - 실패했던 회원 전용 라이브 "하이루"(약 2시간 56분): 자막 40,524자를 받아 요약·저장까지 성공(128초).
  - 실데이터 목록: 라이브 탭 20개(회원 전용 포함, 최신순), 일반 영상 탭에 회원 전용 3편이 섞여 표시됨.
  - 테스트: worker 181, Flutter 104, Deno 48 통과.

## 19. 막 끝난 라이브의 자막 대기 (2026-12-05)
- 증상: 끝난 지 몇 시간 안 된 회원 전용 라이브가 "자막 트랙과 스크립트 패널을 모두 찾지 못했습니다"로 실패.
- 원인: 다시보기 처리 중(`videoDetails.isPostLiveDvr`)인 영상은 YouTube가 자막 트랙을 아직 만들지 않았다. 코드 결함이 아니라 시기 문제.
- 처리: 처리 중이면 실패가 아니라 보류(pending 유지, 다음 sync에서 재시도).
  - 메타데이터 파서: `isPostLiveDvr`면 `LiveNotReadyError`.
  - Aside: 트랙이 없고 `isPostLiveDvr`면 `{pending:true}` → `CaptionsNotReadyError`.
  - `get_transcript`: 한 프로바이더라도 미생성이면 `TranscriptUnavailable(not_ready=True)` (no_captions보다 우선) → 파이프라인이 `LiveNotReadyError`로 바꿔 보류.
