import AppKit

// MARK: - 悬浮窗

final class LyricsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 不拦截鼠标的文字标签，让拖动事件落到背景上
final class PassthroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// 当前行：左边已唱部分和右边未唱部分用不同颜色绘制
final class KaraokeLabel: NSView {
    private var sung = NSAttributedString()
    private var unsung = NSAttributedString()
    /// stops[i] = 前 i 个字符的宽度
    private var stops: [CGFloat] = [0]
    private var textSize = NSSize.zero

    var alignment: NSTextAlignment = .center
    /// 已唱到第几个字符；nil 表示整行都用主色
    var progress: Double? {
        didSet { if progress != oldValue { needsDisplay = true } }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: ceil(textSize.height))
    }

    func set(text: String, font: NSFont, sungColor: NSColor, unsungColor: NSColor, stroke: Bool) {
        func make(_ color: NSColor) -> NSAttributedString {
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if stroke {
                attrs[.strokeColor] = NSColor.black.withAlphaComponent(0.9)
                attrs[.strokeWidth] = -2.5
            }
            return NSAttributedString(string: text, attributes: attrs)
        }
        sung = make(sungColor)
        unsung = make(unsungColor)
        // 空文本也按一行的高度占位，避免窗口内容跳动
        textSize = text.isEmpty ? NSSize(width: 0, height: make(.white).size().height) : sung.size()
        if text.isEmpty { textSize.height = NSAttributedString(string: " ", attributes: [.font: font]).size().height }

        stops = [0]
        var utf16 = 0
        for ch in text {
            utf16 += ch.utf16.count
            stops.append(sung.attributedSubstring(from: NSRange(location: 0, length: utf16)).size().width)
        }
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private func x(for chars: Double) -> CGFloat {
        let last = stops.count - 1
        let c = min(max(chars, 0), Double(last))
        let i = min(Int(c), last)
        guard i < last else { return stops[last] }
        return stops[i] + CGFloat(c - Double(i)) * (stops[i + 1] - stops[i])
    }

    override func draw(_ dirtyRect: NSRect) {
        guard sung.length > 0 else { return }
        let w = bounds.width
        let px = progress.map { x(for: $0) }

        var ox: CGFloat
        if textSize.width <= w {
            switch alignment {
            case .left: ox = 0
            case .right: ox = w - textSize.width
            default: ox = (w - textSize.width) / 2
            }
        } else {
            // 一行放不下时跟着进度横向滚动
            ox = min(0, max(w - textSize.width, w * 0.4 - (px ?? 0)))
        }
        let origin = NSPoint(x: ox, y: (bounds.height - textSize.height) / 2)

        guard let px else {
            sung.draw(at: origin)
            return
        }
        let split = ox + px
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: split, y: 0, width: max(0, bounds.maxX - split), height: bounds.height).clip()
        unsung.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        NSRect(x: 0, y: 0, width: max(0, split), height: bounds.height).clip()
        sung.draw(at: origin)
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class DragView: NSView {
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

// MARK: - 读取 Music.app 状态

struct PlayerState {
    let track: TrackInfo
    let position: Double
    let playing: Bool
}

enum MusicError: Error { case notAuthorized }

enum MusicBridge {
    private static let script = NSAppleScript(source: """
        tell application "Music"
            if player state is stopped then return {}
            set t to current track
            return {name of t, artist of t, album of t, duration of t, player position, (player state is playing)}
        end tell
        """)

    static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
    }

    /// Music 未运行或已停止时返回 nil
    static func query() throws -> PlayerState? {
        guard isRunning, let script else { return nil }
        var err: NSDictionary?
        let r = script.executeAndReturnError(&err)
        if let err {
            if (err[NSAppleScript.errorNumber] as? Int) == -1743 { throw MusicError.notAuthorized }
            return nil
        }
        guard r.numberOfItems >= 6 else { return nil }
        let track = TrackInfo(
            title: r.atIndex(1)?.stringValue ?? "",
            artist: r.atIndex(2)?.stringValue ?? "",
            album: r.atIndex(3)?.stringValue ?? "",
            duration: r.atIndex(4)?.doubleValue ?? 0)
        guard !track.title.isEmpty else { return nil }
        return PlayerState(
            track: track,
            position: r.atIndex(5)?.doubleValue ?? 0,
            playing: r.atIndex(6)?.booleanValue ?? false)
    }
}

// MARK: - 主控制器

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum LyricsState {
        case idle, loading, missing
        case loaded(LyricsResult)
    }

    private var statusItem: NSStatusItem!
    private var panel: LyricsPanel!
    private var background: DragView!
    private let mainLabel = KaraokeLabel()
    private let subLabel = PassthroughLabel(labelWithString: "")

    private var track: TrackInfo?
    private var lyrics: LyricsState = .idle
    private var cache: [String: LyricsResult] = [:]
    private var basePosition = 0.0
    private var baseTime = Date()
    private var playing = false
    private var notAuthorized = false

    private let defaults = UserDefaults.standard
    private var visible: Bool {
        get { defaults.object(forKey: "visible") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "visible") }
    }
    private var locked: Bool {
        get { defaults.bool(forKey: "locked") }
        set { defaults.set(newValue, forKey: "locked") }
    }
    /// 正数表示歌词提前
    private var offset: Double {
        get { defaults.double(forKey: "offset") }
        set { defaults.set(newValue, forKey: "offset") }
    }
    private var lastSignature = ""
    private var shownMain: String?
    private var shownSub: String?
    private var shownMenuBar: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        NotificationCenter.default.addObserver(
            self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: nil)
        buildPanel()
        buildStatusItem()
        applyAppearance()

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(pollMusic), name: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil)

        let poll = Timer(timeInterval: 1.0, target: self, selector: #selector(pollMusic), userInfo: nil, repeats: true)
        let tick = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(render), userInfo: nil, repeats: true)
        RunLoop.main.add(poll, forMode: .common)
        RunLoop.main.add(tick, forMode: .common)
        pollMusic()
    }

    // MARK: 界面搭建

    private func buildPanel() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(CGFloat(Prefs.width), screen.width)
        let frame = NSRect(x: screen.midX - width / 2, y: screen.minY + 60, width: width, height: panelHeight)

        panel = LyricsPanel(
            contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        background = DragView(frame: NSRect(origin: .zero, size: frame.size))
        background.wantsLayer = true
        background.layer?.cornerRadius = 14

        subLabel.lineBreakMode = .byTruncatingTail
        subLabel.maximumNumberOfLines = 1
        for label in [mainLabel, subLabel] as [NSView] {
            label.wantsLayer = true
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        let stack = NSStackView(views: [mainLabel, subLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -20),
            mainLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            subLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        panel.contentView = background
        panel.setFrameAutosaveName("LyricsPanel")
    }

    private var panelHeight: CGFloat {
        let size = Prefs.fontSize
        let second = Prefs.secondLine == 3 ? 0 : size * 0.62 * 1.25 + 4
        return CGFloat(size * 1.25 + second + 28)
    }

    private func styled(_ text: String, font: NSFont, color: NSColor) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.alignment = Prefs.alignment
        para.lineBreakMode = .byTruncatingTail
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        if Prefs.effect == 1 {
            attrs[.strokeColor] = NSColor.black.withAlphaComponent(0.9)
            attrs[.strokeWidth] = -2.5
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    @objc private func defaultsChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel != nil, Prefs.signature != self.lastSignature else { return }
            self.applyAppearance()
        }
    }

    @objc private func openSettings() { SettingsWindow.show() }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "quote.bubble", accessibilityDescription: "悬浮歌词")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let title: String
        if notAuthorized { title = "未获得控制“音乐”的权限" }
        else if let track { title = "\(track.title) — \(track.artist)" }
        else { title = "未在播放" }
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        if case .loaded(let r) = lyrics {
            let wordSync = r.lines.contains { $0.words != nil }
            menu.addItem(
                withTitle: "歌词来源：\(r.source)\(wordSync ? "（逐词时间轴）" : "（逐行）")", action: nil,
                keyEquivalent: "")
        }
        menu.addItem(.separator())

        add(menu, "悬浮歌词", #selector(toggleVisible), checked: visible)
        add(menu, "菜单栏歌词", #selector(toggleMenuBar), checked: Prefs.menuBarLyrics)
        add(menu, "锁定（鼠标穿透）", #selector(toggleLocked), checked: locked)
        menu.addItem(.separator())

        menu.addItem(withTitle: String(format: "时间偏移：%+.1f 秒", offset), action: nil, keyEquivalent: "")
        add(menu, "歌词提前 0.5 秒", #selector(offsetEarlier))
        add(menu, "歌词延后 0.5 秒", #selector(offsetLater))
        add(menu, "重置偏移", #selector(offsetReset))
        menu.addItem(.separator())

        add(menu, "歌词样式…", #selector(openSettings), key: ",")
        add(menu, "重新搜索歌词", #selector(reloadLyrics))
        menu.addItem(.separator())
        add(menu, "退出", #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, checked: Bool = false, key: String = "") {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = checked ? .on : .off
    }

    private func applyAppearance() {
        lastSignature = Prefs.signature

        var shadow: NSShadow?
        if Prefs.effect == 0 {
            shadow = NSShadow()
            shadow?.shadowColor = NSColor.black.withAlphaComponent(0.85)
            shadow?.shadowBlurRadius = 5
            shadow?.shadowOffset = NSSize(width: 0, height: -1)
        }
        mainLabel.shadow = shadow
        subLabel.shadow = shadow

        var frame = panel.frame
        let maxWidth = panel.screen?.visibleFrame.width ?? 2400
        let width = min(CGFloat(Prefs.width), maxWidth)
        frame.origin.x = frame.midX - width / 2
        frame.size.width = width
        frame.size.height = panelHeight
        if frame != panel.frame { panel.setFrame(frame, display: true) }

        panel.ignoresMouseEvents = locked
        let opacity = locked ? Prefs.bgOpacity : max(0.35, Prefs.bgOpacity)
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(opacity).cgColor

        // 强制下一次 render 用新样式重绘
        shownMain = nil
        shownSub = nil
        shownMenuBar = nil
        if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        render()
    }

    // MARK: 菜单动作

    @objc private func toggleVisible() { visible.toggle(); applyAppearance() }
    @objc private func toggleMenuBar() { defaults.set(!Prefs.menuBarLyrics, forKey: "menuBarLyrics") }
    @objc private func toggleLocked() { locked.toggle(); applyAppearance() }
    @objc private func offsetEarlier() { offset += 0.5 }
    @objc private func offsetLater() { offset -= 0.5 }
    @objc private func offsetReset() { offset = 0 }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func reloadLyrics() {
        guard let track else { return }
        cache[track.key] = nil
        loadLyrics(for: track)
    }

    // MARK: 播放状态

    @objc private func pollMusic() {
        do {
            let state = try MusicBridge.query()
            notAuthorized = false
            guard let state else {
                track = nil
                lyrics = .idle
                playing = false
                return
            }
            // 只在偏差明显或播放状态变化时重新对时，避免每秒校准造成进度条抖动
            let expected = basePosition + (playing ? Date().timeIntervalSince(baseTime) : 0)
            if state.playing != playing || state.track != track || abs(state.position - expected) > 0.15 {
                basePosition = state.position
                baseTime = Date()
            }
            playing = state.playing
            if state.track != track {
                track = state.track
                loadLyrics(for: state.track)
            }
        } catch {
            notAuthorized = true
            track = nil
            lyrics = .idle
            playing = false
        }
    }

    private func loadLyrics(for track: TrackInfo) {
        if let cached = cache[track.key] {
            lyrics = .loaded(cached)
            return
        }
        lyrics = .loading
        Task { @MainActor in
            let result = await LyricsFetcher.fetch(track)
            guard self.track == track else { return }
            if let result {
                self.cache[track.key] = result
                self.lyrics = .loaded(result)
            } else {
                self.lyrics = .missing
            }
        }
    }

    // MARK: 渲染

    @objc private func render() {
        var main = ""
        var sub = ""
        var progress: Double?
        var menuBar = ""

        if notAuthorized {
            main = "需要权限才能读取播放信息"
            sub = "系统设置 › 隐私与安全性 › 自动化 › 允许 FloatingLyrics 控制“音乐”"
        } else if let track {
            let heading = track.artist.isEmpty ? track.title : "\(track.title) — \(track.artist)"
            switch lyrics {
            case .idle:
                main = heading
            case .loading:
                main = heading
                sub = "正在搜索歌词…"
            case .missing:
                main = heading
                sub = "未找到歌词"
            case .loaded(let result):
                let now = basePosition + (playing ? Date().timeIntervalSince(baseTime) : 0) + offset
                let lines = result.lines
                if let idx = lines.lastIndex(where: { $0.time <= now }) {
                    let line = lines[idx]
                    main = line.text.isEmpty ? "♪" : line.text
                    menuBar = main
                    if Prefs.karaoke, !line.text.isEmpty {
                        let nextTime = idx + 1 < lines.count ? lines[idx + 1].time : track.duration
                        progress = line.progress(at: now, nextLineTime: nextTime)
                    }
                    let next = lines[(idx + 1)...].first(where: { !$0.text.isEmpty })?.text ?? ""
                    switch Prefs.secondLine {
                    case 1: sub = line.translation ?? ""
                    case 2: sub = next
                    default: sub = line.translation ?? next
                    }
                } else {
                    main = heading
                    menuBar = heading
                    sub = lines.first(where: { !$0.text.isEmpty })?.text ?? ""
                }
            }
        } else if !locked {
            main = "悬浮歌词"
            sub = "拖动可调整位置，在菜单栏里锁定"
        }

        updateMenuBar(menuBar)
        guard visible else { return }

        if Prefs.secondLine == 3 { sub = "" }
        let size = Prefs.fontSize
        if shownMain != main {
            // 样式变化（shownMain 为 nil）时不做动画，只有换句时才淡入淡出
            if Prefs.fade, shownMain != nil { fade(mainLabel) }
            mainLabel.alignment = Prefs.alignment
            mainLabel.set(
                text: main, font: Prefs.font(size: size), sungColor: Prefs.textColor,
                unsungColor: Prefs.unsungColor, stroke: Prefs.effect == 1)
            shownMain = main
        }
        mainLabel.progress = progress
        if shownSub != sub {
            if Prefs.fade, shownSub != nil { fade(subLabel) }
            subLabel.attributedStringValue = styled(sub, font: Prefs.font(size: size * 0.62), color: Prefs.subColor)
            shownSub = sub
        }
        subLabel.isHidden = sub.isEmpty
    }

    /// 菜单栏歌词：图标右边显示当前这一句，太长就截断
    private func updateMenuBar(_ text: String) {
        let wanted = Prefs.menuBarLyrics ? text : ""
        guard wanted != shownMenuBar, let button = statusItem.button else { return }
        shownMenuBar = wanted
        guard !wanted.isEmpty else {
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }
        let font = NSFont.menuBarFont(ofSize: 0)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        func width(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: attrs).width }

        var shown = wanted
        let limit = CGFloat(Prefs.menuBarWidth)
        if width(shown) > limit {
            var chars = Array(wanted)
            while chars.count > 1 {
                chars.removeLast()
                shown = String(chars).trimmingCharacters(in: .whitespaces) + "…"
                if width(shown) <= limit { break }
            }
        }
        button.font = font
        button.title = " " + shown
        button.imagePosition = .imageLeading
    }

    private func fade(_ label: NSView) {
        let t = CATransition()
        t.type = .fade
        t.duration = 0.25
        label.layer?.add(t, forKey: "fade")
    }
}
