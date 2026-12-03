import Foundation

// MARK: - 공유 URL 파싱

/// 공유 텍스트에서 찾은 YouTube 링크.
struct YouTubeLink: Equatable {
    let url: URL
    /// 채널 URL(/@handle, /channel/UC..., /c/, /user/)이면 true
    let isChannel: Bool
    let videoID: String?
}

enum YouTubeLinkParser {
    /// 텍스트 안의 URL 후보(스킴 생략 허용)
    private static let candidatePattern = #"(?<![A-Za-z0-9.-])(?:https?://)?(?:[A-Za-z0-9-]+\.)*(?:youtube\.com|youtu\.be)/[^\s<>"']*"#

    /// 텍스트에서 첫 번째 YouTube 링크를 찾는다. 없으면 nil.
    static func firstLink(in text: String) -> YouTubeLink? {
        guard let regex = try? NSRegularExpression(pattern: candidatePattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var raw = ns.substring(with: match.range)
            // 문장 끝 구두점 제거
            while let last = raw.last, ".,;:!?)]}".contains(last) { raw.removeLast() }
            if let link = parse(raw) { return link }
        }
        return nil
    }

    /// 단일 URL 문자열 파싱. YouTube 영상/채널이 아니면 nil.
    static func parse(_ string: String) -> YouTubeLink? {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.lowercased().hasPrefix("http") { s = "https://" + s }
        guard let url = URL(string: s), let host = url.host?.lowercased() else { return nil }

        let isShort = host == "youtu.be"
        let isYT = host == "youtube.com" || host.hasSuffix(".youtube.com")
        guard isShort || isYT else { return nil }

        let parts = url.path.split(separator: "/").map(String.init)

        if isShort {
            guard let id = parts.first, isVideoID(id) else { return nil }
            return YouTubeLink(url: url, isChannel: false, videoID: id)
        }
        guard let first = parts.first else { return nil }

        if first == "watch" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let v = comps?.queryItems?.first(where: { $0.name == "v" })?.value, isVideoID(v) {
                return YouTubeLink(url: url, isChannel: false, videoID: v)
            }
            return nil
        }
        if ["live", "shorts", "embed", "v"].contains(first) {
            guard parts.count >= 2, isVideoID(parts[1]) else { return nil }
            return YouTubeLink(url: url, isChannel: false, videoID: parts[1])
        }
        if first.hasPrefix("@") && first.count > 1 {
            return YouTubeLink(url: url, isChannel: true, videoID: nil)
        }
        if ["channel", "c", "user"].contains(first) && parts.count >= 2 {
            return YouTubeLink(url: url, isChannel: true, videoID: nil)
        }
        return nil
    }

    private static func isVideoID(_ s: String) -> Bool {
        s.count >= 6 && s.count <= 20 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

// MARK: - 설정

/// 인테이크(Supabase Edge Function) 주소와 토큰.
/// 필드명은 기존 호환을 위해 server를 유지한다.
struct ServerConfig: Equatable {
    static let defaultServer = "https://zlfchatydncgmnfvbule.supabase.co/functions/v1/intake"
    var server: String
    var token: String

    var isComplete: Bool { baseURL != nil && !token.trimmingCharacters(in: .whitespaces).isEmpty }

    /// 인테이크 URL. 스킴이 없으면 https://를 붙이고 끝의 '/'를 제거한다 (경로를 덧붙이지 않는다).
    var baseURL: URL? {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), url.host != nil else { return nil }
        return url
    }

    /// 예전 Mac 로컬 서버(:8787) 주소인지 — 마이그레이션 판단용
    static func isLegacyLocalServer(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.hasSuffix(":8787") || t.contains(":8787/")
    }
}

/// 익스텐션 자체 UserDefaults에 설정을 저장한다 (App Group 불필요).
struct ConfigStore {
    private let defaults: UserDefaults
    // 새 키: 예전 값(ytsum.server / ytsum.token)과 분리해 옛 로컬 서버 토큰이 섞이지 않게 한다
    private let serverKey = "ytsum.intake.url"
    private let tokenKey = "ytsum.intake.token"
    private let legacyServerKey = "ytsum.server"

    /// 빌드 때 넣은 토큰 (Info.plist `YTSumIntakeToken` ← ShareExtension.xcconfig). 없으면 빈 문자열.
    private let bundledToken: String

    init(defaults: UserDefaults = .standard, bundledToken: String? = nil) {
        self.defaults = defaults
        let raw = bundledToken ?? (Bundle.main.object(forInfoDictionaryKey: "YTSumIntakeToken") as? String) ?? ""
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 빌드 변수가 치환되지 않은 경우("$(...)")는 무시
        self.bundledToken = t.hasPrefix("$(") ? "" : t
    }

    func load() -> ServerConfig {
        var server = defaults.string(forKey: serverKey)
        if server == nil, let legacy = defaults.string(forKey: legacyServerKey),
           !ServerConfig.isLegacyLocalServer(legacy) {
            server = legacy  // 로컬 서버가 아닌 예전 값만 이어받는다
        }
        if let s = server, ServerConfig.isLegacyLocalServer(s) { server = nil }
        // 직접 저장한 토큰이 우선, 없으면 빌드에 포함된 토큰을 쓴다 → 보통은 입력할 필요가 없다
        let savedToken = defaults.string(forKey: tokenKey).flatMap { $0.isEmpty ? nil : $0 }
        return ServerConfig(server: server ?? ServerConfig.defaultServer,
                            token: savedToken ?? bundledToken)
    }

    func save(_ config: ServerConfig) {
        defaults.set(config.server.trimmingCharacters(in: .whitespacesAndNewlines), forKey: serverKey)
        defaults.set(config.token.trimmingCharacters(in: .whitespacesAndNewlines), forKey: tokenKey)
    }
}

// MARK: - 요청/응답

enum QueueKind: String {
    case summarize
    case subscribe
}

enum QueueClient {
    static let timeout: TimeInterval = 10

    /// 인테이크 POST 요청 생성 (설정 주소로 직접 전송, 경로를 덧붙이지 않는다). 주소가 잘못되면 nil.
    static func makeRequest(config: ServerConfig, sharedText: String, kind: QueueKind) -> URLRequest? {
        guard let url = config.baseURL else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("Bearer \(config.token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = ["url": sharedText, "kind": kind.rawValue]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return req
    }

    static let networkErrorMessage = "서버에 연결할 수 없습니다 (인터넷 연결 확인)"
}

/// 화면에 보여줄 처리 결과
struct QueueOutcome: Equatable {
    enum Status: Equatable { case success, info, failure }
    let status: Status
    let message: String
    /// 재시도 버튼 노출 여부 (네트워크/서버 오류)
    let retryable: Bool
}

enum QueueResponseMapper {
    static func map(statusCode: Int, data: Data, kind: QueueKind = .summarize) -> QueueOutcome {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        if (200..<300).contains(statusCode) {
            switch json?["result"] as? String {
            case "queued":
                let msg = kind == .subscribe ? "구독 예약됨 · 다음 sync 때 반영됩니다" : "예약됨 · 다음 sync 때 요약됩니다"
                return QueueOutcome(status: .success, message: msg, retryable: false)
            case "already_queued":
                return QueueOutcome(status: .info, message: "이미 예약된 영상입니다", retryable: false)
            case "already_summarized":
                return QueueOutcome(status: .info, message: "이미 요약된 영상입니다", retryable: false)
            default:
                return QueueOutcome(status: .failure, message: "서버 응답을 해석할 수 없습니다", retryable: true)
            }
        }
        if statusCode == 401 {
            return QueueOutcome(status: .failure, message: "토큰이 올바르지 않습니다", retryable: false)
        }
        let serverMessage = ((json?["error"] as? [String: Any])?["message"] as? String)
        if statusCode == 422 {
            return QueueOutcome(status: .failure, message: serverMessage ?? "요청을 처리할 수 없습니다", retryable: false)
        }
        return QueueOutcome(status: .failure, message: serverMessage ?? "서버 오류 (HTTP \(statusCode))", retryable: true)
    }

    /// URLSession 오류(연결 실패, 타임아웃 등)
    static func mapNetworkError(_ error: Error) -> QueueOutcome {
        QueueOutcome(status: .failure, message: QueueClient.networkErrorMessage, retryable: true)
    }
}

// MARK: - oEmbed 미리보기

struct VideoPreview: Equatable {
    let title: String?
    let channel: String?
    let thumbnailURL: URL?
}

enum OEmbed {
    static let timeout: TimeInterval = 5

    static func makeURL(for link: URL) -> URL? {
        var c = URLComponents(string: "https://www.youtube.com/oembed")
        c?.queryItems = [URLQueryItem(name: "url", value: link.absoluteString),
                         URLQueryItem(name: "format", value: "json")]
        return c?.url
    }

    static func parse(_ data: Data) -> VideoPreview? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let title = json["title"] as? String
        let channel = json["author_name"] as? String
        let thumb = (json["thumbnail_url"] as? String).flatMap(URL.init(string:))
        if title == nil && channel == nil && thumb == nil { return nil }
        return VideoPreview(title: title, channel: channel, thumbnailURL: thumb)
    }

    /// 실패(타임아웃·4xx 등)하면 nil — 호출 쪽에서 URL만 보여준다.
    static func fetch(link: URL, session: URLSession = .shared) async -> VideoPreview? {
        guard let url = makeURL(for: link) else { return nil }
        let req = URLRequest(url: url, timeoutInterval: timeout)
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }
}
