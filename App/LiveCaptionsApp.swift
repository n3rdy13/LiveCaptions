import SwiftUI

@main
struct LiveCaptionsApp: App {
    @StateObject private var engine = CaptionEngine.shared
    @StateObject private var transcripts = TranscriptStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .environmentObject(transcripts)
        }
    }
}
