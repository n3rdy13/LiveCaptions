import Foundation
import AVFoundation
import Speech

/// Runs Apple's speech recognizer on 16 kHz mono audio, in rolling segments so a
/// long video never hits the recognizer's time limits. Use it from the main thread only.
final class SpeechTranscriber {
    var onUpdate: ((String) -> Void)?
    var onCommit: ((String) -> Void)?

    private(set) var onDevice = false
    private(set) var lastError: String?

    private let recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var running = false
    private var segmentStart = Date()
    private var lastChange = Date()
    private var currentText = ""
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SharedConfig.sampleRate, channels: 1, interleaved: false)!

    init(localeID: String) {
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    func start() -> Bool {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            lastError = "Speech recognition is turned off for Live Captions. Turn it on in Settings > Privacy & Security > Speech Recognition."
            return false
        }
        guard let recognizer else {
            lastError = "This language isn't supported for captions."
            return false
        }
        guard recognizer.isAvailable else {
            lastError = "Speech recognition isn't available right now."
            return false
        }
        onDevice = recognizer.supportsOnDeviceRecognition
        running = true
        startSegment()
        return true
    }

    func stop() {
        running = false
        generation += 1
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        currentText = ""
    }

    func append(_ samples: [Float]) {
        guard let request, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let address = source.baseAddress {
                channel.update(from: address, count: samples.count)
            }
        }
        request.append(buffer)
    }

    /// Called about ten times a second. Ends a segment at a pause, or after 50 seconds.
    func tick() {
        guard running, request != nil else { return }
        let age = Date().timeIntervalSince(segmentStart)
        let quiet = Date().timeIntervalSince(lastChange)
        if age > 50 || (age > 12 && !currentText.isEmpty && quiet > 1.2) {
            rotate()
        }
    }

    private func rotate() {
        let text = currentText
        generation += 1
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        currentText = ""
        if !text.isEmpty { onCommit?(text) }
        if running { startSegment() }
    }

    private func startSegment() {
        guard running, let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        if onDevice { request.requiresOnDeviceRecognition = true }

        generation += 1
        let current = generation
        segmentStart = Date()
        lastChange = Date()
        currentText = ""
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                self?.handle(result: result, error: error, generation: current)
            }
        }
    }

    private func handle(result: SFSpeechRecognitionResult?, error: Error?, generation: Int) {
        guard generation == self.generation, running else { return }
        if let result {
            let text = result.bestTranscription.formattedString
            if text != currentText {
                currentText = text
                lastChange = Date()
                onUpdate?(text)
            }
            if result.isFinal { rotate() }
            return
        }
        if let error {
            let nsError = error as NSError
            SharedLog.write("speech", "Segment ended: \(nsError.domain) \(nsError.code) \(nsError.localizedDescription)")
            let text = currentText
            self.generation += 1
            request = nil
            task = nil
            currentText = ""
            if !text.isEmpty { onCommit?(text) }
            // Short pause before restarting, so a repeating error can't spin.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.running, self.request == nil else { return }
                self.startSegment()
            }
        }
    }
}
