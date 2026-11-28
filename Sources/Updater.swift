import Foundation

/// 检查有没有新版本：只问一下 GitHub 最新的版本号，不下载、不自动安装。
enum Updater {
    static let releasesPage = URL(string: "https://github.com/PeterChen1216/FloatingLyrics/releases/latest")!
    private static let api = URL(string: "https://api.github.com/repos/PeterChen1216/FloatingLyrics/releases/latest")!

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    /// 有比现在新的版本就返回版本号，否则返回 nil（包括查询失败）
    static func newerVersion() async -> String? {
        var request = URLRequest(url: api, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("FloatingLyrics", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { return nil }
        let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return isNewer(latest, than: currentVersion) ? latest : nil
    }

    /// 按数字一段一段比，"0.10.0" 比 "0.9.0" 新
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}
