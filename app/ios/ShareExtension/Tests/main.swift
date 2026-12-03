// ShareCore.swift 로직 테스트 (XCTest 없이 swiftc로 실행)
// 실행: ios/ShareExtension/Tests/run.sh
import Foundation

var failures = 0
func check(_ cond: Bool, _ name: String, line: Int = #line) {
    if cond { print("ok   \(name)") } else { print("FAIL \(name) (line \(line))"); failures += 1 }
}
func link(_ s: String) -> YouTubeLink? { YouTubeLinkParser.firstLink(in: s) }

// URL 추출
check(link("https://youtu.be/dQw4w9WgXcQ?si=abc")?.videoID == "dQw4w9WgXcQ", "youtu.be")
check(link("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=10s")?.videoID == "dQw4w9WgXcQ", "watch")
check(link("https://m.youtube.com/watch?v=dQw4w9WgXcQ")?.videoID == "dQw4w9WgXcQ", "m.youtube")
check(link("https://www.youtube.com/live/abcDEF12345?feature=share")?.videoID == "abcDEF12345", "live")
check(link("https://youtube.com/shorts/abcDEF12345")?.videoID == "abcDEF12345", "shorts")
check(link("https://www.youtube.com/@some_handle")?.isChannel == true, "@handle")
check(link("https://www.youtube.com/channel/UCabcdefghijklmnopqrstuv")?.isChannel == true, "channel")
check(link("영상 보세요 https://youtu.be/dQw4w9WgXcQ 재밌어요.")?.videoID == "dQw4w9WgXcQ", "텍스트 속 URL")
check(link("(https://youtu.be/dQw4w9WgXcQ).")?.videoID == "dQw4w9WgXcQ", "끝 구두점")
check(link("youtu.be/dQw4w9WgXcQ")?.videoID == "dQw4w9WgXcQ", "스킴 생략")
check(link("https://example.com/watch?v=dQw4w9WgXcQ") == nil, "다른 도메인")
check(link("https://notyoutube.com/watch?v=dQw4w9WgXcQ") == nil, "유사 도메인")
check(link("https://www.youtube.com/") == nil, "홈")
check(link("https://www.youtube.com/watch") == nil, "v 없음")
check(link("hello") == nil, "일반 텍스트")

// 설정
let defURL = "https://zlfchatydncgmnfvbule.supabase.co/functions/v1/intake"
check(ServerConfig.defaultServer == defURL, "기본 인테이크 주소")
check(ServerConfig(server: "abc.supabase.co/functions/v1/intake", token: "t").baseURL?.absoluteString == "https://abc.supabase.co/functions/v1/intake", "스킴 보정(https)")
check(ServerConfig(server: "https://x.supabase.co/functions/v1/intake/", token: "t").baseURL?.absoluteString == "https://x.supabase.co/functions/v1/intake", "끝 슬래시")
check(!ServerConfig(server: "", token: "t").isComplete, "주소 비어있음")
check(!ServerConfig(server: "https://x", token: " ").isComplete, "토큰 비어있음")
check(ServerConfig.isLegacyLocalServer("http://127.0.0.1:8787"), "옛 로컬 주소 판별")
check(ServerConfig.isLegacyLocalServer("http://mac.local:8787/"), "옛 로컬 주소 판별(.local)")
check(!ServerConfig.isLegacyLocalServer(defURL), "새 주소는 로컬 아님")
let suite = UserDefaults(suiteName: "ytsum.test.\(UUID().uuidString)")!
let store = ConfigStore(defaults: suite)
check(store.load() == ServerConfig(server: ServerConfig.defaultServer, token: ""), "기본값")
store.save(ServerConfig(server: " https://a.example/intake ", token: " tok "))
check(store.load() == ServerConfig(server: "https://a.example/intake", token: "tok"), "저장/로드")

// 옛 설정 마이그레이션: 로컬 :8787 주소와 옛 토큰은 무시하고 새 기본값 사용
let oldSuite = UserDefaults(suiteName: "ytsum.test.old.\(UUID().uuidString)")!
oldSuite.set("http://127.0.0.1:8787", forKey: "ytsum.server")
oldSuite.set("old-local-token", forKey: "ytsum.token")
check(ConfigStore(defaults: oldSuite).load() == ServerConfig(server: ServerConfig.defaultServer, token: ""), "옛 로컬 설정 무시")
oldSuite.set("http://192.168.0.5:8787", forKey: "ytsum.intake.url")
check(ConfigStore(defaults: oldSuite).load().server == ServerConfig.defaultServer, "새 키에 로컬 주소가 있어도 기본값")
let keepSuite = UserDefaults(suiteName: "ytsum.test.keep.\(UUID().uuidString)")!
keepSuite.set("https://custom.example/intake", forKey: "ytsum.server")
check(ConfigStore(defaults: keepSuite).load().server == "https://custom.example/intake", "로컬이 아닌 옛 주소는 유지")

// 빌드에 포함된 토큰: 저장값이 없으면 사용, 저장값이 있으면 저장값 우선, 미치환 변수는 무시
let bundledSuite = UserDefaults(suiteName: "ytsum.test.bundled.\(UUID().uuidString)")!
let bundled = ConfigStore(defaults: bundledSuite, bundledToken: " built-in ")
check(bundled.load().token == "built-in" && bundled.load().isComplete, "빌드 토큰만으로 설정 완료")
bundledSuite.set("", forKey: "ytsum.intake.token")
check(bundled.load().token == "built-in", "빈 저장값이면 빌드 토큰")
bundled.save(ServerConfig(server: ServerConfig.defaultServer, token: "manual"))
check(bundled.load().token == "manual", "직접 저장한 토큰 우선")
check(ConfigStore(defaults: UserDefaults(suiteName: "ytsum.test.raw.\(UUID().uuidString)")!,
                  bundledToken: "$(YTSUM_INTAKE_TOKEN)").load().token == "", "미치환 빌드 변수 무시")

// 요청 생성
let cfg = ServerConfig(server: defURL + "/", token: "secret")
let req = QueueClient.makeRequest(config: cfg, sharedText: "https://youtu.be/dQw4w9WgXcQ", kind: .subscribe)!
check(req.url?.absoluteString == defURL, "요청 URL (경로 덧붙이지 않음)")
check(req.httpMethod == "POST", "POST")
check(req.value(forHTTPHeaderField: "Authorization") == "Bearer secret", "Bearer")
check(req.timeoutInterval == 10, "타임아웃 10s")
let body = try! JSONSerialization.jsonObject(with: req.httpBody!) as! [String: String]
check(body == ["url": "https://youtu.be/dQw4w9WgXcQ", "kind": "subscribe"], "본문")
check(QueueClient.makeRequest(config: ServerConfig(server: "", token: "t"), sharedText: "x", kind: .summarize) == nil, "잘못된 주소")

// 응답 매핑
func map(_ code: Int, _ json: String, _ kind: QueueKind = .summarize) -> QueueOutcome {
    QueueResponseMapper.map(statusCode: code, data: json.data(using: .utf8)!, kind: kind)
}
check(map(201, #"{"result":"queued","item":null}"#).message == "예약됨 · 다음 sync 때 요약됩니다", "queued")
check(map(201, #"{"result":"queued"}"#).status == .success, "queued 상태")
check(map(201, #"{"result":"already_queued"}"#).message == "이미 예약된 영상입니다", "already_queued")
check(map(201, #"{"result":"already_summarized","video_id":"x"}"#).message == "이미 요약된 영상입니다", "already_summarized")
check(map(401, #"{"error":{"code":"unauthorized","message":"x"}}"#).message == "토큰이 올바르지 않습니다", "401")
let o422 = map(422, #"{"error":{"code":"invalid_request","message":"영상 URL이 아닙니다"}}"#)
check(o422.message == "영상 URL이 아닙니다" && !o422.retryable, "422 서버 메시지")
check(map(500, "garbage").retryable, "500 재시도")
let net = QueueResponseMapper.mapNetworkError(URLError(.timedOut))
check(net.message == "서버에 연결할 수 없습니다 (인터넷 연결 확인)" && net.retryable, "네트워크 오류")

// oEmbed
check(OEmbed.makeURL(for: URL(string: "https://youtu.be/abc?x=1&y=2")!)?.absoluteString.contains("oembed?url=") == true, "oEmbed URL")
let p = OEmbed.parse(#"{"title":"제목","author_name":"채널","thumbnail_url":"https://i.ytimg.com/vi/x/hqdefault.jpg"}"#.data(using: .utf8)!)
check(p?.title == "제목" && p?.channel == "채널" && p?.thumbnailURL != nil, "oEmbed 파싱")
check(OEmbed.parse("not json".data(using: .utf8)!) == nil, "oEmbed 실패")

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
