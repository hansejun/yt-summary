# ShareExtension (YT Summary 공유 확장)

YouTube 앱(또는 Safari)에서 영상을 **공유 → YT Summary** 로 보내면, Supabase Edge Function `intake`에 예약을 등록하는 네이티브 Share Extension입니다. (PLAN §9.4, API: `docs/api.md`)

## 동작 방식
1. `ShareViewController`(NSExtensionPrincipalClass)가 SwiftUI 화면(`ShareView`)을 호스팅한다.
2. 공유 항목(`public.url`, `public.plain-text`, 본문 텍스트)에서 첫 YouTube URL을 찾는다.
   (`youtu.be/`, `/watch?v=`, `/live/`, `/shorts/`, `m.youtube.com`, `/@handle`, `/channel/UC...`)
3. YouTube oEmbed(5초 타임아웃)로 썸네일·제목·채널 미리보기. 실패하면 URL만 표시.
4. **요약 예약**(채널 URL이면 비활성) / **이 채널 구독** → `POST {인테이크 주소}` (경로를 덧붙이지 않음, `Authorization: Bearer <INTAKE_TOKEN>`, 10초 타임아웃).
5. 결과: 예약됨 / 이미 예약됨 / 이미 요약됨 / 토큰 오류 / 서버 메시지 / 연결 실패(재시도 버튼). 성공 시 햅틱 후 약 1.2초 뒤 자동으로 닫힌다.

## 파일 구성
| 파일 | 역할 |
|------|------|
| `ShareCore.swift` | UI 비의존 로직: URL 추출, 설정 저장(`UserDefaults.standard`), 요청 생성, 응답→메시지 매핑, oEmbed |
| `ShareViewModel.swift` | 상태 관리, 네트워크 호출, 햅틱, 자동 닫기 |
| `ShareView.swift` | SwiftUI 화면 (다크 우선, 인디고→바이올렛 포인트) |
| `ShareViewController.swift` | 공유 항목 추출 + 호스팅 |
| `Info.plist` | 활성화 규칙(웹 URL 1개 / 텍스트), (로컬 네트워크 ATS 예외/사용 문구 없음 — HTTPS만 사용) |
| `Tests/` | 로직 테스트 (`Tests/run.sh`) |

## 처음 설정
인테이크 토큰은 **빌드에 포함**되므로 공유할 때 따로 입력하지 않는다.

1. 빌드 전에 한 번 실행: `app/ios/scripts/write_intake_secrets.sh`
   - `~/.ytsum/config.json`의 `intake_token`을 `ShareExtension/IntakeSecrets.xcconfig`(gitignore)에 기록한다.
   - `ShareExtension.xcconfig`가 이 파일을 포함하고, `Info.plist`의 `YTSumIntakeToken`으로 앱에 들어간다.
   - 토큰을 교체했다면 다시 실행한 뒤 재빌드한다.
2. 앱을 기기/시뮬레이터에 설치한 뒤 공유 시트에서 **YT Summary**를 선택.
   - 처음에는 목록 맨 끝 **더 보기**에서 `YT Summary`를 켜고(즐겨찾기 추가) 선택한다.
3. 바로 **요약 예약**을 누르면 된다.
   - 기본 인테이크 주소: `https://zlfchatydncgmnfvbule.supabase.co/functions/v1/intake`
   - 헤더의 톱니바퀴(설정)에서 주소·토큰을 직접 바꿀 수 있다. 직접 저장한 토큰이 빌드에 포함된 토큰보다 우선한다.
   - 설정은 익스텐션 자체 `UserDefaults.standard`(키 `ytsum.intake.url`/`ytsum.intake.token`)에 저장되며 메인 앱과 공유하지 않는다 (App Group 미사용).

## 무료 Apple ID 서명 참고
- **Runner**와 **ShareExtension** 두 타깃 모두 Xcode의 Signing & Capabilities에서 **같은 개인 팀(Personal Team)** 을 선택해야 한다.
- 번들 ID: 앱 `com.hansejun.ytSummary`, 확장 `com.hansejun.ytSummary.ShareExtension` (확장은 반드시 앱 ID의 하위여야 함). 다른 사람이 이미 쓰는 ID면 두 타깃 모두 고유한 ID로 바꾼다 (확장 = 앱 ID + `.ShareExtension`).
- App Group 등 capability를 쓰지 않으므로 무료 계정으로 서명 가능. 서명은 7일 후 만료되므로 주 1회 Xcode로 재설치한다.
- 시뮬레이터는 서명 설정 없이 동작한다.

## 타깃 추가/재생성
`project.pbxproj`를 손으로 고치지 않고 스크립트로 관리한다 (멱등):
```
cd app/ios && ruby scripts/add_share_extension.rb
```

## 테스트
```
app/ios/ShareExtension/Tests/run.sh      # URL 추출·설정 마이그레이션·요청 생성·응답 매핑·oEmbed 파싱 (swiftc로 실행)
app/ios/ShareExtension/Tests/live.sh     # 배포된 intake 함수 대상 라이브 검사 (토큰은 ~/.ytsum/config.json)
cd app && flutter build ios --simulator --debug   # Runner.app/PlugIns/ShareExtension.appex 생성 확인
```
시뮬레이터에서 등록 확인: `xcrun simctl spawn booted pluginkit -mAvvv -p com.apple.share-services | grep ytsum`
