import UIKit
import CoreVideo

struct CaptionStyle: Equatable {
    var fontSize: CGFloat
    var colorName: String

    var textColor: UIColor {
        switch colorName {
        case "yellow": return UIColor(red: 1, green: 0.86, blue: 0.1, alpha: 1)
        case "green": return UIColor(red: 0.45, green: 1, blue: 0.5, alpha: 1)
        default: return .white
        }
    }
}

/// Draws the caption text into video frames for the floating window.
enum CaptionRenderer {
    /// The floating window takes this shape (3:1).
    static let size = CGSize(width: 960, height: 320)

    static func pixelBuffer(text: String, placeholder: String, style: CaptionStyle) -> CVPixelBuffer? {
        let width = Int(size.width)
        let height = Int(size.height)
        let attributes: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ]
        var created: CVPixelBuffer?
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &created) == kCVReturnSuccess,
              let buffer = created else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(context)
        draw(text: text, placeholder: placeholder, style: style, in: CGRect(origin: .zero, size: size))
        UIGraphicsPopContext()
        return buffer
    }

    private static func draw(text: String, placeholder: String, style: CaptionStyle, in rect: CGRect) {
        let padding: CGFloat = 24
        let font = UIFont.systemFont(ofSize: style.fontSize, weight: .semibold)
        let lineHeight = font.lineHeight * 1.05
        let maxLines = max(1, Int((rect.height - padding) / lineHeight))
        let isPlaceholder = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let lines = wrap(isPlaceholder ? placeholder : text, font: font, width: rect.width - padding * 2)
        let shown = isPlaceholder ? Array(lines.prefix(maxLines)) : Array(lines.suffix(maxLines))
        let color = isPlaceholder ? UIColor(white: 0.6, alpha: 1) : style.textColor
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]

        let blockHeight = CGFloat(shown.count) * lineHeight
        var y = isPlaceholder ? rect.midY - blockHeight / 2 : rect.maxY - padding / 2 - blockHeight
        for line in shown {
            (line as NSString).draw(at: CGPoint(x: rect.minX + padding, y: y), withAttributes: attributes)
            y += lineHeight
        }
    }

    private static func wrap(_ text: String, font: UIFont, width: CGFloat) -> [String] {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        var lines: [String] = []
        var current = ""
        for word in text.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if current.isEmpty || (candidate as NSString).size(withAttributes: attributes).width <= width {
                current = candidate
            } else {
                lines.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}
