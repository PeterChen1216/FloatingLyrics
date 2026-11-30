import AppKit

// MARK: - 悬浮窗

final class LyricsPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 歌词条左右两端的拖动条，用来调整长度
final class ResizeHandle: NSView {
    var leftEdge = false
    var onEnd: (() -> Void)?
    private let grip = CALayer()
    /// 那条小白条平时不显示，鼠标移到歌词条上才出现；拖动的区域一直都在
    var showsGrip = false { didSet { grip.opacity = showsGrip ? 1 : 0 } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        grip.backgroundColor = NSColor.white.withAlphaComponent(0.45).cgColor
        grip.cornerRadius = 2
        grip.opacity = 0
        layer?.addSublayer(grip)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = min(28, bounds.height * 0.45)
        grip.frame = NSRect(x: bounds.midX - 2, y: bounds.midY - h / 2, width: 4, height: h)
    }

    // 歌词窗口永远不是当前窗口，系统默认的光标区域不生效，要自己处理
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.cursorUpdate, .mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
    override func mouseEntered(with event: NSEvent) { NSCursor.resizeLeftRight.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let startX = NSEvent.mouseLocation.x
        let start = window.frame
        let maxWidth = window.screen?.visibleFrame.width ?? 2400
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), e.type != .leftMouseUp {
            let dx = NSEvent.mouseLocation.x - startX
            let width = (min(max(start.width + (leftEdge ? -dx : dx), 300), maxWidth)).rounded()
            var frame = start
            frame.size.width = width
            if leftEdge { frame.origin.x = start.maxX - width }
            window.setFrame(frame, display: true)
        }
        onEnd?()
    }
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

    /// 左边不透明、右边全透明，用来在已唱和未唱之间做过渡
    private static let edge = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [CGColor(red: 0, green: 0, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
        locations: [0, 1])!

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
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // 分界处不是一刀切，而是一小段渐变，这样进度往前走的时候看起来是“染”过去的
        // 渐变以进度为中心，一半在前一半在后；行首和行尾收一下，保证开头不提前亮、结尾能染满
        let feather = max(6, textSize.height * 0.3)
        let lead = max(min(feather / 2, px), feather - (textSize.width - px))
        let split = ox + px + lead
        let from = CGPoint(x: split - feather, y: 0), to = CGPoint(x: split, y: 0)
        for (text, mode) in [(unsung, CGBlendMode.destinationOut), (sung, CGBlendMode.destinationIn)] {
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            text.draw(at: origin)
            ctx.setBlendMode(mode)
            ctx.drawLinearGradient(
                Self.edge, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }
}

/// 歌词条上的小按钮。系统按钮的实际外框会比约束定的大一圈，而且大多少跟着图标变，
/// 换个图标（播放变暂停）背景方块就会挪一下。这里把这一圈去掉，外框严格等于约束定的大小。
final class BarButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
}

/// 歌名和歌手的小标签，只是给人看的，不拦鼠标
final class InfoPill: NSView {
    let label = PassthroughLabel(labelWithString: "")
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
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

    /// 让“音乐”做一个动作：playpause、next track、previous track
    static func send(_ command: String) {
        guard isRunning else { return }
        // 脚本编译一次要几十毫秒，编好的留着下次直接用。只在查询那条线程上调用，不用加锁
        let script = commands[command] ?? NSAppleScript(source: "tell application \"Music\" to \(command)")
        commands[command] = script
        script?.executeAndReturnError(nil)
    }
    private static var commands: [String: NSAppleScript] = [:]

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

/// 向“音乐”查询一次要五六十毫秒。放在主线程上每秒查一次，动画每秒就会顿一下，
/// 所以单独开一条线程专门干这件事，脚本也只在这条线程上创建和执行。
final class MusicPoller {
    enum Result {
        case state(PlayerState?)
        case notAuthorized
    }

    private let wake = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var pending = false
    private var commands: [String] = []
    /// 在主线程上回调；sampledAt 是这次进度大约对应的时刻（CACurrentMediaTime）
    var onResult: ((Result, Double) -> Void)?

    init() {
        let thread = Thread { [weak self] in
            while let self {
                self.wake.wait()
                self.lock.lock()
                self.pending = false
                let commands = self.commands
                self.commands = []
                self.lock.unlock()
                commands.forEach(MusicBridge.send)
                let asked = CACurrentMediaTime()
                let result: Result
                do { result = .state(try MusicBridge.query()) } catch { result = .notAuthorized }
                let sampledAt = (asked + CACurrentMediaTime()) / 2
                DispatchQueue.main.async { self.onResult?(result, sampledAt) }
            }
        }
        thread.name = "MusicPoller"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// 切歌、暂停也在这条线程上发，发完马上查一次，界面能立刻跟上
    func send(_ command: String) {
        lock.lock(); commands.append(command); lock.unlock()
        request()
    }

    /// 上一次还没查完就不再排队
    func request() {
        lock.lock()
        let busy = pending
        pending = true
        lock.unlock()
        if !busy { wake.signal() }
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
    private let lockButton = BarButton()
    private let closeButton = BarButton()
    private let previousButton = BarButton()
    private let playButton = BarButton()
    private let nextButton = BarButton()
    private let handles = [ResizeHandle(), ResizeHandle()]

    private let infoPill = InfoPill()
    private var track: TrackInfo? { didSet { if track != oldValue { updateInfo() } } }
    private var lyrics: LyricsState = .idle
    private var cache: [String: LyricsResult] = [:]
    private var basePosition = 0.0
    private var baseTime = CACurrentMediaTime()
    /// 还没补上的对时误差，在 render 里一点点摊掉，不让进度突然跳一下
    private var slew = 0.0
    private var lastFrame = CACurrentMediaTime()
    private var frameLink: AnyObject?
    private var playhead: Double { basePosition + (playing ? CACurrentMediaTime() - baseTime : 0) }
    private var playing = false { didSet { if playing != oldValue { updatePlayButton() } } }
    private let poller = MusicPoller()
    /// 上一帧显示的是第几行，下一帧先看它还对不对，不用每帧从头找
    private var lineHint: Int?
    // render 每秒要跑上百次，用到的设置在这里存一份，设置变了再更新
    private var karaoke = true
    private var autoHide = true
    private var followMouse = false
    private var hotkeysOn: Bool?
    /// 鼠标是不是在歌词条上（只在锁定时更新）
    private var mouseNear = false
    private var faded = false
    private var trackChangedAt = 0.0
    /// 用快捷键调偏移时，在第二行临时提示一下
    private var flashText = ""
    private var flashUntil = 0.0
    /// 鼠标换到另一块屏幕后要停一会儿才跟过去，免得只是路过就跳
    private var screenCandidate: NSScreen?
    private var screenSince = 0.0
    private var newVersion: String?
    private var secondLine = 0
    private var menuBarLyrics = false
    private var notAuthorized = false

    private let defaults = UserDefaults.standard
    private var visible = true { didSet { defaults.set(visible, forKey: "visible") } }
    private var locked = false { didSet { defaults.set(locked, forKey: "locked") } }
    /// 正数表示歌词提前
    /// 当前这首歌的歌词时间偏移，正数是歌词提前。每首歌单独记在 SongMemory 里
    private var offset = 0.0
    private weak var offsetSlider: NSSlider?
    private weak var offsetLabel: NSTextField?
    private var lastSignature = ""
    private var shownMain: String?
    private var shownSub: String?
    private var shownMenuBar: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        visible = defaults.bool(forKey: "visible")
        locked = defaults.bool(forKey: "locked")
        poller.onResult = { [weak self] result, at in self?.apply(result, sampledAt: at) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: nil)
        buildPanel()
        buildStatusItem()
        applyAppearance()

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(pollMusic), name: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil)

        HotkeyCenter.shared.handler = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleVisible: self.toggleVisible()
            case .toggleLocked: self.toggleLocked()
            case .earlier: self.offsetEarlier()
            case .later: self.offsetLater()
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification,
            object: nil)
        checkForUpdate()
        let daily = Timer(timeInterval: 86400, target: self, selector: #selector(checkForUpdate), userInfo: nil, repeats: true)
        RunLoop.main.add(daily, forMode: .common)

        let poll = Timer(timeInterval: 1.0, target: self, selector: #selector(pollMusic), userInfo: nil, repeats: true)
        // 变色跟着屏幕刷新率画（macOS 14 起）；老系统用 60 帧的定时器。
        // 屏幕刷新的回调在不需要的时候会暂停，所以另外留一个慢的定时器负责状态变化。
        var interval = 1.0 / 60
        if #available(macOS 14.0, *) {
            let link = mainLabel.displayLink(target: self, selector: #selector(frame(_:)))
            link.add(to: .main, forMode: .common)
            frameLink = link
            interval = 0.1
        }
        let tick = Timer(timeInterval: interval, target: self, selector: #selector(render), userInfo: nil, repeats: true)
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

        // 两端的拖动条：解锁时可以拖着改长度
        handles[0].leftEdge = true
        for handle in handles {
            handle.translatesAutoresizingMaskIntoConstraints = false
            handle.onEnd = { [weak self] in
                guard let self else { return }
                self.defaults.set(Double(self.panel.frame.width), forKey: "width")
            }
            background.addSubview(handle)
            NSLayoutConstraint.activate([
                handle.topAnchor.constraint(equalTo: background.topAnchor),
                handle.bottomAnchor.constraint(equalTo: background.bottomAnchor),
                handle.widthAnchor.constraint(equalToConstant: 14),
            ])
        }
        handles[0].leadingAnchor.constraint(equalTo: background.leadingAnchor).isActive = true
        handles[1].trailingAnchor.constraint(equalTo: background.trailingAnchor).isActive = true

        // 两个角上的小按钮，鼠标移到歌词条上才出现。
        // 右上角是叉和锁：叉只在解锁时有，点了就把悬浮歌词关掉（菜单或快捷键可以再打开）。
        // 左上角是上一首、播放/暂停、下一首，锁没锁都能点。inset 为负表示靠左边。
        let buttons: [(NSButton, Selector, CGFloat)] = [
            (closeButton, #selector(toggleVisible), 6), (lockButton, #selector(toggleLocked), 32),
            (previousButton, #selector(previousTrack), -6), (playButton, #selector(playPause), -32),
            (nextButton, #selector(nextTrack), -58),
        ]
        for (button, action, inset) in buttons {
            button.isBordered = false
            button.title = ""
            // 默认的按钮按下去图标会往里“陷”一下，位置跟着动；这里只要图标，按下不位移
            button.setButtonType(.momentaryChange)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            button.target = self
            button.action = action
            button.contentTintColor = .white
            button.wantsLayer = true
            // 歌词条圆角 14，按钮离边 6，按钮圆角取 14 - 6 = 8，两条弧线才是同心的
            button.layer?.cornerRadius = 8
            button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            button.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(button)
            NSLayoutConstraint.activate([
                button.topAnchor.constraint(equalTo: background.topAnchor, constant: 6),
                inset > 0
                    ? button.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -inset)
                    : button.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: -inset),
                button.widthAnchor.constraint(equalToConstant: 22),
                button.heightAnchor.constraint(equalToConstant: 22),
            ])
        }
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .bold))
        closeButton.toolTip = "关掉悬浮歌词，可以在菜单栏里再打开"
        previousButton.image = NSImage(systemSymbolName: "backward.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        previousButton.toolTip = "上一首"
        nextButton.image = NSImage(systemSymbolName: "forward.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        nextButton.toolTip = "下一首"
        updatePlayButton()

        // 切歌按钮右边跟一个小标签，写着歌名和歌手，也是鼠标移上来才出现。太长就截断，不会伸到锁那边
        let label = infoPill.label
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        infoPill.wantsLayer = true
        infoPill.layer?.cornerRadius = 8
        infoPill.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        infoPill.translatesAutoresizingMaskIntoConstraints = false
        infoPill.addSubview(label)
        background.addSubview(infoPill)
        NSLayoutConstraint.activate([
            infoPill.topAnchor.constraint(equalTo: background.topAnchor, constant: 6),
            infoPill.heightAnchor.constraint(equalToConstant: 22),
            infoPill.leadingAnchor.constraint(equalTo: nextButton.trailingAnchor, constant: 4),
            infoPill.trailingAnchor.constraint(lessThanOrEqualTo: lockButton.leadingAnchor, constant: -6),
            label.leadingAnchor.constraint(equalTo: infoPill.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: infoPill.trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: infoPill.centerYAnchor),
        ])
        updateInfo()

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

    // 名字故意不叫 openSettings：新系统会给“看起来像设置”的菜单项自动配一个齿轮图标
    @objc private func showStyleWindow() { SettingsWindow.show() }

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
        if let newVersion {
            add(menu, "有新版本 \(newVersion)，点这里下载", #selector(openReleases))
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        add(menu, "悬浮歌词", #selector(toggleVisible), checked: visible)
        add(menu, "菜单栏歌词", #selector(toggleMenuBar), checked: menuBarLyrics)
        add(menu, "锁定", #selector(toggleLocked), checked: locked)
        menu.addItem(.separator())

        // 不常用的两组收进子菜单：对不上时调时间，配错了换来源
        let timing = NSMenu()
        let sliderItem = NSMenuItem()
        sliderItem.view = makeOffsetView()
        timing.addItem(sliderItem)
        timing.addItem(.separator())
        add(timing, "重置", #selector(offsetReset))
        let timingTitle = offset == 0 ? "歌词时间" : String(format: "歌词时间（%+.2f 秒）", offset)
        menu.addItem(withTitle: timingTitle, action: nil, keyEquivalent: "").submenu = timing

        if let track {
            let current = SongMemory.source(for: track.key) ?? "auto"
            let sub = NSMenu()
            if case .loaded(let r) = lyrics {
                let wordSync = r.lines.contains { $0.words != nil }
                sub.addItem(withTitle: "现在用的：\(r.source)\(wordSync ? "（逐字）" : "（逐行）")", action: nil, keyEquivalent: "")
                sub.addItem(.separator())
            }
            // 只对当前这首歌生效
            for (id, name) in [("auto", "自动"), ("kugou", "酷狗"), ("netease", "网易云"), ("lrclib", "LRCLIB")] {
                let item = sub.addItem(withTitle: name, action: #selector(pickSource(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = id
                item.state = id == current ? .on : .off
            }
            sub.addItem(.separator())
            add(sub, "重新搜索", #selector(reloadLyrics))
            menu.addItem(withTitle: "歌词来源", action: nil, keyEquivalent: "").submenu = sub
        }
        menu.addItem(.separator())
        add(menu, "设置…", #selector(showStyleWindow))
        add(menu, "退出", #selector(quit), key: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, checked: Bool = false, key: String = "") {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
        item.state = checked ? .on : .off
    }

    private func applyAppearance() {
        lastSignature = Prefs.signature
        karaoke = Prefs.karaoke
        secondLine = Prefs.secondLine
        menuBarLyrics = Prefs.menuBarLyrics
        autoHide = Prefs.autoHide
        followMouse = Prefs.screenMode == 1
        if hotkeysOn != Prefs.hotkeys {
            hotkeysOn = Prefs.hotkeys
            HotkeyCenter.shared.reload()
        }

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
        lockButton.image = NSImage(
            systemSymbolName: locked ? "lock.fill" : "lock.open.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        lockButton.toolTip = locked ? "解锁，可以拖动和调整长度" : "锁定，鼠标可以点到后面的窗口"
        closeButton.isHidden = locked
        mouseNear = panel.frame.contains(NSEvent.mouseLocation)
        showControls(mouseNear, animated: false)
        handles.forEach { $0.isHidden = locked }
        let opacity = locked ? Prefs.bgOpacity : max(0.35, Prefs.bgOpacity)
        background.layer?.backgroundColor = NSColor.black.withAlphaComponent(opacity).cgColor

        // 强制下一次 render 用新样式重绘
        shownMain = nil
        shownSub = nil
        shownMenuBar = nil
        if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
        render()
    }

    private func showControls(_ on: Bool, animated: Bool = true) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animated ? 0.15 : 0
            lockButton.animator().alphaValue = on ? 1 : 0
            closeButton.animator().alphaValue = on ? 1 : 0
            playbackButtons.forEach { $0.animator().alphaValue = on ? 1 : 0 }
            infoPill.animator().alphaValue = on ? 1 : 0
        }
        handles.forEach { $0.showsGrip = on }
    }

    private var playbackButtons: [NSButton] { [previousButton, playButton, nextButton] }

    private func updateInfo() {
        let parts = [track?.title, track?.artist].compactMap { $0 }.filter { !$0.isEmpty }
        infoPill.label.stringValue = parts.joined(separator: " · ")
        infoPill.isHidden = parts.isEmpty
    }

    private func updatePlayButton() {
        playButton.image = NSImage(
            systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        playButton.toolTip = playing ? "暂停" : "播放"
    }

    /// 点了按钮之后的一小段时间里，以按钮为准，不让还没反应过来的旧状态把图标又改回去
    private var commandedAt = 0.0

    private func command(_ text: String) {
        commandedAt = CACurrentMediaTime()
        poller.send(text)
        // 平时一秒才查一次，点完多查两次，歌名和歌词能跟得快一些
        for delay in [0.25, 0.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.poller.request() }
        }
    }

    @objc private func previousTrack() { command("previous track") }
    @objc private func nextTrack() { command("next track") }
    @objc private func playPause() {
        // 不等“音乐”回话，图标和歌词进度先变，点下去马上有反应
        let now = CACurrentMediaTime()
        basePosition = playhead
        baseTime = now
        slew = 0
        playing.toggle()
        command("playpause")
    }

    // MARK: 菜单动作

    @objc private func toggleVisible() { visible.toggle(); applyAppearance() }
    @objc private func toggleMenuBar() { defaults.set(!Prefs.menuBarLyrics, forKey: "menuBarLyrics") }
    @objc private func toggleLocked() { locked.toggle(); applyAppearance() }
    /// 快捷键一次挪 0.1 秒，菜单里的滑块和两头的按钮是 0.05 秒一格
    @objc private func offsetEarlier() { setOffset(offset + 0.1) }
    @objc private func offsetLater() { setOffset(offset - 0.1) }
    @objc private func offsetReset() { setOffset(0) }
    @objc private func offsetNudgeEarlier() { setOffset(offset + 0.05) }
    @objc private func offsetNudgeLater() { setOffset(offset - 0.05) }
    @objc private func offsetSlid(_ sender: NSSlider) { setOffset(sender.doubleValue) }

    /// 改当前这首歌的偏移，并记下来，下次放到这首歌自动套用
    private func setOffset(_ value: Double) {
        offset = min(10, max(-10, (value * 20).rounded() / 20))
        if let track { SongMemory.setOffset(offset, for: track.key) }
        offsetSlider?.doubleValue = offset
        offsetLabel?.stringValue = offsetText
        flashText = "歌词时间：" + offsetText
        flashUntil = CACurrentMediaTime() + 1.5
    }

    private var offsetText: String {
        offset == 0 ? "没有偏移" : String(format: "%@ %.2f 秒", offset > 0 ? "提前" : "延后", abs(offset))
    }

    /// 菜单里调歌词时间的那一块：上面是当前的值，下面是滑块，两头的按钮一次挪一格
    private func makeOffsetView() -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 58))
        let label = NSTextField(labelWithString: offsetText)
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 34, width: 300, height: 16)
        view.addSubview(label)
        offsetLabel = label

        let slider = NSSlider(value: offset, minValue: -5, maxValue: 5, target: self, action: #selector(offsetSlid))
        slider.isContinuous = true
        slider.frame = NSRect(x: 62, y: 6, width: 176, height: 24)
        view.addSubview(slider)
        offsetSlider = slider

        for (title, x, action) in [("延后", 12.0, #selector(offsetNudgeLater)), ("提前", 242.0, #selector(offsetNudgeEarlier))] {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .inline
            button.controlSize = .small
            button.font = .systemFont(ofSize: 11)
            button.frame = NSRect(x: x, y: 8, width: 46, height: 20)
            view.addSubview(button)
        }
        return view
    }
    /// “音乐”退出时跟着退出（设置里可以开）
    @objc private func appTerminated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == "com.apple.Music", Prefs.quitWithMusic { NSApp.terminate(nil) }
    }

    @objc private func openReleases() { NSWorkspace.shared.open(Updater.releasesPage) }

    @objc private func checkForUpdate() {
        guard Prefs.checkUpdates else { return }
        Task { @MainActor in self.newVersion = await Updater.newerVersion() }
    }

    // MARK: 多显示器

    /// 把歌词条挪到另一块屏幕上，保持它在屏幕里的相对位置
    private func move(to target: NSScreen, from current: NSScreen?) {
        let old = panel.frame
        let a = (current ?? target).visibleFrame, b = target.visibleFrame
        var frame = old
        frame.size.width = min(old.width, b.width)
        func unit(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        let fx = a.width > old.width ? unit((old.minX - a.minX) / (a.width - old.width)) : 0.5
        let fy = a.height > old.height ? unit((old.minY - a.minY) / (a.height - old.height)) : 0
        frame.origin.x = b.minX + fx * (b.width - frame.width)
        frame.origin.y = b.minY + fy * (b.height - frame.height)
        panel.setFrame(frame, display: true)
    }

    /// 拔掉显示器之后，歌词条如果落在了屏幕外面，就挪回主屏幕
    @objc private func screensChanged() {
        guard let main = NSScreen.main else { return }
        let onScreen = NSScreen.screens.contains { $0.frame.intersection(panel.frame).width > 60 }
        if !onScreen { move(to: main, from: nil) }
    }

    private func followMouseScreen(now: Double) {
        guard followMouse, visible, NSScreen.screens.count > 1, NSEvent.pressedMouseButtons == 0 else {
            screenCandidate = nil
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { $0.frame.contains(mouse) }), target != panel.screen else {
            screenCandidate = nil
            return
        }
        if screenCandidate != target {
            screenCandidate = target
            screenSince = now
        } else if now - screenSince > 0.6 {
            move(to: target, from: panel.screen)
            screenCandidate = nil
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func pickSource(_ sender: NSMenuItem) {
        guard let track, let id = sender.representedObject as? String else { return }
        SongMemory.setSource(id == "auto" ? nil : id, for: track.key)
        cache[track.key] = nil
        loadLyrics(for: track)
    }

    @objc private func reloadLyrics() {
        guard let track else { return }
        cache[track.key] = nil
        loadLyrics(for: track)
    }

    // MARK: 播放状态

    @objc private func pollMusic() { poller.request() }

    private func apply(_ result: MusicPoller.Result, sampledAt: Double) {
        guard case .state(let found) = result, let state = found else {
            if case .notAuthorized = result { notAuthorized = true } else { notAuthorized = false }
            track = nil
            lyrics = .idle
            playing = false
            return
        }
        notAuthorized = false
        // 刚点过播放/暂停，“音乐”可能还没来得及变，这时候查到的旧状态不算数
        if state.playing != playing, state.track == track, CACurrentMediaTime() - commandedAt < 0.8 { return }
        // 结果是在后台查的，拿到手时已经过了一小会儿，把这段时间补上
        let now = CACurrentMediaTime()
        let position = state.position + (state.playing ? now - sampledAt : 0)
        // 偏差大（拖了进度、切歌、暂停）就直接对时；小偏差交给 render 慢慢追，画面不会跳
        let err = position - playhead
        if state.playing != playing || state.track != track || abs(err) > 0.4 {
            basePosition = position
            baseTime = now
            slew = 0
        } else if state.playing {
            slew = abs(err) > 0.03 ? err * 0.6 : 0
        }
        playing = state.playing
        if state.track != track {
            trackChangedAt = now
            track = state.track
            offset = SongMemory.offset(for: state.track.key)
            loadLyrics(for: state.track)
        }
    }

    private func loadLyrics(for track: TrackInfo) {
        if let cached = cache[track.key] {
            lyrics = .loaded(cached)
            return
        }
        lyrics = .loading
        Task { @MainActor in
            let source = SongMemory.source(for: track.key) ?? "auto"
            let result = await LyricsFetcher.fetch(track, only: source)
            guard self.track == track, (SongMemory.source(for: track.key) ?? "auto") == source else { return }
            if let result {
                self.cache[track.key] = result
                self.lyrics = .loaded(result)
            } else {
                self.lyrics = .missing
            }
        }
    }

    // MARK: 渲染

    @objc private func frame(_ link: AnyObject) { render() }

    @objc private func render() {
        let t = CACurrentMediaTime()
        let dt = min(t - lastFrame, 0.1)
        lastFrame = t
        if slew != 0 {
            // 最多让播放速度快或慢 8%，肉眼看不出来
            let step = max(-dt * 0.08, min(dt * 0.08, slew))
            basePosition += step
            slew -= step
        }
        if #available(macOS 14.0, *), let link = frameLink as? CADisplayLink {
            link.isPaused = !(playing && visible && karaoke)
        }

        if visible {
            // 锁、叉和两端的小白条平时都不显示，鼠标移到歌词条上才出现，免得挡歌词
            let mouse = NSEvent.mouseLocation
            let near = panel.frame.contains(mouse)
            if near != mouseNear {
                mouseNear = near
                showControls(near)
            }
            if locked {
                // 锁定时整条歌词不接收鼠标，只有鼠标移到锁或者切歌那几个按钮上时才临时接收，这样还能点它们
                var onButton = false
                if near {
                    onButton = ([lockButton] + playbackButtons).contains {
                        panel.convertToScreen($0.convert($0.bounds, to: nil)).insetBy(dx: -4, dy: -4).contains(mouse)
                    }
                }
                if panel.ignoresMouseEvents == onButton { panel.ignoresMouseEvents = !onButton }
            }
        }

        followMouseScreen(now: t)

        var main = ""
        var sub = ""
        // 这会儿没有词可看（间奏，或者这首歌没搜到歌词）
        var quiet = false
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
                quiet = t - trackChangedAt > 4
            case .loaded(let result):
                let now = playhead + offset
                let lines = result.lines
                if let idx = lineIndex(in: lines, at: now) {
                    let line = lines[idx]
                    main = line.text.isEmpty ? "♪" : line.text
                    quiet = line.text.isEmpty
                    menuBar = main
                    if karaoke, !line.text.isEmpty {
                        let nextTime = idx + 1 < lines.count ? lines[idx + 1].time : track.duration
                        progress = line.progress(at: now, nextLineTime: nextTime)
                    }
                    let next = lines[(idx + 1)...].first(where: { !$0.text.isEmpty })?.text ?? ""
                    switch secondLine {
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

        // 锁定时没词就淡出，有词了再回来；鼠标移上来也会显示，方便点锁
        let hide = autoHide && locked && quiet && !mouseNear
        if hide != faded {
            faded = hide
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.4
                panel.animator().alphaValue = hide ? 0 : 1
            }
        }
        if t < flashUntil { sub = flashText }

        if secondLine == 3 { sub = "" }
        if shownMain != main {
            let size = Prefs.fontSize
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
            subLabel.attributedStringValue = styled(
                sub, font: Prefs.font(size: Prefs.fontSize * 0.62), color: Prefs.subColor)
            shownSub = sub
        }
        subLabel.isHidden = sub.isEmpty
    }

    private func lineIndex(in lines: [LyricLine], at now: Double) -> Int? {
        if let i = lineHint, i < lines.count, lines[i].time <= now, i + 1 == lines.count || lines[i + 1].time > now {
            return i
        }
        lineHint = lines.lastIndex(where: { $0.time <= now })
        return lineHint
    }

    /// 菜单栏歌词：图标右边显示当前这一句，太长就截断
    private func updateMenuBar(_ text: String) {
        let wanted = menuBarLyrics ? text : ""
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
