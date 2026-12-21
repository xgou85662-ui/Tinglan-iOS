import AVFoundation
import ReplayKit

struct LiveIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// The audio callbacks own neither the UI nor the recognizer. Copy audio before
// returning to ReplayKit / AVAudioEngine and never retain a video sample.
final class PCMFeed: @unchecked Sendable {
    let frames: AsyncStream<AVAudioPCMBuffer>
    private let continuation: AsyncStream<AVAudioPCMBuffer>.Continuation

    init() {
        (frames, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(56))
    }

    func close() { continuation.finish() }

    func receive(_ sample: CMSampleBuffer) {
        guard CMSampleBufferDataIsReady(sample),
              let description = CMSampleBufferGetFormatDescription(sample),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              asbd.pointee.mFormatID == kAudioFormatLinearPCM,
              let format = AVAudioFormat(streamDescription: asbd) else { return }
        let count = CMSampleBufferGetNumSamples(sample)
        guard count > 0, count < 192_000,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count),
                                                          into: buffer.mutableAudioBufferList) == noErr else { return }
        continuation.yield(buffer)
    }

    func receive(_ source: AVAudioPCMBuffer) {
        guard source.frameLength > 0,
              let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else { return }
        copy.frameLength = source.frameLength
        let from = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let into = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (src, dst) in zip(from, into) {
            guard let source = src.mData, let destination = dst.mData else { return }
            memcpy(destination, source, Int(min(src.mDataByteSize, dst.mDataByteSize)))
        }
        continuation.yield(copy)
    }
}

final class PCMConverter {
    let target: AVAudioFormat
    private var converter: AVAudioConverter?
    init(_ target: AVAudioFormat) { self.target = target }

    func convert(_ input: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
        if input.format == target { return input }
        if converter?.inputFormat != input.format {
            converter = AVAudioConverter(from: input.format, to: target)
            converter?.primeMethod = .none
        }
        let frames = ceil(Double(input.frameLength) * target.sampleRate / input.format.sampleRate) + 32
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(frames)) else {
            throw LiveIssue("无法转换当前音频格式。请切换声音来源。")
        }
        var consumed = false
        var problem: NSError?
        let state = converter.convert(to: output, error: &problem) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return input
        }
        if state == .error { throw LiveIssue("音频转换中断。请重新开始翻译。") }
        return output.frameLength == 0 ? nil : output
    }

    static func audible(_ buffer: AVAudioPCMBuffer) -> Bool {
        let count = Int(buffer.frameLength)
        if let floats = buffer.floatChannelData?[0] {
            for i in stride(from: 0, to: count, by: 4) where abs(floats[i]) > 0.002 { return true }
        } else if let samples = buffer.int16ChannelData?[0] {
            for i in stride(from: 0, to: count, by: 4) where abs(Int(samples[i])) > 66 { return true }
        } else if let samples = buffer.int32ChannelData?[0] {
            for i in stride(from: 0, to: count, by: 4) where abs(Int(samples[i])) > 4_300_000 { return true }
        }
        return false
    }
}

@MainActor
final class AudioInput {
    let feed = PCMFeed()
    private var engine: AVAudioEngine?
    private var capturing = false
    private var stopped = false
    private var configuredSession = false
    private var interruption: NSObjectProtocol?
    private var session: AVAudioSession { .sharedInstance() }

    func start(_ mode: InputMode, failure: @escaping @MainActor (String) -> Void) async throws {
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
