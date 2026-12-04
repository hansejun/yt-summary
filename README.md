# YT Summary

YouTube 영상을 한국어로 요약해 아이폰 앱에서 읽는 개인용 도구입니다.

- **`app/`** — Flutter iOS 앱. 요약 피드·채널·북마크를 보고, 공유 시트로 요약을 예약합니다.
- **`worker/`** — Mac에서 도는 Python CLI `ytsum`. 대기열과 구독 채널의 새 영상을 `claude -p`로 요약합니다.
- **`supabase/`** — 데이터 저장소(Postgres + RLS)와 공유 예약용 Edge Function `intake`.

```
아이폰 공유 시트 ──▶ Supabase intake ──▶ 대기열
                                         │
Mac launchd (2시간마다) ──▶ ytsum sync ──┤── 구독 채널 RSS 확인
                                         ▼
                              claude -p 요약 → Supabase 저장
                                         │
                                 아이폰 앱 피드에 표시
```

자세한 설계와 진행 기록은 [PLAN.md](PLAN.md)를 참고하세요.

---

## 일상 사용

### 1. 영상 요약 예약하기
- YouTube 앱(또는 Safari)에서 영상 **공유 → YT Summary → 요약 예약**.
  - "예약됨"이 뜨면 끝입니다. 셀룰러에서도 동작합니다.
- 채널 페이지를 공유하면 **이 채널 구독**을 누를 수 있습니다.
- Mac에서 직접 넣으려면: `ytsum add <YouTube URL>`

### 2. 요약은 자동으로 만들어집니다
- Mac이 **2시간마다** `ytsum sync`를 실행해 예약한 영상과 구독 채널의 새 영상을 요약합니다.
- 바로 요약하고 싶으면 Mac에서 직접 실행하세요: `ytsum sync`
- Mac이 꺼져 있거나 로그아웃 상태면 돌지 않고, 다음에 켜졌을 때 처리됩니다.

### 3. 앱에서 읽기
하단 탭: **피드 / 대기열 / 채널 / 북마크 / 설정**

| 기능 | 사용법 |
|------|--------|
| 정렬 | 피드·북마크·채널 상세 우측 상단 버튼 → **요약한 순 최신**(기본) / **업로드 순 최신** |
| 업로드 날짜 | 카드 하단 `2026.11.15 업로드 · 16시간 전 요약`, 상세 화면 상단 칩 |
| 요약 삭제 | 피드 카드를 **왼쪽으로 밀기**, 또는 상세 화면 `…` → **요약 삭제** |
| 채널 관리 | **채널** 탭 → 채널 선택 |
| 자동 수집 켜기/끄기 | 채널 상세의 **자동 수집** 토글 |
| 라이브 포함 | 채널 상세의 **라이브도 대기열에 넣기** 토글 (채널별) |
| 채널 이름 변경 | 채널 상세 `…` → **이름 변경** (**원래 이름으로**로 되돌리기) |
| 일반/라이브 구분 | 채널 상세의 **일반 영상 / 라이브** 내부 탭 |
| 요약 읽기 | 상세 화면: TL;DR → 핵심 포인트 → 목차(누르면 해당 섹션으로 이동) → 세부 내용 |

알아둘 점:
- 삭제한 요약은 자동 수집이 다시 요약하지 않습니다. 같은 영상을 **다시 공유하면** 새로 요약됩니다.
- **라이브 포함**은 켠 뒤 새로 발견된 라이브부터 적용됩니다. 이미 건너뛴 지난 라이브는 다시 넣지 않습니다. 필요하면 공유로 직접 예약하세요.
- 채널 이름을 바꾸면 피드 카드의 채널명도 바뀝니다. YouTube 원래 이름은 채널 상세에 함께 표시됩니다.

---

## 자동 실행(launchd) 관리

Mac의 LaunchAgent `com.hansejun.ytsum.sync`가 `ytsum sync`를 주기적으로 실행합니다.

```bash
worker/scripts/install_schedule.sh          # 등록(기본 120분마다)
worker/scripts/install_schedule.sh 60       # 주기 변경(분 단위, 10 이상)
worker/scripts/install_schedule.sh --uninstall   # 해제
launchctl kickstart gui/$(id -u)/com.hansejun.ytsum.sync   # 지금 한 번 실행
tail -n 40 ~/.ytsum/logs/sync.log           # 실행 기록
```

- **worker 코드를 고친 뒤에는 `install_schedule.sh`를 다시 실행**해야 자동 실행에 반영됩니다.
  - macOS 개인정보 보호 때문에 백그라운드 작업은 `~/Desktop`의 레포를 읽을 수 없습니다.
  - 그래서 등록 스크립트가 worker를 `uv tool install`로 레포 밖에 복사 설치(`~/.local/bin/ytsum`)하고, 실행 스크립트를 `~/.ytsum/bin/`에 둡니다.
- 잠자기 중 놓친 실행은 깨어난 뒤 한 번만 실행됩니다. 실행이 길어져도 다음 실행과 겹치지 않습니다.
- 로그는 5MB를 넘으면 `sync.log.1`로 회전합니다.
- 요약은 `claude -p`(구독 요금제)를 쓰므로 자동 실행만큼 Claude 사용량이 나갑니다.
  - 한도에 걸리면 남은 영상은 대기열에 그대로 남고 다음 실행에서 이어집니다.

---

## worker 명령 (`ytsum`)

레포에서는 `cd worker && uv run ytsum …`, 설치본은 그냥 `ytsum …`으로 실행합니다.

| 명령 | 설명 |
|------|------|
| `ytsum sync` | 대기열 예약 + 구독 채널 새 영상을 한 번에 요약 (`--dry-run`: 대상만 확인, `--limit N`) |
| `ytsum add <URL>` | 대기열에 직접 등록 (`--subscribe`: 채널 구독으로 등록) |
| `ytsum summarize <URL>` | 영상 1편을 바로 요약해 저장 |
| `ytsum queue` | 대기 중·처리 중·실패한 항목 보기 |
| `ytsum retry` | 실패한 항목을 대기열로 되돌리기 (`--stuck`: 2시간 넘게 멈춘 항목 포함) |
| `ytsum channel list` / `remove` | 구독 채널 목록 / 구독 삭제 |
| `ytsum doctor` | 필요한 도구·설정 점검 |
| `ytsum intake-token --copy` | 공유 확장용 토큰을 클립보드로 복사(화면에 출력하지 않음) |

설정과 비밀값은 `~/.ytsum/`에 있습니다(레포에 커밋하지 않음).
- `.env`: `YTSUM_DATABASE_URL`
- `config.json`: `intake_token`

---

## 앱 빌드·설치

```bash
cd app
ios/scripts/write_intake_secrets.sh      # 공유 확장에 인테이크 토큰 포함(최초 1회, 토큰 교체 시)
flutter build ios --release --dart-define-from-file=env.json
xcrun devicectl device install app --device <기기 UDID> build/ios/iphoneos/Runner.app
```

- `env.json`(Supabase URL·anon 키)과 `ios/ShareExtension/IntakeSecrets.xcconfig`는 gitignore 대상입니다.
- 앱 화면을 바꾼 뒤에는 다시 빌드·설치해야 아이폰에 반영됩니다.
  - 앱에서 바꾼 설정(토글·이름·삭제)은 Supabase에 바로 저장되므로 재설치가 필요 없습니다.
- 무료 Apple ID 서명은 7일 후 만료되므로 주 1회 다시 설치합니다.
- 앱 세부 사항: [app/README.md](app/README.md)
- 공유 확장 세부 사항: [app/ios/ShareExtension/README.md](app/ios/ShareExtension/README.md)

## DB 변경

```bash
supabase db push --linked --yes          # supabase/migrations/ 적용
```

---

## 테스트

```bash
cd worker && uv run pytest               # worker
cd app && flutter analyze && flutter test   # 앱
app/ios/ShareExtension/Tests/run.sh      # 공유 확장 로직
```
