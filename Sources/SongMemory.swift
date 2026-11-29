import Foundation

/// 每首歌单独记住的调整：歌词时间偏移、手动选的歌词来源。
/// 存在一个小的 JSON 文件里，下次放到同一首歌自动套用。只在主线程上用。
///
///   ~/Library/Application Support/FloatingLyrics/songs.json
///   { "歌名|歌手|专辑": { "offset": 0.35, "source": "netease" } }
enum SongMemory {
    struct Entry: Codable {
        var offset: Double?
        var source: String?
    }

    static let file: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("FloatingLyrics/songs.json")
    }()

    private static var entries: [String: Entry] = {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }()

    static func offset(for key: String) -> Double { entries[key]?.offset ?? 0 }
    static func source(for key: String) -> String? { entries[key]?.source }

    static func setOffset(_ offset: Double, for key: String) {
        update(key) { $0.offset = abs(offset) < 0.005 ? nil : offset }
    }

    static func setSource(_ source: String?, for key: String) {
        update(key) { $0.source = source }
    }

    private static func update(_ key: String, _ change: (inout Entry) -> Void) {
        var entry = entries[key] ?? Entry()
        change(&entry)
        // 什么都没调的歌不留记录，文件里只有真正改过的
        entries[key] = entry.offset == nil && entry.source == nil ? nil : entry
        save()
    }

    private static func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
