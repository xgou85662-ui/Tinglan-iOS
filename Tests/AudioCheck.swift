import AVFoundation

@main
enum AudioCheck {
    static func main() async throws {
        let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48000,
                                channels: 2, interleaved: true)!
        let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: 4800)!
        buffer.frameLength = 4800
        let samples = buffer.int16ChannelData![0]
        for i in 0..<4800 {
            let sample = Int16(16000.0 * sin(Double(i) * 440.0 * 2 * .pi / 48000))
            samples[i * 2] = sample
            samples[i * 2 + 1] = sample
        }
        var info = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000),
                                      presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var size = 4
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
             makeDataReadyCallback: nil, refcon: nil, formatDescription: pcm.formatDescription, sampleCount: 4800,
             sampleTimingEntryCount: 1, sampleTimingArray: &info, sampleSizeEntryCount: 1,
             sampleSizeArray: &size, sampleBufferOut: &sample) == noErr)
        let appSound = sample!
        precondition(CMSampleBufferSetDataBufferFromAudioBufferList(appSound, blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList) == noErr)
        precondition(CMSampleBufferSetDataReady(appSound) == noErr)
        let feed = PCMFeed()
        for _ in 0..<10 { feed.receive(appSound) }
        feed.receive(buffer)
        feed.close()
        let target = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let convert = PCMConverter(target)
        var count = 0
        var frames = 0
        for await audio in feed.frames {
            let converted = try convert.convert(audio)!
            precondition(converted.format == target && PCMConverter.audible(converted))
            count += 1
            frames += Int(converted.frameLength)
        }
        precondition(count == 11 && abs(frames - 17600) < 200)
        let quiet = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 1000)!
        quiet.frameLength = 1000
        for i in 0..<1000 { quiet.floatChannelData![0][i] = 0 }
        precondition(!PCMConverter.audible(quiet))
        print("ok - CoreMedia sample and microphone PCM copy, 48 kHz stereo to 16 kHz mono, duration, sound/silence")
    }
}
