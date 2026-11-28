import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// 生成 README 用的效果图：FloatingLyrics --snapshot docs
/// 歌词条用的是应用里同一套绘制代码（KaraokeLabel），示例歌词是为演示编写的。
enum Snapshot {
    static func run(dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        save(hero(), to: dir + "/hero.png")
        save(themes(), to: dir + "/themes.png")
        demoGIF(to: dir + "/demo.gif")
        if let s = settings() { save(s, to: dir + "/settings.png") }
    }

    // MARK: 画布

    private static func render(_ w: Int, _ h: Int, scale: Int = 2, _ draw: (NSRect) -> Void) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w * scale, pixelsHigh: h * scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func save(_ rep: NSBitmapImageRep, to path: String) {
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("已生成 \(path)")
    }

    private static func c(_ hex: String) -> NSColor { NSColor(hex: hex) ?? .white }

    private static var textShadow: NSShadow {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.6)
        s.shadowBlurRadius = 6
        s.shadowOffset = NSSize(width: 0, height: -1)
        return s
    }

    /// 在 rect 中央画一条歌词；progress 为 0...1，nil 表示不变色
    private static func lyric(
        in rect: NSRect, main: String, sub: String?, progress: Double?, size: CGFloat, sung: NSColor,
        unsung: NSColor = NSColor.white.withAlphaComponent(0.5),
        subColor: NSColor = NSColor.white.withAlphaComponent(0.72), stroke: Bool = false
    ) {
        let label = KaraokeLabel(frame: .zero)
        label.set(
            text: main, font: .systemFont(ofSize: size, weight: .bold), sungColor: sung, unsungColor: unsung,
            stroke: stroke)
        let h = label.intrinsicContentSize.height
        let subText = sub.map {
            NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: size * 0.6, weight: .semibold), .foregroundColor: subColor,
            ])
        }
        let subSize = subText?.size() ?? .zero
        let total = h + (subText == nil ? 0 : subSize.height + 6)
        let top = rect.midY + total / 2

        label.frame = NSRect(x: 0, y: 0, width: rect.width - 40, height: h)
        label.progress = progress.map { $0 * Double(main.count) }

        NSGraphicsContext.saveGraphicsState()
        if !stroke { textShadow.set() }
        let t = NSAffineTransform()
        t.translateX(by: rect.minX + 20, yBy: top - h)
        t.concat()
        label.draw(label.bounds)
        NSGraphicsContext.restoreGraphicsState()

        if let subText {
            NSGraphicsContext.saveGraphicsState()
            textShadow.set()
            subText.draw(at: NSPoint(x: rect.midX - subSize.width / 2, y: top - h - 6 - subSize.height))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func glow(_ center: NSPoint, radius: CGFloat, color: NSColor) {
        NSGradient(starting: color, ending: color.withAlphaComponent(0))?.draw(
            fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
    }

    // MARK: 头图

    private static func hero() -> NSBitmapImageRep {
        render(1280, 400) { r in
            NSBezierPath(roundedRect: r, xRadius: 28, yRadius: 28).addClip()
            NSGradient(colors: [c("#1B1B3AFF"), c("#3B1F5CFF"), c("#7A2E63FF")])?.draw(in: r, angle: 20)
            glow(NSPoint(x: 240, y: 330), radius: 420, color: c("#5B8CFF66"))
            glow(NSPoint(x: 1060, y: 60), radius: 460, color: c("#FF7EB366"))
            glow(NSPoint(x: 700, y: 420), radius: 300, color: c("#63E6BE33"))
            lyric(
                in: r, main: "City lights are humming low tonight", sub: "And every window keeps a little glow",
                progress: 0.58, size: 50, sung: c("#FFFFFFFF"), unsung: c("#FFFFFF66"))
        }
    }

    // MARK: 配色一览

    private static func themes() -> NSBitmapImageRep {
        let items: [(name: String, color: String, bg: [String], main: String, sub: String?, stroke: Bool)] = [
            ("经典白", "#FFFFFFFF", ["#20222BFF", "#3A3F52FF"], "Hold the moment, let it glow", nil, false),
            ("暖黄", "#FFD60AFF", ["#2A2110FF", "#5C4712FF"], "把心事写进晚风里", nil, false),
            ("薄荷绿", "#63E6BEFF", ["#0F2A26FF", "#1C5A4EFF"], "We keep on dancing in the rain", nil, false),
            ("樱花粉", "#FF8FABFF", ["#2E1420FF", "#6B2A45FF"], "君の声が風に溶けていく", "你的声音融进了风里", false),
            ("天空蓝", "#74C0FCFF", ["#0F2036FF", "#1F4C7AFF"], "夜色慢慢落在窗台上", nil, false),
            ("活力红 · 描边", "#FF6B6BFF", ["#F2E9E4FF", "#D9C7BDFF"], "Louder than the morning sun", nil, true),
        ]
        let cardW = 410, cardH = 150, gap = 20
        let w = cardW * 3 + gap * 2, h = cardH * 2 + gap
        return render(w, h) { _ in
            for (i, item) in items.enumerated() {
                let col = i % 3, row = i / 3
                let rect = NSRect(
                    x: col * (cardW + gap), y: h - (row + 1) * cardH - row * gap, width: cardW, height: cardH)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18).addClip()
                NSGradient(starting: c(item.bg[0]), ending: c(item.bg[1]))?.draw(in: rect, angle: 35)
                let light = item.stroke
                lyric(
                    in: rect.offsetBy(dx: 0, dy: 8), main: item.main, sub: item.sub,
                    progress: 0.35 + 0.08 * Double(i), size: 25, sung: c(item.color),
                    unsung: light ? c("#FFFFFFFF") : c("#FFFFFF66"), stroke: item.stroke)
                let tag = NSAttributedString(string: item.name, attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: light ? c("#00000099") : c("#FFFFFF99"),
                ])
                tag.draw(at: NSPoint(x: rect.minX + 16, y: rect.minY + 12))
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    // MARK: 进度变色动图

    private static func demoGIF(to path: String) {
        let lines: [(main: String, sub: String?)] = [
            ("City lights are humming low tonight", "And every window keeps a little glow"),
            ("夜色慢慢落在窗台上", "把心事写进晚风里"),
            ("君の声が風に溶けていく", "你的声音融进了风里"),
        ]
        let fps = 12.0, perLine = 30
        let url = URL(fileURLWithPath: path) as CFURL
        guard let dest = CGImageDestinationCreateWithURL(
            url, UTType.gif.identifier as CFString, lines.count * perLine, nil) else { return }
        CGImageDestinationSetProperties(
            dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / fps]] as CFDictionary

        for line in lines {
            for f in 0..<perLine {
                // 前 80% 的时间唱完，剩下停一下
                let p = min(1, Double(f) / (Double(perLine) * 0.8))
                let rep = render(820, 170, scale: 2) { r in
                    c("#15151DFF").setFill()
                    r.fill()
                    lyric(
                        in: r, main: line.main, sub: line.sub, progress: p, size: 38, sung: c("#FFD60AFF"),
                        unsung: c("#FFFFFF73"))
                }
                if let cg = rep.cgImage { CGImageDestinationAddImage(dest, cg, frameProps) }
            }
        }
        if CGImageDestinationFinalize(dest) { print("已生成 \(path)") }
    }

    // MARK: 设置窗口（真实界面）

    private static func settings() -> NSBitmapImageRep? {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: SettingsView(height: 790))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 790), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.title = "歌词样式"
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.layoutIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))

        guard let frameView = window.contentView?.superview,
              let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return nil }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        return rep
    }
}
