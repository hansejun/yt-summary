import SwiftUI
import UIKit

@MainActor
final class ShareViewModel: ObservableObject {
    enum Phase: Equatable {
        case loading                    // 공유 항목 읽는 중
        case noLink                     // YouTube URL 없음
        case ready
        case sending(QueueKind)
        case done(QueueOutcome)         // 성공/안내
        case failed(QueueOutcome, QueueKind)
    }

    @Published var phase: Phase = .loading
    @Published var link: YouTubeLink?
    @Published var sharedText: String = ""
    @Published var preview: VideoPreview?
    @Published var previewLoading = false

    @Published var showSettings = false
    @Published var serverField: String
    @Published var tokenField: String

    private let store = ConfigStore()
    private(set) var config: ServerConfig
    var onClose: (() -> Void)?

    init() {
        let c = store.load()
        config = c
        serverField = c.server
        tokenField = c.token
        showSettings = !c.isComplete
    }

    func setShared(text: String?) {
        guard let text, let found = YouTubeLinkParser.firstLink(in: text) else {
            phase = .noLink
            return
        }
        sharedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        link = found
        phase = .ready
        previewLoading = true
        Task {
            let p = await OEmbed.fetch(link: found.url)
            self.preview = p
            self.previewLoading = false
        }
    }

    func saveSettings() {
        let c = ServerConfig(server: serverField, token: tokenField)
        guard c.isComplete else { return }
        store.save(c)
        config = store.load()
        showSettings = false
    }

    func send(_ kind: QueueKind) {
        guard config.isComplete else { showSettings = true; return }
        guard let req = QueueClient.makeRequest(config: config, sharedText: sharedText, kind: kind) else {
            phase = .failed(QueueOutcome(status: .failure, message: "서버 주소가 올바르지 않습니다", retryable: false), kind)
            return
        }
        phase = .sending(kind)
        Task {
            let outcome: QueueOutcome
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                outcome = QueueResponseMapper.map(statusCode: code, data: data, kind: kind)
            } catch {
                outcome = QueueResponseMapper.mapNetworkError(error)
            }
            self.finish(outcome, kind: kind)
        }
    }

    private func finish(_ outcome: QueueOutcome, kind: QueueKind) {
        switch outcome.status {
        case .success, .info:
            UINotificationFeedbackGenerator().notificationOccurred(outcome.status == .success ? .success : .warning)
            phase = .done(outcome)
            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self.onClose?()
            }
        case .failure:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            phase = .failed(outcome, kind)
        }
    }

    func retry() {
        if case .failed(_, let kind) = phase { send(kind) }
    }

    func close() { onClose?() }
}
