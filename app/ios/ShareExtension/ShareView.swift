import SwiftUI

// 앱 디자인 토큰 (다크 우선, 뉴트럴 그레이 + 인디고→바이올렛 포인트)
private enum DS {
    static let indigo = Color(red: 0x63 / 255, green: 0x66 / 255, blue: 0xF1 / 255)
    static let violet = Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)
    static let gradient = LinearGradient(colors: [indigo, violet], startPoint: .leading, endPoint: .trailing)

    static func dynamic(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
    static let bg = dynamic(dark: 0x0A0A0B, light: 0xFAFAFA)
    static let surface = dynamic(dark: 0x17171A, light: 0xFFFFFF)
    static let border = dynamic(dark: 0x2A2A2E, light: 0xE4E4E7)
    static let textPrimary = dynamic(dark: 0xFAFAFA, light: 0x18181B)
    static let textSecondary = dynamic(dark: 0xA1A1AA, light: 0x71717A)
    static let danger = Color(red: 0xEF / 255, green: 0x44 / 255, blue: 0x44 / 255)
    static let success = Color(red: 0x22 / 255, green: 0xC5 / 255, blue: 0x5E / 255)
}

struct ShareView: View {
    @ObservedObject var vm: ShareViewModel

    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()
            VStack(spacing: 16) {
                header
                content
                Spacer(minLength: 0)
            }
            .padding(20)
        }
        .preferredColorScheme(nil)
    }

    // MARK: 헤더
    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.gradient)
                Image(systemName: "text.badge.checkmark").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            }
            .frame(width: 28, height: 28)
            Text("YT Summary").font(.system(size: 17, weight: .semibold)).foregroundColor(DS.textPrimary)
            Spacer()
            Button { withAnimation { vm.showSettings.toggle() } } label: {
                Image(systemName: "gearshape").font(.system(size: 16)).foregroundColor(DS.textSecondary)
            }
            .accessibilityLabel("설정")
            Button("닫기") { vm.close() }
                .font(.system(size: 15)).foregroundColor(DS.textSecondary)
        }
    }

    // MARK: 본문
    @ViewBuilder private var content: some View {
        if vm.showSettings {
            settingsForm
        } else {
            switch vm.phase {
            case .loading:
                ProgressView().tint(DS.indigo).padding(.top, 40)
            case .noLink:
                messageCard(icon: "link.badge.plus", color: DS.textSecondary, text: "공유된 항목에서 YouTube 링크를 찾을 수 없습니다")
            case .ready, .sending, .failed:
                previewCard
                actions
                if case .failed(let o, _) = vm.phase { errorBanner(o) }
            case .done(let o):
                previewCard
                messageCard(icon: o.status == .success ? "checkmark.circle.fill" : "info.circle.fill",
                            color: o.status == .success ? DS.success : DS.indigo, text: o.message)
            }
        }
    }

    // MARK: 미리보기 카드
    private var previewCard: some View {
        HStack(alignment: .top, spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 4) {
                if let title = vm.preview?.title {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(DS.textPrimary).lineLimit(3)
                    if let ch = vm.preview?.channel {
                        Text(ch).font(.system(size: 13)).foregroundColor(DS.textSecondary).lineLimit(1)
                    }
                } else if vm.previewLoading {
                    RoundedRectangle(cornerRadius: 4).fill(DS.border).frame(height: 14)
                    RoundedRectangle(cornerRadius: 4).fill(DS.border).frame(width: 90, height: 12)
                } else {
                    Text(vm.link?.url.absoluteString ?? "").font(.system(size: 13)).foregroundColor(DS.textSecondary).lineLimit(3)
                }
                if vm.link?.isChannel == true {
                    Text("채널").font(.system(size: 11, weight: .medium)).foregroundColor(DS.violet)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(DS.border, lineWidth: 1))
    }

    @ViewBuilder private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if let url = vm.preview?.thumbnailURL {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { DS.border }
            } else {
                ZStack { DS.border; Image(systemName: "play.rectangle").foregroundColor(DS.textSecondary) }
            }
        }
        .frame(width: 112, height: 63)
        .clipShape(shape)
    }

    // MARK: 버튼
    private var actions: some View {
        let sending: QueueKind? = { if case .sending(let k) = vm.phase { return k }; return nil }()
        let busy = sending != nil
        let isChannel = vm.link?.isChannel == true
        return VStack(spacing: 10) {
            Button { vm.send(.summarize) } label: {
                HStack {
                    if sending == .summarize { ProgressView().tint(.white) }
                    Text("요약 예약")
                }
                .font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.gradient))
                .opacity(isChannel || busy ? 0.4 : 1)
            }
            .disabled(isChannel || busy)

            Button { vm.send(.subscribe) } label: {
                HStack {
                    if sending == .subscribe { ProgressView().tint(DS.indigo) }
                    Text("이 채널 구독")
                }
                .font(.system(size: 16, weight: .semibold)).foregroundColor(DS.textPrimary)
                .frame(maxWidth: .infinity).frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.surface))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(DS.border, lineWidth: 1))
                .opacity(busy ? 0.4 : 1)
            }
            .disabled(busy)
        }
    }

    private func errorBanner(_ o: QueueOutcome) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(DS.danger)
                Text(o.message).font(.system(size: 14)).foregroundColor(DS.textPrimary)
                Spacer(minLength: 0)
            }
            if o.retryable {
                Button("재시도") { vm.retry() }
                    .font(.system(size: 14, weight: .semibold)).foregroundColor(DS.indigo)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.danger.opacity(0.1)))
    }

    private func messageCard(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 20)).foregroundColor(color)
            Text(text).font(.system(size: 15, weight: .medium)).foregroundColor(DS.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(DS.border, lineWidth: 1))
    }

    // MARK: 설정 폼
    private var settingsForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("인테이크 설정").font(.system(size: 15, weight: .semibold)).foregroundColor(DS.textPrimary)
            field("인테이크 주소", text: $vm.serverField, secure: false)
            field("인테이크 토큰", text: $vm.tokenField, secure: true)
            Text("Mac에서 `ytsum intake-token --copy`로 복사한 값을 붙여넣으세요")
                .font(.system(size: 12)).foregroundColor(DS.textSecondary)
            Button { vm.saveSettings() } label: {
                Text("저장").font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.gradient))
            }
            .disabled(!ServerConfig(server: vm.serverField, token: vm.tokenField).isComplete)
            .opacity(ServerConfig(server: vm.serverField, token: vm.tokenField).isComplete ? 1 : 0.4)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.surface))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(DS.border, lineWidth: 1))
    }

    @ViewBuilder private func field(_ title: String, text: Binding<String>, secure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundColor(DS.textSecondary)
            Group {
                if secure { SecureField("", text: text) } else { TextField("", text: text) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(secure ? .default : .URL)
            .font(.system(size: 15)).foregroundColor(DS.textPrimary)
            .padding(.horizontal, 12).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(DS.bg))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(DS.border, lineWidth: 1))
        }
    }
}
