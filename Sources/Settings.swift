import AppKit
import ServiceManagement
import SwiftUI

// MARK: - 样式偏好

enum Prefs {
    static let d = UserDefaults.standard

    private static let defaultValues: [String: Any] = [
        "visible": true,
        "fontFamily": "",        // 空 = 系统字体
        "fontWeight": 2,         // 0 常规 1 中等 2 粗体
        "fontSize": 30.0,
        "textColor": "#FFFFFFFF",
        "subColor": "#FFFFFFB3",
        "karaoke": true,
        "unsungColor": "#FFFFFF80",
        "effect": 0,            // 0 阴影 1 描边 2 无
        "secondLine": 0,         // 0 翻译优先 1 仅翻译 2 下一句 3 不显示
        "alignment": 1,          // 0 左 1 中 2 右
        "bgOpacity": 0.0,
        "width": 640.0,
        "fade": true,
        "menuBarLyrics": false,
        "menuBarWidth": 260.0,
    ]

    static func register() { d.register(defaults: defaultValues) }

    /// 所有外观相关设置拼成的字符串，用来判断是否需要重绘
    static var signature: String {
        defaultValues.keys.sorted().map { "\(d.object(forKey: $0) ?? "")" }.joined(separator: "|")
    }

    static var fontSize: Double { min(max(d.double(forKey: "fontSize"), 16), 72) }
    static var width: Double { min(max(d.double(forKey: "width"), 300), 2400) }
    static var bgOpacity: Double { d.double(forKey: "bgOpacity") }
    static var effect: Int { d.integer(forKey: "effect") }
    static var secondLine: Int { d.integer(forKey: "secondLine") }
    static var fade: Bool { d.bool(forKey: "fade") }
    static var menuBarLyrics: Bool { d.bool(forKey: "menuBarLyrics") }
    static var menuBarWidth: Double { min(max(d.double(forKey: "menuBarWidth"), 80), 800) }
    static var karaoke: Bool { d.bool(forKey: "karaoke") }
    static var unsungColor: NSColor { NSColor(hex: d.string(forKey: "unsungColor") ?? "") ?? .white }
    static var textColor: NSColor { NSColor(hex: d.string(forKey: "textColor") ?? "") ?? .white }
    static var subColor: NSColor { NSColor(hex: d.string(forKey: "subColor") ?? "") ?? .white }

    static var alignment: NSTextAlignment {
        switch d.integer(forKey: "alignment") {
        case 0: return .left
        case 2: return .right
        default: return .center
        }
    }

    static func font(size: Double) -> NSFont {
        let weight = d.integer(forKey: "fontWeight")
        let family = d.string(forKey: "fontFamily") ?? ""
        if !family.isEmpty,
           let f = NSFontManager.shared.font(
               withFamily: family, traits: weight >= 2 ? .boldFontMask : [],
               weight: weight == 1 ? 6 : 5, size: size) {
            return f
        }
        let w: NSFont.Weight = weight >= 2 ? .bold : (weight == 1 ? .medium : .regular)
        return .systemFont(ofSize: size, weight: w)
    }
}

extension NSColor {
    /// "#RRGGBBAA"
    convenience init?(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 8, let v = UInt32(s, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((v >> 24) & 0xFF) / 255, green: CGFloat((v >> 16) & 0xFF) / 255,
            blue: CGFloat((v >> 8) & 0xFF) / 255, alpha: CGFloat(v & 0xFF) / 255)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#FFFFFFFF" }
        func b(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(
            format: "#%02X%02X%02X%02X", b(c.redComponent), b(c.greenComponent), b(c.blueComponent),
            b(c.alphaComponent))
    }
}

// MARK: - 设置界面

struct SettingsView: View {
    @AppStorage("fontFamily") private var fontFamily = ""
    @AppStorage("fontWeight") private var fontWeight = 2
    @AppStorage("fontSize") private var fontSize = 30.0
    @AppStorage("textColor") private var textColor = "#FFFFFFFF"
    @AppStorage("subColor") private var subColor = "#FFFFFFB3"
    @AppStorage("karaoke") private var karaoke = true
    @AppStorage("unsungColor") private var unsungColor = "#FFFFFF80"
    @AppStorage("effect") private var effect = 0
    @AppStorage("secondLine") private var secondLine = 0
    @AppStorage("alignment") private var alignment = 1
    @AppStorage("bgOpacity") private var bgOpacity = 0.0
    @AppStorage("width") private var width = 640.0
    @AppStorage("fade") private var fade = true
    @AppStorage("menuBarLyrics") private var menuBarLyrics = false
    @AppStorage("menuBarWidth") private var menuBarWidth = 260.0

    @State var tab = 0
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = ""

    static func height(for tab: Int) -> CGFloat { tab == 0 ? 430 : 750 }

    private let families = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }

    private let presets: [(name: String, main: String, sub: String)] = [
        ("经典白", "#FFFFFFFF", "#FFFFFFB3"),
        ("暖黄", "#FFD60AFF", "#FFF3B0CC"),
        ("薄荷绿", "#63E6BEFF", "#C3FAE8CC"),
        ("樱花粉", "#FF8FABFF", "#FFD6E0CC"),
        ("天空蓝", "#74C0FCFF", "#D0EBFFCC"),
        ("活力红", "#FF6B6BFF", "#FFC9C9CC"),
    ]

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hex: hex.wrappedValue) ?? .white) },
            set: { hex.wrappedValue = NSColor($0).hexString })
    }

    /// 开机自启交给系统管理，开关直接反映系统里的状态
    private var loginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    loginError = ""
                } catch {
                    loginError = "没设置成功，可以到 系统设置 › 通用 › 登录项 里手动添加"
                }
                launchAtLogin = SMAppService.mainApp.status == .enabled
            })
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("常用").tag(0)
                Text("更多").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
            .padding(.top, 14)

            // 两页都一直留着，换页只是切显示。不然每次切到“更多”都要重建几百个字体的菜单，会卡
            ZStack(alignment: .top) {
                common.opacity(tab == 0 ? 1 : 0).allowsHitTesting(tab == 0)
                more.opacity(tab == 1 ? 1 : 0).allowsHitTesting(tab == 1)
            }
        }
        .frame(width: 440)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: tab) { SettingsWindow.resize(to: Self.height(for: $0)) }
    }

    private var common: some View {
        Form {
            Section("外观") {
                HStack {
                    Text("配色")
                    Spacer()
                    ForEach(presets, id: \.name) { p in
                        Button {
                            textColor = p.main
                            subColor = p.sub
                        } label: {
                            Circle().fill(Color(nsColor: NSColor(hex: p.main) ?? .white))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(.secondary.opacity(0.5), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help(p.name)
                    }
                }
                Slider(value: $fontSize, in: 16...72, step: 1) { Text("字号 \(Int(fontSize))") }
                Toggle("进度变色", isOn: $karaoke)
            }

            Section("显示") {
                Picker("第二行", selection: $secondLine) {
                    Text("翻译，没有则显示下一句").tag(0)
                    Text("仅翻译").tag(1)
                    Text("下一句").tag(2)
                    Text("不显示").tag(3)
                }
                Toggle("菜单栏歌词", isOn: $menuBarLyrics)
            }

            Section {
                Toggle("开机自动启动", isOn: loginBinding)
            } footer: {
                if !loginError.isEmpty { Text(loginError).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    private var more: some View {
        Form {
            Section("字体") {
                Picker("字体", selection: $fontFamily) {
                    Text("系统默认").tag("")
                    ForEach(families, id: \.self) { Text($0).tag($0) }
                }
                Picker("字重", selection: $fontWeight) {
                    Text("常规").tag(0)
                    Text("中等").tag(1)
                    Text("粗体").tag(2)
                }.pickerStyle(.segmented)
                Picker("文字效果", selection: $effect) {
                    Text("阴影").tag(0)
                    Text("描边").tag(1)
                    Text("无").tag(2)
                }.pickerStyle(.segmented)
            }

            Section("自定义颜色") {
                ColorPicker(karaoke ? "已唱部分" : "当前行", selection: color($textColor), supportsOpacity: true)
                if karaoke {
                    ColorPicker("未唱部分", selection: color($unsungColor), supportsOpacity: true)
                }
                ColorPicker("第二行", selection: color($subColor), supportsOpacity: true)
            }

            Section("歌词条") {
                Picker("对齐", selection: $alignment) {
                    Text("靠左").tag(0)
                    Text("居中").tag(1)
                    Text("靠右").tag(2)
                }.pickerStyle(.segmented)
                Slider(value: $width, in: 300...1800, step: 20) { Text("长度 \(Int(width))") }
                Slider(value: $bgOpacity, in: 0...0.8) { Text("锁定时背景") }
                Toggle("换句时淡入淡出", isOn: $fade)
            }

            Section("菜单栏歌词") {
                Slider(value: $menuBarWidth, in: 120...500, step: 10) { Text("最大宽度 \(Int(menuBarWidth))") }
            }
        }
        .formStyle(.grouped)
    }
}

enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "设置"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 440, height: SettingsView.height(for: 0)))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// 两页内容不一样多，换页时窗口跟着变高，顶边不动
    static func resize(to height: CGFloat) {
        guard let w = window else { return }
        var frame = w.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 440, height: height))
        frame.origin = NSPoint(x: w.frame.minX, y: w.frame.maxY - frame.height)
        w.setFrame(frame, display: true)
    }
}
