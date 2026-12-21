import SwiftUI
import Translation

struct CaptionLine: Identifiable {
    let id: Int
    let source: String
    let translated: String
    let time: Date
}

struct LiveRun: Identifiable {
    let id = UUID()
    let language: SourceLanguage
    let mode: InputMode
}

@MainActor
final class LiveSession: ObservableObject {
    @Published var language = SourceLanguage(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .japanese {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }
    // Never persist mic selection as the default across launches.
    @Published var mode: InputMode = .playback
    @Published private(set) var run: LiveRun?
    @Published private(set) var ready = false
    @Published private(set) var status = ""
    @Published private(set) var hint: String?
    @Published private(set) var source = ""
    @Published private(set) var translation = ""
    @Published private(set) var history: [CaptionLine] = []
    @Published private(set) var hearing = false
    @Published var problem: String?
    private var audio: AudioInput?
    private var speech: SpeechEngine?
    private var segmenter = Segmenter()
    private var queue = TranslationQueue()
    private var lastSound = -Double.infinity
    private var lastWords = -Double.infinity
    private var lastKey = ""
    private var lastCue = ""
    private var started = 0.0
    private var previousID = -1
    private var currentSource = ""
    private var currentTarget = ""
    private var wasIdleDisabled = false

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var active: Bool { run != nil }
    var captionToken: String? { ready && run?.mode == .captions ? run?.id.uuidString : nil }

    func start(_ chosen: InputMode? = nil) {
        stop()
        if let chosen { mode = chosen }
        problem = nil
        history = []
        source = ""
        translation = ""
        segmenter = Segmenter()
        queue = TranslationQueue()
        previousID = -1
        currentSource = ""
        currentTarget = ""
        lastKey = ""
        lastCue = ""
        lastSound = -.infinity
        lastWords = -.infinity
        status = "正在准备离线翻译…"
        run = LiveRun(language: language, mode: mode)
    }

    func stop() {
        guard active else { return }
        run = nil
        if ready { UIApplication.shared.isIdleTimerDisabled = wasIdleDisabled }
        ready = false
        hint = nil
        hearing = false
        speech?.stop()
        speech = nil
        audio?.stop()
        audio = nil
        if !currentSource.isEmpty && history.last?.id != previousID {
            append(CaptionLine(id: previousID, source: currentSource, translated: currentTarget, time: Date()))
        }
        source = ""
        translation = ""
    }

    func clearHistory() { history = [] }

    private func fail(_ message: String, id: UUID) {
        guard run?.id == id else { return }
        stop()
        problem = message
    }

    func process(_ session: TranslationSession, request: LiveRun) async {
        let id = request.id
        guard run?.id == id else { return }
        do {
            let availability = await LanguageAvailability().status(from: request.language.language, to: SourceLanguage.target)
            guard run?.id == id else { return }
            if availability == .unsupported { throw LiveIssue("系统暂不支持这个语言组合，请更换语言。") }
            if availability != .installed { status = "请允许下载离线翻译语言包…" }
            try await session.prepareTranslation()
            guard run?.id == id else { return }
            if request.mode != .captions {
                status = "正在准备本机识别…"
                let input = AudioInput()
                audio = input
                let onFailure: SpeechEngine.Failure = { [weak self] message in self?.fail(message, id: id) }
                let engine = SpeechEngine(update: { [weak self] text, final in
                    guard let self, self.run?.id == id else { return }
                    self.receive(text, final: final)
                }, sound: { [weak self] in
                    guard let self, self.run?.id == id else { return }
                    self.lastSound = self.now
                }, failure: onFailure)
                speech = engine
                try await engine.prepare(request.language, feed: input.feed) { [weak self] message in
                    guard self?.run?.id == id else { return }
                    self?.status = message
                }
                guard run?.id == id else { return }
                status = request.mode == .playback ? "请允许内录，只处理声音…" : "正在开启麦克风…"
                try await input.start(request.mode, failure: onFailure)
                guard run?.id == id else { return }
            }
            started = now
            wasIdleDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            ready = true
            status = request.mode == .captions ? "等待原文字幕…" : "正在听，等待说话声…"
            var misses = 0
            while run?.id == id && !Task.isCancelled {
                updateState()
                let changes = segmenter.tick(at: now)
                for phrase in changes { queue.enqueue(phrase) }
                guard let item = queue.pop() else {
                    try await Task.sleep(for: .milliseconds(100))
                    continue
                }
                do {
                    let translated: String
                    if previousID == item.id && currentSource == item.source {
                        translated = currentTarget
                    } else {
                        translated = try await session.translate(item.source).targetText
                    }
                    guard run?.id == id, !Task.isCancelled else { return }
                    previousID = item.id
                    currentSource = item.source
                    currentTarget = translated
                    translation = translated
                    source = item.source
                    if item.complete {
                        append(CaptionLine(id: item.id, source: item.source, translated: translated, time: Date()))
                    }
                    misses = 0
                } catch {
                    try Task.checkCancellation()
                    guard run?.id == id else { return }
                    misses += 1
                    if misses >= 3 { throw LiveIssue("本机翻译连续失败。请检查翻译语言包后重试。") }
                    if item.complete && queue.count == 0 { queue.enqueue(item) }
                    try await Task.sleep(for: .milliseconds(230))
                }
            }
            if run?.id == id { stop() }
        } catch {
            guard run?.id == id else { return }
            if Task.isCancelled { stop(); return }
            let detail = (error as? LiveIssue)?.errorDescription ?? "本机处理未能启动，请检查语言包、权限及可用空间。\n\(error.localizedDescription)"
            fail(detail, id: id)
        }
    }

    private func append(_ line: CaptionLine) {
        if history.count >= 160 { history.removeFirst() }
        history.append(line)
    }

    private func updateState() {
        let instant = now
        let hears = instant - lastSound < 0.75
        if hearing != hears { hearing = hears }
        var nextHint: String?
        if instant - max(lastWords, started) > 7 {
            if mode == .captions {
                nextHint = "没有读到字幕，请打开播放器原文字幕或切换来源。"
            } else if instant - lastSound > 6 {
                nextHint = mode == .playback ? "未收到声音。请确认已播放，或改用网页字幕、外放收音。" : "麦克风没有收到声音，请检查外放音量。"
            } else if instant - max(lastWords, started) > 13 {
                nextHint = "有音频但未识别到说话声，请核对原文语言。"
            }
        }
        if hint != nextHint { hint = nextHint }
        if instant - lastWords > 9 && !translation.isEmpty {
            translation = ""
            source = ""
        }
    }

    func caption(key: String, text: String) {
        guard captionToken != nil, !text.isEmpty else { return }
        let revision = lastKey == key && (text.hasPrefix(lastCue) || lastCue.hasPrefix(text))
        if !revision || now - lastWords > 3 { receive("", final: true) }
        lastKey = key
        lastCue = text
        receive(text, final: false)
    }

    private func receive(_ text: String, final: Bool) {
        if !text.isEmpty { lastWords = now }
        let changes = segmenter.accept(text, final: final, at: now)
        for item in changes { queue.enqueue(item) }
        if translation.isEmpty && !text.isEmpty {
            source = segmenter.draft.isEmpty ? String(text.suffix(90)) : segmenter.draft
        }
    }
}

// The session remains scoped to this view's translation task for the whole run.
struct TranslationHost: View {
    let run: LiveRun
    let model: LiveSession

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .translationTask(source: run.language.language, target: SourceLanguage.target) { session in
                await model.process(session, request: run)
            }
    }
}
