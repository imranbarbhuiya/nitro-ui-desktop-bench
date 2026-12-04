import AppKit
import Foundation
import WebKit

// Offline SVG -> PNG renderer using macOS system WebKit (no network access, no external tools).
// Usage: svg-to-png <input.svg> <output.png> <width> <height> [scale=2]

guard CommandLine.arguments.count >= 5 else {
    fputs("Usage: svg-to-png <input.svg> <output.png> <width> <height> [scale]\n", stderr)
    exit(2)
}

let svgPath = CommandLine.arguments[1]
let pngPath = CommandLine.arguments[2]
let width = Double(CommandLine.arguments[3]) ?? 1320
let height = Double(CommandLine.arguments[4]) ?? 1200
let scale = Double(CommandLine.arguments.count >= 6 ? CommandLine.arguments[5] : "2") ?? 2.0

guard let svgText = try? String(contentsOfFile: svgPath, encoding: .utf8) else {
    fputs("Failed to read SVG at \(svgPath)\n", stderr)
    exit(1)
}

let html = """
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
  html, body {
    margin: 0;
    padding: 0;
    width: \(Int(width))px;
    height: \(Int(height))px;
    overflow: hidden;
    background: #F8FAFC;
  }
  svg {
    display: block;
    width: \(Int(width))px;
    height: \(Int(height))px;
  }
</style>
</head>
<body>\(svgText)</body>
</html>
"""

final class RendererDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    var window: NSWindow!
    var webView: WKWebView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: rect, configuration: config)
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        // Offscreen borderless window so we never steal focus or flash on the user's display.
        window = NSWindow(
            contentRect: rect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .aqua)
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.contentView = webView
        window.orderBack(nil)

        webView.loadHTMLString(html, baseURL: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 20.0) {
            fputs("Timed out rendering SVG to PNG\n", stderr)
            exit(1)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give WebKit a brief beat to finish glyph shaping/layout before snapshotting.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let snapCfg = WKSnapshotConfiguration()
            snapCfg.rect = CGRect(x: 0, y: 0, width: width, height: height)
            snapCfg.snapshotWidth = NSNumber(value: width * scale)
            webView.takeSnapshot(with: snapCfg) { image, error in
                guard let image else {
                    fputs("WKWebView snapshot error: \(error?.localizedDescription ?? "unknown")\n", stderr)
                    exit(1)
                }
                let pxW = Int(round(width * scale))
                let pxH = Int(round(height * scale))
                guard let rep = NSBitmapImageRep(
                    bitmapDataPlanes: nil,
                    pixelsWide: pxW,
                    pixelsHigh: pxH,
                    bitsPerSample: 8,
                    samplesPerPixel: 4,
                    hasAlpha: true,
                    isPlanar: false,
                    colorSpaceName: .calibratedRGB,
                    bytesPerRow: 0,
                    bitsPerPixel: 0
                ) else {
                    fputs("Failed to allocate bitmap image rep\n", stderr)
                    exit(1)
                }
                rep.size = NSSize(width: width, height: height)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                NSColor(srgbRed: 248 / 255.0, green: 250 / 255.0, blue: 252 / 255.0, alpha: 1).setFill()
                NSRect(x: 0, y: 0, width: width, height: height).fill()
                image.draw(
                    in: NSRect(x: 0, y: 0, width: width, height: height),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1.0
                )
                NSGraphicsContext.restoreGraphicsState()

                guard let png = rep.representation(using: .png, properties: [:]) else {
                    fputs("Failed to encode PNG\n", stderr)
                    exit(1)
                }
                do {
                    try png.write(to: URL(fileURLWithPath: pngPath), options: .atomic)
                    exit(0)
                } catch {
                    fputs("Failed to write PNG: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fputs("WebKit navigation failed: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = RendererDelegate()
app.delegate = delegate
app.run()
