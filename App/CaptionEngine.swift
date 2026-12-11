import Foundation
import AVFoundation
import Speech
import Combine
import UIKit

enum CaptionMode: String, CaseIterable, Identifiable {
    case phone
    case mic

    var id: String { rawValue }
    var title: String { self == .phone ? "Phone sound" : "Microphone" }
}

enum SettingsKey {
    static let mode = "mode"
    static let textSize = "textSize"
    static let textColor = "textColor"
    static let locale = "locale"
}

/// Ties everything together: where the sound comes from, the recognizer,
/// the caption text, the floating window and the saved transcript.
final class CaptionEngine: ObservableObject {
    static let shared = CaptionEngine()

    @Published var mode: CaptionMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: SettingsKey.mode) }
    }
    @Published private(set) var isRunning = false
    @Published private(set) var broadcastActive = false
    @Published private(set) var status = "Ready"
    @Published private(set) var level: Float = 0
    @Published private(set) var usingOnDevice = true

    let pip = PiPCaptionController()
    let picker = BroadcastPickerController()

    let hasAppGroup = SharedConfig.containerURL != nil
    let hasBroadcastExtension = BroadcastPickerController.extensionBundleID != nil

    private var committed: [String] = []
    private var partial = ""
    private var transcriber: SpeechTranscriber?
    private var ring: AudioRing?
    private var cursor: UInt64 = 0
    private var timer: Timer?
    private let mic = MicCapture()
    private let keepAlive = SilentKeepAlive()
    private var lastRenderKey = ""
    private var lastRenderTime = Date.distantPast
    private var cancellables = Set<AnyCancellable>()
    private var didSetUp = false

    init() {
        mode = CaptionMode(rawValue: UserDefaults.standard.string(forKey: SettingsKey.mode) ?? "") ?? .phone
    }

    // MARK: Setup

    func setUp() {
        guard !didSetUp else { return }
        didSetUp = true
        SharedLog.write("app", "Launched. App Group: \(hasAppGroup ? "ok" : "missing"). Broadcast extension: \(hasBroadcastExtension ? "ok" : "missing").")
        try? configureAudioSession(for: .phone)
        pip.setUpIfNeeded()
        render(force: true)

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.render(force: true) }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.handleInterruption(note) }
            .store(in: &cancellables)

        if !hasBroadcastExtension {
            status = "The phone-sound part is missing from this install. Use Microphone mode."
        } else if !hasAppGroup {
            status = "The App Group is missing from the signing, so phone sound can't reach the app. Use Microphone mode."
        }
    }

    // MARK: Buttons

    func startTapped() {
        Task { @MainActor in
            guard await self.requestPermissions() else { return }
            switch self.mode {
            case .phone:
                guard self.hasBroadcastExtension else {
                    self.status = "The phone-sound part is missing from this install. Use Microphone mode."
                    return
                }
                guard self.hasAppGroup else {
                    self.status = "The App Group is missing from the signing, so phone sound can't reach the app. Use Microphone mode."
                    return
                }
                self.status = "Tap Start Broadcast in the box that opened."
                self.picker.show()
            case .mic:
                self.startSession()
            }
        }
    }

    func stopTapped() {
        if broadcastActive { ring?.stopRequested = 1 }
        stopSession()
    }

    // MARK: Session

    @MainActor
    private func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else {
            status = "Speech recognition is turned off for Live Captions. Turn it on in Settings > Privacy & Security > Speech Recognition."
            return false
        }
        if mode == .mic {
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard allowed else {
                status = "Microphone access is off. Turn it on in Settings > Live Captions."
                return false
            }
        }
        return true
    }

    private func startSession() {
        guard !isRunning else { return }
        do {
            try configureAudioSession(for: mode)
        } catch {
            status = "Audio setup failed: \(error.localizedDescription)"
            SharedLog.write("app", status)
            return
        }

        let localeID = UserDefaults.standard.string(forKey: SettingsKey.locale) ?? "en-US"
        let transcriber = SpeechTranscriber(localeID: localeID)
        transcriber.onUpdate = { [weak self] text in self?.partial = text }
        transcriber.onCommit = { [weak self] text in self?.commit(text) }
        guard transcriber.start() else {
            status = transcriber.lastError ?? "Speech recognition isn't available."
            SharedLog.write("app", status)
            return
        }
        self.transcriber = transcriber
        usingOnDevice = transcriber.onDevice
        committed.removeAll()
        partial = ""
        TranscriptStore.shared.beginSession()
        isRunning = true

        switch mode {
        case .phone:
            if let ring { cursor = ring.writeTotal }
            keepAlive.start()
            status = "Captioning the phone's sound"
        case .mic:
            mic.onSamples = { [weak self] samples in self?.transcriber?.append(samples) }
            mic.onLevel = { [weak self] value in self?.level = value }
            do {
                try mic.start()
                status = "Captioning from the microphone"
            } catch {
                SharedLog.write("app", "Microphone failed: \(error.localizedDescription)")
                stopSession()
                status = "The microphone couldn't start: \(error.localizedDescription)"
                return
            }
        }
        SharedLog.write("app", "Session started: \(mode.rawValue), \(localeID), on-device \(transcriber.onDevice)")
        render(force: true)
    }

    private func stopSession() {
        guard isRunning else { return }
        let leftover = partial
        transcriber?.stop()
        transcriber = nil
        commit(leftover)
        mic.stop()
        keepAlive.stop()
        isRunning = false
        level = 0
        TranscriptStore.shared.endSession()
        status = "Stopped. Your transcript is saved."
        SharedLog.write("app", "Session stopped")
        render(force: true)
    }

    private func commit(_ text: String) {
        partial = ""
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        committed.append(clean)
        if committed.count > 20 { committed.removeFirst(committed.count - 20) }
        TranscriptStore.shared.append(clean)
    }

    private func configureAudioSession(for mode: CaptionMode) throws {
        let session = AVAudioSession.sharedInstance()
        switch mode {
        case .phone:
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        case .mic:
            try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        }
        try session.setActive(true)
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw),
              type == .ended, isRunning else { return }
        SharedLog.write("app", "Audio interruption ended, resuming")
        try? configureAudioSession(for: mode)
        if mode == .phone {
            keepAlive.start()
        } else {
            mic.stop()
            try? mic.start()
        }
    }

    // MARK: Loop

    private func tick() {
        if ring == nil, let url = SharedConfig.ringURL {
            ring = AudioRing(url: url)
        }
        if let ring {
            let active = ring.state == 1 && Date().timeIntervalSince1970 - ring.heartbeat < 3
            if active != broadcastActive {
                broadcastActive = active
                if active {
                    SharedLog.write("app", "Broadcast is running")
                    if mode == .phone && !isRunning { startSession() }
                    cursor = ring.writeTotal
                } else if mode == .phone && isRunning {
                    SharedLog.write("app", "Broadcast ended")
                    stopSession()
                }
            }
            if active, mode == .phone, isRunning, let transcriber {
                let samples = ring.read(from: &cursor, maxBytes: 96_000)
                if !samples.isEmpty {
                    transcriber.append(samples.map { Float($0) / 32_768 })
                }
                level = ring.level
            }
        }
        transcriber?.tick()
        render()
    }

    private var displayText: String {
        (committed.suffix(4) + [partial]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func render(force: Bool = false) {
        let defaults = UserDefaults.standard
        let size = defaults.object(forKey: SettingsKey.textSize) as? Double ?? 60
        let color = defaults.string(forKey: SettingsKey.textColor) ?? "white"
        let text = displayText
        let key = "\(text)|\(size)|\(color)|\(isRunning)"
        let now = Date()
        guard force || key != lastRenderKey || now.timeIntervalSince(lastRenderTime) > 1 else { return }
        lastRenderKey = key
        lastRenderTime = now
        let placeholder = isRunning ? "Listening…" : "Captions will show here"
        let style = CaptionStyle(fontSize: CGFloat(size), colorName: color)
        if let buffer = CaptionRenderer.pixelBuffer(text: text, placeholder: placeholder, style: style) {
            pip.show(buffer)
        }
    }
}
