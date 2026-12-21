import SwiftUI
import Translation

struct SourceChooser: View {
    @ObservedObject var live: LiveSession
    @Environment(\.dismiss) private var dismiss
    @State private var language: SourceLanguage = .japanese
    @State private var input: InputMode = .playback

    var body: some View {
        NavigationStack {
            Form {
                Picker("直播原文", selection: $language) {
                    ForEach(SourceLanguage.allCases) { Text($0.title).tag($0) }
                }
                Section {
                    ForEach(InputMode.allCases) { option in
                        Button {
                            input = option
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: option.symbol).frame(width: 24).foregroundStyle(Color.sea)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.title).font(.subheadline.bold()).foregroundStyle(.primary)
                                    Text(option.explanation).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: input == option ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(input == option ? Color.sea : Color.secondary.opacity(0.4))
                            }.padding(.vertical, 4).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                } footer: {
                    if live.active { Text("切换来源或语言会结束当前字幕记录并重新翻译。") }
                }
            }
            .navigationTitle("翻译来源").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        let restart = live.active && (live.language != language || live.mode != input)
                        if restart { live.stop() }
                        live.language = language
                        live.mode = input
                        dismiss()
                        if restart { live.start() }
                    }
                }
            }
            .onAppear { language = live.language; input = live.mode }
        }
    }
}

struct Preferences: View {
    @ObservedObject var browser: Browser
    @ObservedObject var live: LiveSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("overlay") private var overlay = false
    @AppStorage("bilingual") private var bilingual = true
    @AppStorage("upper") private var upper = false
    @AppStorage("subtitleSize") private var size = 22.0
    @State private var confirm = false
    @State private var cleared = false

    var body: some View {
        NavigationStack {
            Form {
                Section("字幕预览") {
                    VStack(alignment: .leading, spacing: 6) {
                        if upper && bilingual { Text("おはようございます。").font(.subheadline).foregroundStyle(.secondary) }
                        Text("早上好。").font(.system(size: size, weight: .semibold))
                        if !upper && bilingual { Text("おはようございます。").font(.subheadline).foregroundStyle(.secondary) }
                    }.padding(.vertical, 6)
                    HStack {
                        Text("字号")
                        Slider(value: $size, in: 16...32, step: 1)
                        Text("\(Int(size))").monospacedDigit()
                    }
                    Toggle("同时显示原文", isOn: $bilingual)
                    if bilingual { Toggle("原文在上方", isOn: $upper) }
                    Toggle("竖屏悬浮字幕", isOn: $overlay)
                }
                Section("浏览与隐私") {
                    Label("语音识别和翻译在本机进行。首次使用可能需要下载苹果语言包。网页、搜索和直播播放仍需联网。", systemImage: "iphone")
                    Label("内录只处理本应用可取得的声音。听澜不保存音视频，也不允许网页调用摄像头或麦克风。", systemImage: "lock")
                    Label("请留在应用内播放。进入系统全屏可能遮住字幕，可用底部专注模式代替。切到后台会停止翻译。", systemImage: "rectangle.inset.filled")
                    Button(cleared ? "已清除网站数据" : "清除网站数据", role: .destructive) { confirm = true }
                        .disabled(cleared)
                }.font(.subheadline)
                Section {
                    LabeledContent("听澜", value: "1.0.0")
                }
            }
            .navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("将停止翻译、清除网站缓存和登录信息，保留收藏。", isPresented: $confirm, titleVisibility: .visible) {
                Button("清除", role: .destructive) {
                    Task { await browser.clearData(); cleared = true }
                }
            }
        }
    }
}

struct TranscriptView: View {
    @ObservedObject var live: LiveSession
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            Group {
                if live.history.isEmpty {
                    ContentUnavailableView("还没有字幕", systemImage: "captions.bubble",
                                           description: Text("完成翻译的句子会出现在这里。"))
                } else {
                    List {
                        Section {
                            ForEach(live.history.reversed()) { line in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(line.time, style: .time).font(.caption).foregroundStyle(.secondary)
                                    Text(line.translated).font(.body.weight(.medium))
                                    Text(line.source).font(.subheadline).foregroundStyle(.secondary)
                                }.padding(.vertical, 4).textSelection(.enabled)
                            }
                        } header: { Text("新句在前 · 最多保留 160 句") }
                          footer: { Text("仅保存在内存中，下一次开始翻译或退出应用时清空。") }
                    }
                }
            }
            .navigationTitle("字幕记录").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !live.history.isEmpty {
                    ToolbarItem(placement: .cancellationAction) { Button("清空", role: .destructive) { confirm = true } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .confirmationDialog("清空当前字幕记录？", isPresented: $confirm, titleVisibility: .visible) {
                Button("清空", role: .destructive) { live.clearHistory() }
            }
        }
    }
}

struct OfflineTrial: View {
    let language: SourceLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var result = ""
    @State private var problem: String?
    @State private var preparing = false
    @State private var configuration: TranslationSession.Configuration?

    private var sample: String {
        switch language {
        case .japanese: return "こんばんは。今日のライブ配信を始めます。"
        case .english: return "Good evening. Welcome to tonight's live stream."
        case .korean: return "안녕하세요. 지금부터 생방송을 시작하겠습니다."
        case .french: return "Bonsoir et bienvenue dans cette émission en direct."
        case .spanish: return "Buenas noches. Comenzamos la transmisión en vivo."
        case .german: return "Guten Abend, willkommen zur Liveübertragung."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(language.title) {
                    TextField("输入\(language.title)", text: $input, axis: .vertical)
                        .lineLimit(2...5).disabled(preparing)
                    Button {
                        preparing = true
                        problem = nil
                        result = ""
                        if configuration == nil {
                            configuration = .init(source: language.language, target: SourceLanguage.target)
                        } else { configuration?.invalidate() }
                    } label: {
                        HStack {
                            if preparing { ProgressView() }
                            Text(preparing ? "正在准备并翻译…" : "翻译成简体中文")
                        }
                    }.disabled(preparing || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !result.isEmpty {
                    Section("简体中文") { Text(result).font(.title3.weight(.medium)).textSelection(.enabled) }
                }
                if let problem { Section { Text(problem).foregroundStyle(.red) } }
                Section {
                    Text("首次使用请允许系统下载翻译语言包。下载后可开启飞行模式，输入另一句原文验证本机翻译。此处只测试文字翻译，语音模型将在首次收听时准备。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("本机试译").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onAppear { if input.isEmpty { input = sample } }
            .translationTask(configuration) { session in
                defer { preparing = false }
                do {
                    try await session.prepareTranslation()
                    result = try await session.translate(input).targetText
                } catch {
                    problem = "未能完成本机翻译。请检查语言包和可用空间。\n\(error.localizedDescription)"
                }
            }
        }
    }
}
