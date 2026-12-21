import AVFoundation
import Speech

@MainActor
final class SpeechEngine {
    typealias Update = @MainActor (String, Bool) -> Void
    typealias Failure = @MainActor @Sendable (String) -> Void

    private let update: Update
    private let failure: Failure
    private let sound: @MainActor () -> Void
    private var inputTask: Task<Void, Never>?
    private var resultsTask: Task<Void, Never>?
    private var finishAnalyzer: (() -> Void)?
    private var legacy: DictationEngine?
    private var stopped = false

    init(update: @escaping Update, sound: @escaping @MainActor () -> Void, failure: @escaping Failure) {
        self.update = update
        self.failure = failure
        self.sound = sound
    }

    func prepare(_ language: SourceLanguage, feed: PCMFeed, status: @escaping (String) -> Void) async throws {
        if #available(iOS 26.0, *), SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) {
            try checkActive()
            try await useAnalyzer(locale, feed: feed, status: status)
            return
        }
        try checkActive()
        let engine = DictationEngine(update: update, failure: failure)
        legacy = engine
        try await engine.prepare(language)
        try checkActive()
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1) else {
            throw LiveIssue("无法初始化语音格式。")
        }
        pipeline(feed, target: mono) { [weak engine] buffer in engine?.append(buffer) }
    }

    private func checkActive() throws {
        if stopped || Task.isCancelled { throw CancellationError() }
    }

    @available(iOS 26.0, *)
    private func useAnalyzer(_ locale: Locale, feed: PCMFeed, status: @escaping (String) -> Void) async throws {
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try checkActive()
            status("正在下载本机语音模型…")
            try await download.downloadAndInstall()
        }
        try checkActive()
        status("正在准备本机识别…")
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw LiveIssue("当前设备无法为此语言加载音频格式。请改用网页字幕。")
        }
        try checkActive()
        let analyzer = SpeechAnalyzer(modules: [module])
        let (sequence, stream) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(80))
        finishAnalyzer = {
            stream.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
        resultsTask = Task { [weak self] in
            do {
                for try await result in module.results {
                    guard !Task.isCancelled, let self, !self.stopped else { return }
                    self.update(String(result.text.characters), result.isFinal)
                }
                if !Task.isCancelled { self?.failure("本机识别已结束，请重新开始。") }
            } catch {
                if !Task.isCancelled { self?.failure("本机识别中断。请检查语音模型或重试。") }
            }
        }
        try await analyzer.start(inputSequence: sequence)
        try checkActive()
        pipeline(feed, target: format) { buffer in
            stream.yield(AnalyzerInput(buffer: buffer))
        }
    }

    private func pipeline(_ feed: PCMFeed, target: AVAudioFormat,
                          deliver: @escaping @MainActor (AVAudioPCMBuffer) -> Void) {
        let sound = self.sound, failure = self.failure
        inputTask = Task.detached(priority: .userInitiated) {
            let convert = PCMConverter(target)
            var last = -Double.infinity
            do {
                for await raw in feed.frames {
                    guard !Task.isCancelled else { return }
                    guard let pcm = try convert.convert(raw) else { continue }
                    let now = ProcessInfo.processInfo.systemUptime
                    if now - last > 0.32 && PCMConverter.audible(pcm) {
                        last = now
                        await sound()
                    }
                    await deliver(pcm)
                }
            } catch {
                if !Task.isCancelled { await failure(error.localizedDescription) }
            }
        }
    }

    func stop() {
        stopped = true
        inputTask?.cancel()
        resultsTask?.cancel()
        finishAnalyzer?()
        finishAnalyzer = nil
        legacy?.stop()
    }
}

// Older hardware uses only dictation that explicitly supports offline operation.
// Rotate on short pauses or at the task limit; ignore late callbacks from old tasks.
@MainActor
private final class DictationEngine {
    private let update: SpeechEngine.Update
    private let failure: SpeechEngine.Failure
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var turn = 0
    private var startedAt = 0.0
    private var lastLoud = 0.0
    private var stopped = false
    private var failures = 0
    private var nextAttempt = 0.0
    private var hadSpeech = false
    private var previous = ""

    init(update: @escaping SpeechEngine.Update, failure: @escaping SpeechEngine.Failure) {
        self.update = update
        self.failure = failure
    }

    func prepare(_ language: SourceLanguage) async throws {
        let access = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard !stopped else { throw CancellationError() }
        guard access == .authorized else {
            throw LiveIssue("请在系统设置的「隐私与安全性 → 语音识别」中允许听澜，或改用网页字幕。")
        }
        guard let recognizer = SFSpeechRecognizer(locale: language.locale),
              recognizer.supportsOnDeviceRecognition else {
            throw LiveIssue("本机暂不支持\(language.title)离线识别。请检查该语言的键盘和听写资源，或切换到网页字幕。")
        }
        self.recognizer = recognizer
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard !stopped else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextAttempt else { return }
        let loud = PCMConverter.audible(buffer)
        if loud { lastLoud = now }
        if request != nil, now - startedAt > 53 || (now - startedAt > 38 && now - lastLoud > 0.5) {
            close()
        }
        if request == nil && loud { open(at: now) }
        request?.append(buffer)
    }

    private func open(at now: Double) {
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            stopped = true
            failure("本机语音识别已不可用，已停止。")
            return
        }
        startedAt = now
        let audio = SFSpeechAudioBufferRecognitionRequest()
        audio.requiresOnDeviceRecognition = true
        audio.shouldReportPartialResults = true
        audio.addsPunctuation = true
        audio.taskHint = .dictation
        request = audio
        let ticket = turn
        task = recognizer.recognitionTask(with: audio) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let code = (error as NSError?)?.code
            Task { @MainActor [weak self] in
                guard let self, !self.stopped, self.turn == ticket else { return }
                if let text, !text.isEmpty {
                    self.hadSpeech = true
                    self.failures = 0
                    // Some versions reset the running text after a pause.
                    if self.previous.count > 4 && !text.hasPrefix(String(self.previous.prefix(2))) &&
                        text.count * 2 < self.previous.count { self.update("", true) }
                    self.previous = text
                    self.update(text, final)
                }
                if final || code != nil {
                    if let code, code != 1110, !self.hadSpeech {
                        self.failures += 1
                        self.nextAttempt = ProcessInfo.processInfo.systemUptime + 0.5
                    }
                    self.close()
                    if self.failures >= 3 {
                        self.stopped = true
                        self.failure("无法启动本机听写。请确认已安装对应听写语言，或改用网页字幕。")
                    }
                }
            }
        }
    }

    private func close() {
        turn += 1
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        hadSpeech = false
        previous = ""
        if !stopped { update("", true) }
    }

    func stop() {
        stopped = true
        close()
    }
}
