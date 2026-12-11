import SwiftUI
import UIKit
import ReplayKit

/// Opens the system "Start Broadcast" sheet for our extension from a normal button.
final class BroadcastPickerController {
    weak var pickerView: RPSystemBroadcastPickerView?

    func show() {
        guard let pickerView else {
            SharedLog.write("app", "Broadcast picker isn't ready")
            return
        }
        firstButton(in: pickerView)?.sendActions(for: .touchUpInside)
    }

    private func firstButton(in view: UIView) -> UIButton? {
        if let button = view as? UIButton { return button }
        for subview in view.subviews {
            if let button = firstButton(in: subview) { return button }
        }
        return nil
    }

    /// The extension's bundle ID, read at run time because ESign may change it when signing.
    static var extensionBundleID: String? {
        guard let folder = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for url in items where url.pathExtension == "appex" {
            guard let bundle = Bundle(url: url),
                  let info = bundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any],
                  let point = info["NSExtensionPointIdentifier"] as? String,
                  point == "com.apple.broadcast-services-upload" else { continue }
            return bundle.bundleIdentifier
        }
        return nil
    }
}

struct BroadcastPickerHost: UIViewRepresentable {
    let controller: BroadcastPickerController

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let view = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 50, height: 50))
        view.showsMicrophoneButton = false
        view.preferredExtension = BroadcastPickerController.extensionBundleID
        controller.pickerView = view
        return view
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
