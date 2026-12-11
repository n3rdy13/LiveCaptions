import Foundation
import AVFoundation

/// Plays silence so iOS keeps the app running in the background while it reads
/// sound from the broadcast. It mixes with other audio, so it never pauses your video.
final class SilentKeepAlive {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?

    func start() {
        if source == nil {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
            let node = AVAudioSourceNode(format: format) { _, _, _, audioBufferList in
                for buffer in UnsafeMutableAudioBufferListPointer(audioBufferList) {
                    if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                }
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            source = node
        }
        guard !engine.isRunning else { return }
        do {
            try engine.start()
        } catch {
            SharedLog.write("app", "Background audio couldn't start: \(error.localizedDescription)")
        }
    }

    func stop() {
        engine.stop()
    }
}

/// Microphone mode: listens to the room (for example, the phone's own speaker)
/// and hands 16 kHz mono audio to the transcriber. It needs no extension.
final class MicCapture {
    var onSamples: (([Float]) -> Void)?
    var onLevel: ((Float) -> Void)?

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SharedConfig.sampleRate, channels: 1, interleaved: false)!
    private var running = false

    func start() throws {
        guard !running else { return }
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 else {
            throw NSError(domain: "LiveCaptions", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone input is available."])
        }
        converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        input.installTap(onBus: 0, bufferSize: 4_096, format: inputFormat) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        try engine.start()
        running = true
    }

    func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * outputFormat.sampleRate / buffer.format.sampleRate) + 64
        guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        let count = Int(converted.frameLength)
        guard count > 0, let channel = converted.floatChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: channel, count: count))
        var sum: Float = 0
        for value in samples { sum += value * value }
        let level = min(1, sqrt(sum / Float(count)) * 4)
        DispatchQueue.main.async { [weak self] in
            self?.onSamples?(samples)
            self?.onLevel?(level)
        }
    }
}
