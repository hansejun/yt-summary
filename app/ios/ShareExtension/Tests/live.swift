// ShareCore.swift 라이브 테스트: 실제 요청 빌더 + URLSession + 응답 매핑을 배포된 intake 함수에 대해 검증
// 실행: ios/ShareExtension/Tests/live.sh
import Foundation

var failures = 0
func check(_ cond: Bool, _ name: String, _ detail: String = "") {
    if cond { print("ok   \(name)") } else { print("FAIL \(name) \(detail)"); failures += 1 }
}

// 토큰은 런타임에 설정 파일에서 읽는다 (출력 금지)
let cfgURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ytsum/config.json")
guard let cfgData = try? Data(contentsOf: cfgURL),
      let cfgJSON = (try? JSONSerialization.jsonObject(with: cfgData)) as? [String: Any],
      let token = cfgJSON["intake_token"] as? String else {
    print("FAIL ~/.ytsum/config.json의 intake_token을 읽을 수 없음"); exit(1)
}

/// 실제 요청 빌더 + URLSession + 매핑을 거쳐 결과를 얻는다.
func post(server: String, token: String, text: String, kind: QueueKind = .summarize) async -> QueueOutcome {
    guard let req = QueueClient.makeRequest(config: ServerConfig(server: server, token: token), sharedText: text, kind: kind) else {
        return QueueOutcome(status: .failure, message: "요청 생성 실패", retryable: false)
    }
    do {
        let (data, resp) = try await URLSession.shared.data(for: req)
        return QueueResponseMapper.map(statusCode: (resp as! HTTPURLResponse).statusCode, data: data, kind: kind)
    } catch {
        return QueueResponseMapper.mapNetworkError(error)
    }
}

let live = ServerConfig.defaultServer
let videoURL = "https://youtu.be/XEzRZ35urlk"

func run() async {
    // 1) 영상 URL이 없는 텍스트 → 422 서버 메시지 (DB에 행을 만들지 않는 검증)
    let noURL = await post(server: live, token: token, text: "링크 없음")
    check(noURL.status == .failure && !noURL.retryable && noURL.message == "YouTube URL을 찾을 수 없습니다", "URL 없음 422 매핑", "got: \(noURL.message)")

    // 2) 잘못된 토큰
    let bad = await post(server: live, token: "wrong-token", text: videoURL)
    check(bad.message == "토큰이 올바르지 않습니다" && !bad.retryable, "잘못된 토큰 매핑", "got: \(bad.message)")

    // 3) 죽은 포트 → 연결 실패 메시지
    let dead = await post(server: "http://127.0.0.1:9", token: token, text: videoURL)
    check(dead.message == QueueClient.networkErrorMessage && dead.retryable, "연결 실패 매핑", "got: \(dead.message)")

    // 4) oEmbed 미리보기 (외부 네트워크)
    if let link = YouTubeLinkParser.firstLink(in: videoURL),
       let preview = await OEmbed.fetch(link: link.url) {
        check(preview.title?.contains("Google") == true, "oEmbed 제목에 Google 포함", "title: \(preview.title ?? "nil")")
    } else {
        check(false, "oEmbed 미리보기 조회 실패")
    }

    print(failures == 0 ? "\n모든 라이브 테스트 통과" : "\n\(failures)개 실패")
    exit(failures == 0 ? 0 : 1)
}

Task { await run() }
RunLoop.main.run()
