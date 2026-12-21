import AVFoundation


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
