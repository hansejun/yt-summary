# YT Summary

YouTube 영상을 한국어로 요약해 아이폰 앱에서 읽는 개인용 도구입니다.

- **`app/`** — Flutter iOS 앱. 요약 피드·채널·북마크를 보고, 공유 시트로 요약을 예약합니다.
- **`worker/`** — Mac에서 도는 Python CLI `ytsum`. 대기열과 구독 채널의 새 영상을 `claude -p`로 요약합니다.
- **`supabase/`** — 데이터 저장소(Postgres + RLS)와 Edge Function 2개.
  - `intake`: 공유 시트·앱의 요약 예약
  - `youtube`: 채널 검색·채널 영상 목록·채널 추가 (YouTube Data API 프록시, API 키는 서버에만 보관)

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
- 앱에서 채널을 검색해 영상을 골라 예약할 수도 있습니다 (아래 **채널 검색·영상 골라 요약**).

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
| 채널 검색·추가 | **채널** 탭 우측 상단 🔍 → 이름이나 @핸들로 검색 → **+** |
| 영상 골라 요약 | 검색 결과에서 채널 선택, 또는 채널 상세 우측 상단 🎞 버튼 → 영상의 **요약** |
| 자동 수집 켜기/끄기 | 채널 상세의 **자동 수집** 토글 |
| 라이브 포함 | 채널 상세의 **라이브도 대기열에 넣기** 토글 (채널별) |
| 채널 이름 변경 | 채널 상세 `…` → **이름 변경** (**원래 이름으로**로 되돌리기) |
| 일반/라이브 구분 | 채널 상세의 **일반 영상 / 라이브** 내부 탭 |
| 요약 읽기 | 상세 화면: TL;DR → 핵심 포인트 → 목차(누르면 해당 섹션으로 이동) → 세부 내용 |

알아둘 점:
- 삭제한 요약은 자동 수집이 다시 요약하지 않습니다. 같은 영상을 **다시 공유하면** 새로 요약됩니다.
- **라이브 포함**은 켠 뒤 새로 발견된 라이브부터 적용됩니다. 이미 건너뛴 지난 라이브는 다시 넣지 않습니다. 필요하면 공유로 직접 예약하세요.
- 채널 이름을 바꾸면 피드 카드의 채널명도 바뀝니다. YouTube 원래 이름은 채널 상세에 함께 표시됩니다.

### 4. 채널 검색·영상 골라 요약
채널 탭 우측 상단 **검색**에서 YouTube 채널을 찾습니다. 입력 후 키보드의 **검색**을 눌러야 검색됩니다(한도 절약).

- **+ (채널 추가)** 를 누르면 방식을 고릅니다.
  - **자동 수집으로 추가**: 다음 sync부터 새 영상을 자동 요약합니다. 처음에는 최신 영상 1편만 요약합니다.
  - **영상만 골라서 요약**: 자동 수집 없이 추가합니다. 원하는 영상만 직접 요약합니다.
- 채널을 누르면 **일반 영상 / 라이브** 탭으로 최근 영상이 보입니다. 쇼츠는 제외됩니다.
  - 영상마다 상태가 표시됩니다: 요약됨 / 대기 중 / 처리 중 / 건너뜀 / 실패.
  - **요약**(또는 **다시 요약**)을 누르면 대기열에 들어가고, 다음 sync 때 요약됩니다.
  - 추가하지 않은 채널의 영상을 요약해도 채널은 추가되지 않습니다. 요약에는 채널명이 그대로 붙고, 나중에 채널을 추가하면 그 채널로 묶입니다.
  - **회원 전용** 영상도 같은 목록에 최신순으로 섞여 보이고, 배지로 구분됩니다. 요약 방법은 공개 영상과 같습니다(아래 **회원 전용 영상** 참고).
  - 진행 중·예정 라이브는 끝난 뒤에 요약할 수 있습니다.
  - 목록 끝의 **더 보기**로 이전 영상을 불러옵니다.
- 이미 등록된 채널은 검색 결과에 **자동 수집** 또는 **추가됨**으로 표시됩니다.

YouTube API 한도 (태평양 자정 = 한국 시간 오후 4시(서머타임 기간) 또는 5시에 초기화):
- 채널 검색: 하루 **100회**.
- 영상 목록(한 페이지 3단위)·채널 추가(1단위): 하루 1만 단위라 개인 사용으로는 넉넉합니다.
- 한도를 넘으면 앱에 "오늘 YouTube API 한도를 다 썼어요" 안내가 나옵니다.

### 5. 회원 전용 영상
채널 멤버십 회원 전용 영상(라이브 포함)은 **멤버십에 가입한 YouTube 계정**으로만 자막을 받을 수 있습니다.
- Mac의 **Aside 브라우저 일반 프로필에 그 계정으로 로그인**해 두세요.
- 요약은 이렇게 진행됩니다.
  1. 기본 자막 수집을 시도하지만, 로그인이 없어서 회원 전용은 실패합니다.
  2. Aside 시크릿 창으로 시도하지만, 역시 로그인이 없어서 실패합니다.
  3. **로그인된 Aside 일반 창**으로 자막을 받습니다.
- Aside 앱에 창이 하나도 없으면 sync가 앱을 띄우고 다시 시도합니다.
  - Aside가 아예 꺼져 있으면 요약이 실패할 수 있습니다. 그때는 Aside를 켠 뒤 `ytsum retry`를 실행하세요.
- 일반 창에서 영상을 잠깐 열기 때문에 그 계정의 시청 기록에 남을 수 있습니다.
  - 이 단계를 끄려면 `~/.ytsum/.env`에 `YTSUM_ASIDE_LOGGED_IN=false`를 넣으세요. 끄면 회원 전용 영상은 요약되지 않습니다.
- 멤버십이 없는 채널의 회원 전용 영상은 요약에 실패합니다(대기열에 "실패"로 표시).
- **막 끝난 라이브**는 YouTube가 다시보기를 처리한 뒤에야 자막을 만듭니다(보통 몇 시간, 길면 하루 이상). 그동안은 실패가 아니라 **보류**로 남겨 두고 다음 sync에서 자동으로 다시 시도합니다(공개·회원 전용 모두).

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

## 처음 셋업하기

다른 Mac·계정에서 처음부터 구성하는 순서입니다. 비밀값은 모두 레포 밖(`~/.ytsum/`, gitignore 파일, Supabase secrets)에 둡니다.

### 0. 준비물
- macOS + Xcode, [Flutter](https://docs.flutter.dev/get-started/install) (iOS 빌드)
- [uv](https://docs.astral.sh/uv/) (Python 3.12+)
- [Claude Code](https://claude.com/claude-code) CLI (`claude -p`로 요약)
- [Supabase CLI](https://supabase.com/docs/guides/cli), [Deno](https://deno.com/) (함수 테스트용)
- Google Cloud 계정 (YouTube Data API 키)
- 선택: Aside 브라우저·CLI (자막 폴백, 회원 전용 영상 요약)

### 1. Supabase 프로젝트
```bash
supabase login
supabase link --project-ref <project-ref>
supabase db push --linked                 # supabase/migrations/ 적용
```
대시보드에서 설정합니다.
- **Authentication → Sign In / Providers**: 이메일만 켜고 **Allow new users to sign up**은 끕니다.
- **Authentication → Users → Add user**: 본인 이메일로 사용자 1명을 만듭니다(비밀번호 없이, Auto Confirm).
- **Authentication → URL Configuration → Redirect URLs**: `com.hansejun.ytsummary://login-callback` 추가.
- **SQL Editor**: 본인을 앱 소유자로 등록합니다. 소유자만 데이터에 접근할 수 있습니다.
  ```sql
  insert into public.app_owner (user_id)
  select id from auth.users where email = '<본인 이메일>';
  ```

### 2. YouTube Data API 키
1. [Google Cloud Console](https://console.cloud.google.com/)에서 프로젝트를 만들거나 고릅니다.
2. **API 및 서비스 → 라이브러리**에서 **YouTube Data API v3**를 **사용 설정**합니다.
3. **API 및 서비스 → 사용자 인증 정보 → 사용자 인증 정보 만들기 → API 키**.
4. 만든 키의 **API 제한사항**을 **YouTube Data API v3**만 허용하도록 제한합니다.
   - 키는 Edge Function(서버)에서만 쓰므로 앱이나 레포에는 넣지 않습니다.
   - 애플리케이션 제한은 "없음"으로 둡니다. Edge Function의 호출 IP가 고정되지 않기 때문입니다.
5. 공개 데이터만 읽으므로 OAuth 동의 화면이나 결제 등록은 필요 없습니다.

### 3. Edge Function 시크릿·배포
셸 기록에 값이 남지 않도록 임시 파일로 등록하고 바로 지웁니다.
```bash
umask 077
python3 -c 'import secrets;print("INTAKE_TOKEN=" + secrets.token_urlsafe(32))' > /tmp/ytsum-secrets.env
printf 'YOUTUBE_API_KEY=%s\n' "$(pbpaste)" >> /tmp/ytsum-secrets.env   # API 키를 클립보드에 복사해 둔 상태에서
supabase secrets set --env-file /tmp/ytsum-secrets.env
supabase functions deploy intake
supabase functions deploy youtube
```
- `SUPABASE_URL`, 서비스 키는 Supabase가 함수에 자동으로 넣어 줍니다.
- `INTAKE_TOKEN` 값은 4단계의 `~/.ytsum/config.json`에도 같은 값으로 넣은 뒤 임시 파일을 지웁니다(`rm /tmp/ytsum-secrets.env`).
- 키를 바꿀 때는 `supabase secrets set --env-file …`만 다시 실행하면 됩니다(재배포 불필요).
- 등록 여부 확인: `supabase secrets list` (값 대신 해시만 표시).

### 4. worker (`ytsum`)
```bash
mkdir -p ~/.ytsum && chmod 700 ~/.ytsum
cd worker && uv sync
```
`~/.ytsum/.env` (권한 600):
```
YTSUM_DATABASE_URL=postgresql://postgres.<project-ref>:<DB 비밀번호>@<region>.pooler.supabase.com:5432/postgres
```
- 대시보드 **Connect → Session pooler** 연결 문자열을 씁니다.
- 그 밖의 선택 설정은 [worker/.env.example](worker/.env.example)에 있습니다.

`~/.ytsum/config.json` (권한 600):
```json
{ "intake_token": "<3단계의 INTAKE_TOKEN과 같은 값>" }
```
그다음 점검하고 자동 실행을 등록합니다.
```bash
uv run ytsum doctor
worker/scripts/install_schedule.sh
```

### 5. 앱
```bash
cd app
cp env.example.json env.json      # SUPABASE_URL, SUPABASE_ANON_KEY(또는 publishable 키) 채우기
ios/scripts/write_intake_secrets.sh
```
- 다른 Apple 계정으로 빌드하려면 Xcode에서 Runner·ShareExtension 타깃의 **Team**과 **Bundle Identifier**를 바꾸세요.
  - ShareExtension의 번들 ID는 Runner 번들 ID 뒤에 `.ShareExtension`을 붙인 형태여야 합니다.
- 빌드·설치는 위 **앱 빌드·설치**를 따릅니다.
- 처음 실행하면 이메일 로그인 링크로 로그인합니다(아이폰 메일 앱에서 링크 열기).

---

## 테스트

```bash
cd worker && uv run pytest               # worker
cd app && flutter analyze && flutter test   # 앱
deno test supabase/functions             # Edge Function 로직
app/ios/ShareExtension/Tests/run.sh      # 공유 확장 로직
```
