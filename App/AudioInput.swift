import AVFoundation
import ReplayKit

@MainActor
final class AudioInput {
    let feed = PCMFeed()
    private var engine: AVAudioEngine?
    private var capturing = false
    private var stopped = false
    private var configuredSession = false
    private var interruption: NSObjectProtocol?
    private var session: AVAudioSession { .sharedInstance() }

    func start(_ mode: InputMode, failure: @escaping @MainActor @Sendable (String) -> Void) async throws {
        guard !stopped else { throw CancellationError() }
        switch mode {
        case .microphone:
            guard await AVAudioApplication.requestRecordPermission() else {
                throw LiveIssue("需要麦克风权限。请在设置中允许听澜使用麦克风，或改用网页字幕。")
            }
            guard !stopped else { throw CancellationError() }
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            configuredSession = true
            try session.setActive(true)
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw LiveIssue("没有可用的麦克风。请检查音频设备。")
            }
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [feed] buffer, _ in
                feed.receive(buffer)
            }
            self.engine = engine
            engine.prepare()
            try engine.start()
        case .playback:
            let recorder = RPScreenRecorder.shared()
            guard recorder.isAvailable, !recorder.isRecording else {
                throw LiveIssue("系统暂时不允许内录。请结束其他录屏或投屏，或改用网页字幕。")
            }
            recorder.isMicrophoneEnabled = false
            recorder.isCameraEnabled = false
            let error: Error? = await withCheckedContinuation { continuation in
                recorder.startCapture(handler: { [feed] sample, type, error in
                    if error != nil {
                        Task { @MainActor in failure("系统停止了内录。请重新开始或切换来源。") }
                    } else if type == .audioApp {
                        feed.receive(sample)
                    }
                }, completionHandler: { error in
                    continuation.resume(returning: error)
                })
            }
            guard error == nil else {
                throw LiveIssue("未能开启内录。请允许系统录屏，或改用网页字幕、麦克风。")
            }
            capturing = true
            if stopped || Task.isCancelled {
                stop()
                throw CancellationError()
            }
        case .captions: return
        }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                              object: session, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in failure("音频被中断。通话或其他音频结束后，请重新开始。") }
        }
    }

    func stop() {
        stopped = true
        feed.close()
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
        if configuredSession {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(.playback, mode: .default)
            configuredSession = false
        }
        if capturing {
            capturing = false
            RPScreenRecorder.shared().stopCapture { _ in }
        }
    }
}
