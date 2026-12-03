# YT Summary 앱 (Flutter, iOS)

Supabase에 저장된 YouTube 요약을 읽고, 공유로 요약을 예약하는 개인용 앱입니다.
로그인은 이메일 매직 링크(비밀번호 없음)만 사용합니다.

## 설정

```sh
cp env.example.json env.json   # SUPABASE_URL, SUPABASE_ANON_KEY 채우기 (env.json은 gitignore)
```

설정이 없으면 앱이 "앱 설정이 없습니다" 안내 화면을 보여줍니다.

## 실행 / 빌드

```sh
flutter run --dart-define-from-file=env.json
flutter build ios --release --dart-define-from-file=env.json
```

Supabase 없이 샘플 데이터로 데모: `flutter run --dart-define=USE_FAKE=true`
(설정 화면의 "가짜 데이터 모드"로도 전환 가능).

## 로그인 흐름

1. 이메일 입력 → "로그인 링크 보내기" (`signInWithOtp`, `shouldCreateUser: false`)
2. iPhone 메일 앱에서 링크를 누르면 `com.hansejun.ytsummary://login-callback`으로 앱이 열리고 세션이 만들어집니다.
3. 라우터가 세션 상태에 따라 로그인 화면/피드로 이동합니다.

## 테스트

```sh
flutter analyze
flutter test
```
