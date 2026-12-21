import SwiftUI

@main
struct TinglanApp: App {
    var body: some Scene { WindowGroup { PlayerScreen() } }
}

extension Color {
    static let lagoon = Color(red: 0.02, green: 0.40, blue: 0.48)
    static let ink = Color(red: 0.055, green: 0.20, blue: 0.28)
    static let sea = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.37, green: 0.85, blue: 0.81, alpha: 1)
            : UIColor(red: 0, green: 0.36, blue: 0.43, alpha: 1)
    })
    static let shore = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground
            : UIColor(red: 0.946, green: 0.967, blue: 0.973, alpha: 1)
    })
}

enum Panel: String, Identifiable {
    case settings, history, address, sources, sample
    var id: String { rawValue }
}

struct PlayerScreen: View {
    @StateObject private var browser = Browser()
    @StateObject private var live = LiveSession()
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var vertical
    @State private var panel: Panel?
    @State private var focus = false
    @AppStorage("overlay") private var overlay = false

    var body: some View {
        ZStack {
            Color.shore.ignoresSafeArea()
            if browser.home {
                StartPage(browser: browser, live: live, panel: $panel)
            } else {
                content
            }
            if let run = live.run {
                TranslationHost(run: run, model: live).id(run.id)
            }
        }
        .tint(.sea)
        .onAppear { browser.bind(to: live) }
        .onChange(of: phase) { _, value in
            if value == .background { live.stop() }
        }
        .onChange(of: live.active) { _, active in if !active { focus = false } }
        .sheet(item: $panel) { kind in
            Group {
                switch kind {
                case .settings: Preferences(browser: browser, live: live)
                case .history: TranscriptView(live: live)
                case .address: AddressSheet(browser: browser)
                case .sources: SourceChooser(live: live).presentationDetents([.medium, .large])
                case .sample: OfflineTrial(language: live.language)
                }
            }.tint(.sea)
        }
        .alert("翻译已停止", isPresented: Binding(get: { live.problem != nil }, set: { if !$0 { live.problem = nil } })) {
            Button("切换来源") { panel = .sources }
            Button("知道了", role: .cancel) {}
        } message: { Text(live.problem ?? "") }
        .alert("网页未能打开", isPresented: Binding(get: { browser.problem != nil }, set: { if !$0 { browser.problem = nil } })) {
            Button("编辑地址") { panel = .address }
            Button("返回首页", role: .cancel) { browser.goHome() }
        } message: { Text(browser.problem ?? "") }
    }

    private var content: some View {
        let floating = overlay || focus || vertical == .compact
        return VStack(spacing: 0) {
            if !focus { locationBar }
            ZStack(alignment: .bottom) {
                BrowserView(browser: browser)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if live.active && floating {
                    SubtitleBand(live: live, floating: true) { panel = .sources }
                        .frame(maxWidth: 760)
                        .padding(.horizontal, 10).padding(.bottom, 8)
                }
            }
            if live.active && !floating {
                SubtitleBand(live: live, floating: false) { panel = .sources }
            }
            if focus {
                HStack(spacing: 22) {
                    Button { panel = .history } label: { Label("记录", systemImage: "text.alignleft") }
                    Spacer()
                    Button { live.stop() } label: { Label("停止", systemImage: "stop.fill").foregroundStyle(.red) }
                    Button { focus = false } label: { Label("退出专注", systemImage: "arrow.down.right.and.arrow.up.left") }
                }.font(.subheadline.bold()).padding(.horizontal, 16).frame(height: 40)
            } else {
                actionBar
            }
        }
    }

    private var locationBar: some View {
        HStack(spacing: 2) {
            tool("house", "首页") { browser.goHome() }
            Button { panel = .address } label: {
                HStack(spacing: 7) {
                    Image(systemName: browser.url?.scheme == "https" ? "lock.fill" : "globe").font(.caption)
                    Text(browser.url?.host ?? "输入网址或搜索").font(.subheadline).lineLimit(1)
                    Spacer(minLength: 2)
                }.padding(.leading, 12).frame(height: 36)
            }.foregroundStyle(.primary)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            .overlay(alignment: .trailing) {
                Button {
                    if browser.loading { browser.view.stopLoading() } else { browser.view.reload() }
                } label: {
                    Image(systemName: browser.loading ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 38, height: 36)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
                }.accessibilityLabel(browser.loading ? "停止加载" : "重新加载")
            }
            tool(browser.saved ? "bookmark.fill" : "bookmark", browser.saved ? "取消收藏" : "收藏") { browser.toggleBookmark() }
            Menu {
                Button("字幕记录", systemImage: "text.alignleft") { panel = .history }
                Button("翻译设置", systemImage: "slider.horizontal.3") { panel = .settings }
                if let url = browser.url {
                    ShareLink(item: url) { Label("分享网页", systemImage: "square.and.arrow.up") }
                }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 39, height: 44) }
            .accessibilityLabel("更多")
        }
        .padding(.horizontal, 5).padding(.vertical, 3)
        .overlay(alignment: .bottom) {
            if browser.loading { GeometryReader { proxy in Color.sea.frame(width: proxy.size.width * browser.progress) }.frame(height: 2) }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 4) {
            if live.active {
                tool("text.alignleft", "字幕记录") { panel = .history }
                tool("arrow.up.left.and.arrow.down.right", "专注观看") { focus = true }
            } else {
                tool("chevron.left", "后退") { browser.view.goBack() }.disabled(!browser.canBack)
                tool("chevron.right", "前进") { browser.view.goForward() }.disabled(!browser.canForward)
            }
            Spacer(minLength: 1)
            Button { panel = .sources } label: {
                HStack(spacing: 5) {
                    Image(systemName: live.mode.symbol)
                    Text(live.language.title)
                    Image(systemName: "chevron.up").font(.caption2.bold())
                }.font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75).frame(minHeight: 44)
            }.accessibilityLabel("原文\(live.language.title)，\(live.mode.title)，切换来源")
            Spacer(minLength: 1)
            Button { if live.active { live.stop() } else { live.start() } } label: {
                HStack(spacing: 7) {
                    Image(systemName: live.active ? "stop.fill" : "waveform")
                    Text(live.active ? "停止翻译" : "实时翻译").lineLimit(1)
                }.font(.subheadline.bold()).foregroundStyle(.white).padding(.horizontal, 16)
                 .frame(height: 44).background(live.active ? Color(red: 0.72, green: 0.24, blue: 0.20) : .lagoon, in: Capsule())
            }
        }.frame(maxWidth: 720)
        .padding(.horizontal, 12).padding(.vertical, vertical == .compact ? 3 : 9)
    }

    private func tool(_ symbol: String, _ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(width: 39, height: 44)
        }.accessibilityLabel(title)
    }
}

struct SubtitleBand: View {
    @ObservedObject var live: LiveSession
    let floating: Bool
    let choose: () -> Void
    @AppStorage("bilingual") private var bilingual = true
    @AppStorage("subtitleSize") private var size = 22.0
    @AppStorage("upper") private var upper = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                if live.ready {
                    Circle().fill(live.hearing || live.mode == .captions ? Color.mint : Color.white.opacity(0.45))
                        .frame(width: 7, height: 7)
                } else { ProgressView().controlSize(.mini).tint(.white) }
                Text(live.mode.title + "  ·  " + live.language.title + " → 中文")
                Spacer()
                Text("本机翻译")
            }.foregroundStyle(.white.opacity(0.76)).font(.caption.weight(.medium))
            if let hint = live.hint {
                Button(action: choose) {
                    HStack {
                        Text(hint).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }.font(.subheadline).foregroundStyle(Color(red: 1, green: 0.85, blue: 0.65))
                }
            } else if live.translation.isEmpty && live.source.isEmpty {
                Text(live.status).foregroundStyle(.white.opacity(0.86)).font(.callout)
            } else {
                if bilingual && upper { original }
                if !live.translation.isEmpty {
                    Text(live.translation).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                        .lineLimit(floating ? 3 : 5).minimumScaleFactor(0.72)
                }
                if bilingual && !upper { original }
                if !bilingual && live.translation.isEmpty { Text("正在翻译…").foregroundStyle(.white) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color(red: 0.025, green: 0.09, blue: 0.125).opacity(floating ? 0.85 : 1),
                    in: RoundedRectangle(cornerRadius: floating ? 16 : 0))
        .allowsHitTesting(live.hint != nil)
    }

    private var original: some View {
        Text(live.source).font(.system(size: max(13, size * 0.72)))
            .foregroundStyle(.white.opacity(0.78)).lineLimit(2).minimumScaleFactor(0.75)
    }
}
