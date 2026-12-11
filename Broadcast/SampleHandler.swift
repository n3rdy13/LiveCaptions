import ReplayKit
import CoreMedia

/// Receives the phone's sound while the screen broadcast runs and passes it
/// to the Live Captions app as 16 kHz mono audio through the App Group.
/// It keeps no video and does no speech work, to stay far under the extension's memory limit.
final class SampleHandler: RPBroadcastSampleHandler {
    private var ring: AudioRing?
    private let converter = AppAudioConverter(targetRate: SharedConfig.sampleRate)
    private var timer: DispatchSourceTimer?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        SharedLog.write("broadcast", "Started")
        guard let url = SharedConfig.ringURL, let ring = AudioRing(url: url) else {
            SharedLog.write("broadcast", "Couldn't open the App Group container")
            finishBroadcastWithError(Self.error("Live Captions can't reach its shared storage, so it can't pass sound to the app. Re-sign with the App Group included, or use Microphone mode."))
            return
        }
        self.ring = ring
        ring.stopRequested = 0
        ring.heartbeat = Date().timeIntervalSince1970
        ring.state = 1

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(500))
        timer.setEventHandler { [weak self] in self?.heartbeat() }
        timer.resume()
        self.timer = timer
    }

    private func heartbeat() {
        guard let ring else { return }
        ring.heartbeat = Date().timeIntervalSince1970
        if ring.stopRequested != 0 {
            ring.stopRequested = 0
            ring.state = 0
            timer?.cancel()
            SharedLog.write("broadcast", "Stopped from the app")
            finishBroadcastWithError(Self.error("Captions stopped."))
        }
    }

    override func broadcastFinished() {
        timer?.cancel()
        ring?.state = 0
        SharedLog.write("broadcast", "Finished")
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .audioApp, let ring else { return }
        converter.process(sampleBuffer) { samples, level in
            ring.write(samples)
            ring.level = level
        }
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "LiveCaptions", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
