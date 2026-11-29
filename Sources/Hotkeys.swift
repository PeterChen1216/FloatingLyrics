import AppKit
import Carbon.HIToolbox

/// 一组按键：键码 + 修饰键（Carbon 的表示法）+ 显示用的文字
struct Shortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    init(keyCode: Int, modifiers: Int, label: String) {
        self.keyCode = UInt32(keyCode)
        self.modifiers = UInt32(modifiers)
        self.label = label
    }

    /// 存进设置里的格式："键码,修饰键,文字"
    init?(stored: String) {
        let parts = stored.split(separator: ",", maxSplits: 2).map(String.init)
        guard parts.count == 3, let code = UInt32(parts[0]), let mods = UInt32(parts[1]) else { return nil }
        keyCode = code
        modifiers = mods
        label = parts[2]
    }

    var stored: String { "\(keyCode),\(modifiers),\(label)" }

    /// 从一次按键事件生成；没按 ⌘ ⌃ ⌥ 中任何一个的不算，免得把普通打字抢走
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods = 0
        var symbols = ""
        if flags.contains(.control) { mods |= controlKey; symbols += "⌃" }
        if flags.contains(.option) { mods |= optionKey; symbols += "⌥" }
        if flags.contains(.shift) { mods |= shiftKey; symbols += "⇧" }
        if flags.contains(.command) { mods |= cmdKey; symbols += "⌘" }
        guard mods & (controlKey | optionKey | cmdKey) != 0 else { return nil }

        let special: [Int: String] = [
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        let code = Int(event.keyCode)
        let key = special[code] ?? (event.charactersIgnoringModifiers ?? "").uppercased()
        guard !key.isEmpty, !key.contains(",") else { return nil }
        self.init(keyCode: code, modifiers: mods, label: symbols + key)
    }
}

enum HotkeyAction: Int, CaseIterable, Identifiable {
    case toggleVisible = 1, toggleLocked, earlier, later

    var id: Int { rawValue }
    var key: String { "hotkey.\(rawValue)" }

    var title: String {
        switch self {
        case .toggleVisible: return "显示 / 隐藏悬浮歌词"
        case .toggleLocked: return "锁定 / 解锁"
        case .earlier: return "歌词提前 0.1 秒"
        case .later: return "歌词延后 0.1 秒"
        }
    }

    /// 默认都要同时按 ⌃⌥⌘ 三个键，尽量不和别的软件撞
    var defaultShortcut: Shortcut {
        let mods = controlKey | optionKey | cmdKey
        switch self {
        case .toggleVisible: return Shortcut(keyCode: kVK_ANSI_H, modifiers: mods, label: "⌃⌥⌘H")
        case .toggleLocked: return Shortcut(keyCode: kVK_ANSI_L, modifiers: mods, label: "⌃⌥⌘L")
        case .earlier: return Shortcut(keyCode: kVK_ANSI_LeftBracket, modifiers: mods, label: "⌃⌥⌘[")
        case .later: return Shortcut(keyCode: kVK_ANSI_RightBracket, modifiers: mods, label: "⌃⌥⌘]")
        }
    }

    /// 没存过用默认的；存的是空字符串表示用户清掉了
    var shortcut: Shortcut? {
        guard let stored = UserDefaults.standard.string(forKey: key) else { return defaultShortcut }
        return Shortcut(stored: stored)
    }

    func save(_ shortcut: Shortcut?) {
        UserDefaults.standard.set(shortcut?.stored ?? "", forKey: key)
    }
}

/// 全局快捷键。用系统的 RegisterEventHotKey，不需要“辅助功能”权限。
final class HotkeyCenter: ObservableObject {
    static let shared = HotkeyCenter()

    /// 注册不上的快捷键和原因，设置窗口里会显示出来
    @Published private(set) var problems: [HotkeyAction: String] = [:]
    var handler: ((HotkeyAction) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var installed = false

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = HotkeyAction(rawValue: Int(id.id)) {
                DispatchQueue.main.async { HotkeyCenter.shared.handler?(action) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// 系统自己在用的快捷键（聚焦搜索、截屏、调度中心这些），只算开着的
    private static func systemShortcuts() -> Set<UInt64> {
        var result = Set<UInt64>()
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let list = unmanaged?.takeRetainedValue() as? [[String: Any]] else {
            return result
        }
        for item in list {
            guard (item[kHISymbolicHotKeyEnabled as String] as? Bool) == true,
                  let code = item[kHISymbolicHotKeyCode as String] as? Int,
                  let mods = item[kHISymbolicHotKeyModifiers as String] as? Int else { continue }
            result.insert(UInt64(code) << 32 | UInt64(mods))
        }
        return result
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }

    /// 按当前设置重新注册一遍，顺便检查冲突
    func reload() {
        unregisterAll()
        var found: [HotkeyAction: String] = [:]
        defer { problems = found }
        guard UserDefaults.standard.bool(forKey: "hotkeys") else { return }
        installHandler()

        let system = Self.systemShortcuts()
        var used: [UInt64: HotkeyAction] = [:]
        for action in HotkeyAction.allCases {
            guard let s = action.shortcut else { continue }
            let combo = UInt64(s.keyCode) << 32 | UInt64(s.modifiers)
            if system.contains(combo) {
                found[action] = "系统已经在用这组按键"
                continue
            }
            if let other = used[combo] {
                found[action] = "和“\(other.title)”重复了"
                continue
            }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x464C_5943), id: UInt32(action.rawValue))
            let status = RegisterEventHotKey(s.keyCode, s.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                used[combo] = action
            } else {
                found[action] = "已经被别的程序占用"
            }
        }
    }
}
