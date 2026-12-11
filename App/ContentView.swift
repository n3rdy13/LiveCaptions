import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var engine: CaptionEngine

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    CaptionPreview(layer: engine.pip.displayLayer)
                        .aspectRatio(CaptionRenderer.size.width / CaptionRenderer.size.height, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    StatusRow()

                    Picker("Listen to", selection: $engine.mode) {
                        ForEach(CaptionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(engine.isRunning)

                    Text(engine.mode == .phone
                         ? "Captions the sound of any app, like a video in Safari. Works with headphones. iOS shows a red recording pill while it runs."
                         : "Listens through the microphone. Use it if Phone sound doesn't work on your install. Play the video out loud, not in headphones.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button {
                        engine.isRunning ? engine.stopTapped() : engine.startTapped()
                    } label: {
                        Label(engine.isRunning ? "Stop captions" : "Start captions",
                              systemImage: engine.isRunning ? "stop.fill" : "captions.bubble.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(engine.isRunning ? .red : .accentColor)

                    PiPButton(pip: engine.pip)

                    HowToCard(mode: engine.mode)
                }
                .padding()
            }
            .navigationTitle("Live Captions")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { TranscriptsView() } label: { Image(systemName: "doc.text") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                }
            }
            .background(alignment: .bottomTrailing) {
                BroadcastPickerHost(controller: engine.picker)
                    .frame(width: 44, height: 44)
                    .opacity(0.02)
                    .allowsHitTesting(false)
            }
        }
        .onAppear { engine.setUp() }
    }
}

private struct StatusRow: View {
    @EnvironmentObject private var engine: CaptionEngine

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(engine.isRunning ? Color.green : Color.gray)
                .frame(width: 10, height: 10)
            Text(engine.status)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if engine.isRunning {
                LevelMeter(level: engine.level)
                    .frame(width: 50, height: 8)
            }
        }
        if engine.isRunning && !engine.usingOnDevice {
            Text("On-device speech isn't available for this language, so Apple's servers are doing the captions.")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }
}

private struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.25))
                Capsule().fill(Color.green)
                    .frame(width: geometry.size.width * CGFloat(min(1, max(0, level))))
            }
        }
    }
}

private struct PiPButton: View {
    @ObservedObject var pip: PiPCaptionController

    var body: some View {
        Button {
            pip.isActive ? pip.stop() : pip.start()
        } label: {
            Label(pip.isActive ? "Close floating captions" : "Float captions now",
                  systemImage: pip.isActive ? "pip.exit" : "pip.enter")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .disabled(!pip.isPossible && !pip.isActive)
    }
}

private struct HowToCard: View {
    let mode: CaptionMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How to use it").font(.headline)
            if mode == .phone {
                Text("1. Tap Start captions, then Start Broadcast.")
                Text("2. Swipe home and open your video in Safari. The captions window floats on its own. If it doesn't, come back and tap Float captions now first.")
                Text("3. Drag the window anywhere, pinch it bigger, or swipe it to the edge to hide it.")
                Text("4. To stop, tap Stop captions here or the red pill at the top of the screen.")
            } else {
                Text("1. Tap Start captions.")
                Text("2. Tap Float captions now, then open your video in Safari with the sound up.")
                Text("3. Tap Stop captions here when you're done.")
            }
            Text("Every session is saved under the transcript button at the top left.")
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Hosts the caption layer in the app. The same layer feeds the floating window.
struct CaptionPreview: UIViewRepresentable {
    let layer: CALayer

    func makeUIView(context: Context) -> LayerHostView {
        let view = LayerHostView()
        view.backgroundColor = .black
        view.hosted = layer
        return view
    }

    func updateUIView(_ uiView: LayerHostView, context: Context) {}
}

final class LayerHostView: UIView {
    var hosted: CALayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let hosted { layer.addSublayer(hosted) }
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosted?.frame = bounds
        CATransaction.commit()
    }
}
