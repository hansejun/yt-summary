import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// NSExtensionPrincipalClass — SwiftUI 화면을 호스팅한다.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let viewModel = ShareViewModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        viewModel.onClose = { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: ShareView(vm: viewModel))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)

        Task { [weak self] in
            let text = await self?.extractSharedText()
            self?.viewModel.setShared(text: text)
        }
    }

    /// 첨부(public.url / public.plain-text)와 본문 텍스트에서 YouTube URL이 든 첫 문자열을 찾는다.
    private func extractSharedText() async -> String? {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        var candidates: [String] = []
        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let obj = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) {
                    if let url = obj as? URL { candidates.append(url.absoluteString) }
                    else if let s = obj as? String { candidates.append(s) }
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let obj = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    if let s = obj as? String { candidates.append(s) }
                    else if let url = obj as? URL { candidates.append(url.absoluteString) }
                }
            }
            if let t = item.attributedContentText?.string { candidates.append(t) }
        }
        return candidates.first { YouTubeLinkParser.firstLink(in: $0) != nil } ?? candidates.first
    }
}
