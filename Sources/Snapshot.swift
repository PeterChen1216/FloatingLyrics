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
        save(lockStates(), to: dir + "/lock.png")
        if let s = settings(tab: 0) { save(s, to: dir + "/settings.png") }
        if let s = settings(tab: 1) { save(s, to: dir + "/settings-more.png") }
        if let s = settings(tab: 2) { save(s, to: dir + "/settings-shortcuts.png") }
    }

    // MARK: 应用图标

    /// FloatingLyrics --icon <目录>：生成 AppIcon.iconset，再用 iconutil 转成 icns
    static func icon(dir: String) {
        let set = dir + "/AppIcon.iconset"
        try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
        for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
            save(iconImage(pixels: pt * scale), to: "\(set)/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png")
        }
        save(iconImage(pixels: 512), to: dir + "/icon.png")
    }

    /// 图标画在 1024 的坐标里：一块圆角底板，上面三行“歌词”，中间那行唱到一半
    private static func iconImage(pixels: Int) -> NSBitmapImageRep {
        render(pixels, pixels, scale: 1) { _ in
            let t = NSAffineTransform()
            t.scale(by: CGFloat(pixels) / 1024)
            t.concat()

            let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 24 * CGFloat(pixels) / 1024
            shadow.shadowOffset = NSSize(width: 0, height: -12 * CGFloat(pixels) / 1024)
            shadow.set()
            c("#2A2356FF").setFill()
            body.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            body.addClip()
            NSGradient(colors: [c("#3A2FA8FF"), c("#7A3AC8FF"), c("#F0528CFF")])?.draw(in: body.bounds, angle: -55)
            glow(NSPoint(x: 280, y: 880), radius: 560, color: c("#6CA8FF99"))
            glow(NSPoint(x: 880, y: 160), radius: 520, color: c("#FFB06C88"))

            // 底板边缘的一圈高光，上亮下暗，像玻璃的厚度
            rim(NSRect(x: 100, y: 100, width: 824, height: 824), radius: 186, width: 7, top: 0.55, bottom: 0.06)

            // 三行“歌词”都是透明玻璃条，中间那行里有一段唱过的实心部分
            let k = CGFloat(pixels) / 1024
            glass(NSRect(x: 236, y: 658, width: 380, height: 84), top: 0.36, bottom: 0.12, scale: k)
            glass(NSRect(x: 236, y: 282, width: 300, height: 84), top: 0.36, bottom: 0.12, scale: k)
            glass(NSRect(x: 224, y: 444, width: 576, height: 136), top: 0.30, bottom: 0.10, scale: k)
            glass(NSRect(x: 238, y: 458, width: 350, height: 108), top: 1.0, bottom: 0.84, scale: k, glow: true)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func pill(_ r: NSRect, radius: CGFloat? = nil) -> NSBezierPath {
        let rad = radius ?? r.height / 2
        return NSBezierPath(roundedRect: r, xRadius: rad, yRadius: rad)
    }

    /// 沿着形状内侧画一圈渐变描边
    private static func rim(_ r: NSRect, radius: CGFloat? = nil, width: CGFloat, top: CGFloat, bottom: CGFloat) {
        let rad = radius ?? r.height / 2
        let ring = pill(r, radius: rad)
        ring.append(pill(r.insetBy(dx: width, dy: width), radius: max(0, rad - width)))
        ring.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        ring.addClip()
        NSGradient(colors: [
            NSColor.white.withAlphaComponent(bottom), NSColor.white.withAlphaComponent(bottom * 0.6),
            NSColor.white.withAlphaComponent(top),
        ])?.draw(in: r, angle: 80)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// 一块玻璃：下面有投影，本体上亮下淡，顶部一道高光，边缘一圈亮边
    private static func glass(
        _ r: NSRect, top: CGFloat, bottom: CGFloat, scale k: CGFloat, glow: Bool = false
    ) {
        let shape = pill(r)
        // 投影只画在形状外面，不然会把透明的玻璃染黑
        NSGraphicsContext.saveGraphicsState()
        let outside = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024))
        outside.append(shape)
        outside.windingRule = .evenOdd
        outside.addClip()
        let shadow = NSShadow()
        shadow.shadowColor = glow ? NSColor.white.withAlphaComponent(0.5) : c("#1A103AFF").withAlphaComponent(0.4)
        shadow.shadowBlurRadius = (glow ? 34 : 26) * k
        shadow.shadowOffset = NSSize(width: 0, height: glow ? 0 : -14 * k)
        shadow.set()
        NSColor.black.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(colors: [
            NSColor.white.withAlphaComponent(bottom), NSColor.white.withAlphaComponent((top + bottom) / 2),
            NSColor.white.withAlphaComponent(top),
        ])?.draw(in: shape, angle: 90)

        // 顶部的高光
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        let shine = NSRect(x: r.minX + r.height * 0.3, y: r.midY + r.height * 0.08, width: r.width - r.height * 0.6, height: r.height * 0.34)
        NSGradient(starting: NSColor.white.withAlphaComponent(0), ending: NSColor.white.withAlphaComponent(glow ? 0.0 : 0.28))?
            .draw(in: pill(shine), angle: 90)
        NSGraphicsContext.restoreGraphicsState()

        rim(r, width: max(4, r.height * 0.05), top: glow ? 1.0 : 0.85, bottom: glow ? 0.5 : 0.16)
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

    // MARK: 解锁和锁定

    private static func lockStates() -> NSBitmapImageRep {
        render(1280, 330) { r in
            NSBezierPath(roundedRect: r, xRadius: 28, yRadius: 28).addClip()
            NSGradient(colors: [c("#16263FFF"), c("#274B6BFF"), c("#3F6F7AFF")])?.draw(in: r, angle: 15)
            glow(NSPoint(x: 200, y: 300), radius: 420, color: c("#63E6BE40"))
            glow(NSPoint(x: 1100, y: 40), radius: 420, color: c("#74C0FC55"))

            for (i, locked) in [false, true].enumerated() {
                let bar = NSRect(x: 60 + i * 600, y: 96, width: 560, height: 108)
                if !locked {
                    c("#00000073").setFill()
                    NSBezierPath(roundedRect: bar, xRadius: 14, yRadius: 14).fill()
                    c("#FFFFFF73").setFill()
                    for x in [bar.minX + 5, bar.maxX - 9] {
                        NSBezierPath(roundedRect: NSRect(x: x, y: bar.midY - 14, width: 4, height: 28), xRadius: 2, yRadius: 2).fill()
                    }
                }
                lyric(
                    in: bar, main: "夜色慢慢落在窗台上", sub: "把心事写进晚风里", progress: 0.55, size: 30,
                    sung: c("#FFFFFFFF"), unsung: c("#FFFFFF73"))

                // 叉在最右边，锁在它左边；锁定时没有叉，锁的位置不变
                // 左上角是上一首、播放/暂停、下一首，锁没锁都有
                let right = locked ? ["", "lock.fill"] : ["xmark", "lock.open.fill"]
                let left = ["backward.fill", "pause.fill", "forward.fill"]
                let spots = right.enumerated().map { ($1, bar.maxX - 28 - CGFloat($0) * 26) }
                    + left.enumerated().map { ($1, bar.minX + 6 + CGFloat($0) * 26) }
                for (name, x) in spots where !name.isEmpty {
                    let button = NSRect(x: x, y: bar.maxY - 28, width: 22, height: 22)
                    c("#0000008C").setFill()
                    NSBezierPath(roundedRect: button, xRadius: 8, yRadius: 8).fill()
                    let config = NSImage.SymbolConfiguration(pointSize: name.hasPrefix("lock") ? 11 : name.hasSuffix("ward.fill") ? 9 : 10, weight: .semibold)
                        .applying(.init(paletteColors: [.white]))
                    if let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                        let s = icon.size
                        icon.draw(in: NSRect(x: button.midX - s.width / 2, y: button.midY - s.height / 2, width: s.width, height: s.height))
                    }
                }

                // 切歌按钮右边的歌名和歌手
                let info = NSAttributedString(
                    string: "晚风里 · 南岸",
                    attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white])
                let pill = NSRect(x: bar.minX + 84, y: bar.maxY - 28, width: ceil(info.size().width) + 16, height: 22)
                c("#0000008C").setFill()
                NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
                info.draw(at: NSPoint(x: pill.minX + 8, y: pill.midY - info.size().height / 2))

                let caption = NSAttributedString(
                    string: locked ? "锁定：鼠标点的是后面的窗口，移上来只出现锁、切歌按钮和歌名" : "解锁：可以拖动。鼠标移上来会出现按钮、歌名和两端的拖动条",
                    attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: c("#FFFFFFCC")])
                caption.draw(at: NSPoint(x: bar.midX - caption.size().width / 2, y: 50))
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

    private static func settings(tab: Int) -> NSBitmapImageRep? {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: SettingsView(tab: tab))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: SettingsView.height(for: tab)),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "设置"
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
