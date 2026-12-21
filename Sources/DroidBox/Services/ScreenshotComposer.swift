import AppKit
import Foundation

enum ScreenshotComposer {
    struct Metadata: Equatable {
        var deviceName: String
        var serial: String
        var resolution: String
        var androidVersion: String
        var foregroundActivity: String
        var timestamp: Date = Date()
    }

    /// Composites a device bezel frame and metadata watermark around a raw PNG screenshot.
    static func composeFramedScreenshot(rawImageURL: URL, outputURL: URL, metadata: Metadata) -> Bool {
        guard let rawImage = NSImage(contentsOf: rawImageURL),
              let cgImage = rawImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return false
        }

        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        guard imgW > 0, imgH > 0 else { return false }

        // Normalize canvas scale so watermark text stays crisp regardless of raw screen resolution
        let maxDisplayWidth: CGFloat = 720
        let scale = min(1.0, maxDisplayWidth / imgW)
        let screenW = round(imgW * scale)
        let screenH = round(imgH * scale)

        let bezelPad: CGFloat = 24
        let topBezelExtra: CGFloat = 18
        let outerPad: CGFloat = 36
        let footerHeight: CGFloat = 58

        let phoneW = screenW + bezelPad * 2
        let phoneH = screenH + bezelPad * 2 + topBezelExtra
        let canvasW = phoneW + outerPad * 2
        let canvasH = phoneH + outerPad * 2 + footerHeight

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvasW),
            pixelsHigh: Int(canvasH),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return false
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        // Background gradient
        let bgRect = NSRect(x: 0, y: 0, width: canvasW, height: canvasH)
        let gradient = NSGradient(
            starting: NSColor(calibratedRed: 0.09, green: 0.11, blue: 0.15, alpha: 1.0),
            ending: NSColor(calibratedRed: 0.14, green: 0.17, blue: 0.23, alpha: 1.0)
        )
        gradient?.draw(in: bgRect, angle: -45)

        // Outer phone shell
        let phoneRect = NSRect(x: outerPad, y: outerPad + footerHeight, width: phoneW, height: phoneH)
        let phonePath = NSBezierPath(roundedRect: phoneRect, xRadius: 36, yRadius: 36)
        NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 1.0).setFill()
        phonePath.fill()
        NSColor(calibratedWhite: 1.0, alpha: 0.18).setStroke()
        phonePath.lineWidth = 2
        phonePath.stroke()

        // Top speaker / camera pill
        let speakerW: CGFloat = 64
        let speakerH: CGFloat = 7
        let speakerRect = NSRect(
            x: phoneRect.midX - speakerW / 2,
            y: phoneRect.maxY - 22,
            width: speakerW,
            height: speakerH
        )
        NSColor(calibratedWhite: 0.08, alpha: 0.9).setFill()
        NSBezierPath(roundedRect: speakerRect, xRadius: 3.5, yRadius: 3.5).fill()

        // Screen area
        let screenRect = NSRect(
            x: phoneRect.minX + bezelPad,
            y: phoneRect.minY + bezelPad,
            width: screenW,
            height: screenH
        )
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: screenRect, xRadius: 18, yRadius: 18).addClip()
        rawImage.draw(in: screenRect, from: NSRect(origin: .zero, size: rawImage.size), operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        // Watermark footer
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let titleLine = "\(metadata.deviceName)  ·  \(metadata.serial)"
        var details: [String] = []
        if !metadata.androidVersion.isEmpty { details.append("Android \(metadata.androidVersion)") }
        if !metadata.resolution.isEmpty { details.append(metadata.resolution) }
        if !metadata.foregroundActivity.isEmpty { details.append(metadata.foregroundActivity) }
        details.append(df.string(from: metadata.timestamp))
        let subtitleLine = details.joined(separator: "  ·  ")

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor(calibratedWhite: 0.78, alpha: 1.0)
        ]

        NSAttributedString(string: titleLine, attributes: titleAttrs)
            .draw(at: NSPoint(x: outerPad, y: outerPad + 26))
        NSAttributedString(string: subtitleLine, attributes: subAttrs)
            .draw(at: NSPoint(x: outerPad, y: outerPad + 6))

        let brandAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor(calibratedRed: 0.45, green: 0.80, blue: 1.0, alpha: 0.9)
        ]
        let brandStr = NSAttributedString(string: "DroidBox", attributes: brandAttrs)
        let brandSize = brandStr.size()
        brandStr.draw(at: NSPoint(x: canvasW - outerPad - brandSize.width, y: outerPad + 26))

        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        do {
            try pngData.write(to: outputURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
