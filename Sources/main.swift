import AppKit

let args = CommandLine.arguments

// 调试用：FloatingLyrics --fetch <歌名> <歌手> [时长秒]，只测试歌词搜索
if args.count >= 4, args[1] == "--fetch" {
    let track = TrackInfo(
        title: args[2], artist: args[3], album: "", duration: args.count > 4 ? Double(args[4]) ?? 0 : 0)
    Task {
        if let r = await LyricsFetcher.fetch(track) {
            print("来源：\(r.source)，共 \(r.lines.count) 行")
            for l in r.lines.prefix(8) {
                print(String(format: "[%06.2f] %@%@", l.time, l.text, l.translation.map { "  /  \($0)" } ?? ""))
                if let w = l.words {
                    print("         " + w.map { String(format: "%@@%.2f+%.2f", $0.text, $0.start, $0.duration) }.joined(separator: " "))
                }
            }
        } else {
            print("未找到歌词")
        }
        exit(0)
    }
    RunLoop.main.run()
}

// 生成 README 效果图：FloatingLyrics --snapshot <目录>
if args.count >= 3, args[1] == "--snapshot" {
    Snapshot.run(dir: args[2])
    exit(0)
}

// 生成应用图标：FloatingLyrics --icon <目录>
if args.count >= 3, args[1] == "--icon" {
    Snapshot.icon(dir: args[2])
    exit(0)
}

// 后台守候：FloatingLyrics --watch，由系统在登录时启动，“音乐”一打开就把本程序叫起来。
// 这里故意不创建 NSApplication，所以它不算一个“应用”，没有图标也不占菜单栏。
if args.count >= 2, args[1] == "--watch" {
    let me = Bundle.main.bundleIdentifier ?? "local.floatinglyrics"
    let openIfNeeded = {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: me).isEmpty else { return }
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
    }
    NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
    ) { note in
        let launched = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if launched?.bundleIdentifier == "com.apple.Music" { openIfNeeded() }
    }
    // 登录时“音乐”可能比它先起来
    if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty { openIfNeeded() }
    RunLoop.main.run()
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
