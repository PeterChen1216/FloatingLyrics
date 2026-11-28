import Foundation

struct LyricWord: Sendable {
    let start: Double
    var duration: Double
    let text: String
}

struct LyricLine: Sendable {
    let time: Double
    let text: String
    var translation: String?
    /// 逐词时间轴，只有部分来源提供
    var words: [LyricWord]? = nil

    /// 当前已唱到第几个字符（可带小数）。没有逐词数据时按整行时长匀速估算。
    func progress(at now: Double, nextLineTime: Double?) -> Double {
        let total = Double(text.count)
        if let words, !words.isEmpty {
            var offset = 0.0
            for w in words {
                let n = Double(w.text.count)
                if now < w.start { return offset }
                let d = max(w.duration, 0.05)
                if now < w.start + d { return offset + n * (now - w.start) / d }
                offset += n
            }
            return total
        }
        // 估算这一行唱多久：中日韩文字每字约 0.45 秒，拉丁字母约 0.09 秒，且不超过下一行开始
        var units = 0.0
        for s in text.unicodeScalars {
            if s.value >= 0x2E80 { units += 0.45 } else if s.properties.isAlphabetic { units += 0.09 }
        }
        var duration = max(1.5, units)
        if let nextLineTime, nextLineTime > time { duration = min(duration * 1.6, nextLineTime - time) }
        return total * min(max((now - time) / duration, 0), 1)
    }
}

// MARK: - LRCLIB 逐词歌词文件（固定结构的 YAML）

enum LyricsFile {
    private static func scalar(_ raw: String) -> String {
        if raw.count >= 2, raw.hasPrefix("'"), raw.hasSuffix("'") {
            return String(raw.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\""),
           let data = "[\(raw)]".data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String] {
            return arr[0]
        }
        return raw
    }

    static func parse(_ source: String) -> [LyricLine] {
        struct Draft {
            var start = 0.0
            var end: Double?
            var words: [LyricWord] = []
            var text = ""
        }
        var drafts: [Draft] = []
        var inLines = false
        var inWord = false

        for raw in source.components(separatedBy: "\n") {
            if raw.hasPrefix("lines:") { inLines = true; continue }
            guard inLines else { continue }
            let indent = raw.prefix { $0 == " " }.count
            let body = String(raw.dropFirst(indent))

            if body.hasPrefix("- text:") {
                let value = scalar(String(body.dropFirst(7)).trimmingCharacters(in: .whitespaces))
                if indent == 0 {
                    drafts.append(Draft(text: value))
                    inWord = false
                } else if !drafts.isEmpty {
                    drafts[drafts.count - 1].words.append(LyricWord(start: 0, duration: 0, text: value))
                    inWord = true
                }
            } else if body.hasPrefix("start_ms:"), !drafts.isEmpty {
                let ms = (Double(body.dropFirst(9).trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
                if inWord, indent >= 4, let last = drafts[drafts.count - 1].words.indices.last {
                    let w = drafts[drafts.count - 1].words[last]
                    drafts[drafts.count - 1].words[last] = LyricWord(start: ms, duration: 0, text: w.text)
                } else {
                    drafts[drafts.count - 1].start = ms
                }
            } else if body.hasPrefix("end_ms:"), !drafts.isEmpty, indent <= 2 {
                drafts[drafts.count - 1].end = (Double(body.dropFirst(7).trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
            } else if body.hasPrefix("words:") {
                inWord = false
            }
        }

        var lines: [LyricLine] = []
        for (i, d) in drafts.enumerated() {
            var words = d.words
            let nextStart = i + 1 < drafts.count ? drafts[i + 1].start : nil
            for j in words.indices {
                let end = j + 1 < words.count ? words[j + 1].start : (d.end ?? nextStart ?? words[j].start + 0.5)
                // 最后一个词常被标得很短，给它一个合理的下限
                let floor = j + 1 < words.count ? 0.05 : min(0.6, max(0.05, (nextStart ?? .infinity) - words[j].start))
                words[j].duration = max(end - words[j].start, floor)
            }
            let joined = words.map(\.text).joined()
            let text = words.isEmpty ? d.text : joined
            lines.append(LyricLine(
                time: d.start, text: text, translation: nil, words: words.isEmpty ? nil : words))
        }
        return lines.sorted { $0.time < $1.time }
    }
}

struct TrackInfo: Equatable, Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: Double

    var key: String { "\(title)|\(artist)|\(album)" }
}

struct LyricsResult: Sendable {
    let lines: [LyricLine]
    let source: String
}

// MARK: - LRC 解析

enum LRC {
    private static let tag = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
    private static let credit = try! NSRegularExpression(
        pattern: #"^\s*(作词|作曲|编曲|制作|监制|和声|合声|吉他|贝斯|鼓|键盘|弦乐|录音|混音|母带|出品|发行|词|曲|OP|SP|Producer|Composer|Lyricist|Arranger)[^:：]{0,20}[:：]"#,
        options: [.caseInsensitive])

    static func parse(_ source: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in source.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = tag.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            var end = 0
            var times: [Double] = []
            for m in matches {
                // 只接受行首连续的时间标签
                let gap = ns.substring(with: NSRange(location: end, length: m.range.location - end))
                guard gap.trimmingCharacters(in: .whitespaces).isEmpty else { break }
                let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let sec = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    frac = Double("0." + ns.substring(with: m.range(at: 3))) ?? 0
                }
                times.append(min * 60 + sec + frac)
                end = NSMaxRange(m.range)
            }
            guard !times.isEmpty else { continue }
            let text = ns.substring(from: end).trimmingCharacters(in: .whitespaces)
            if credit.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
                continue
            }
            for t in times { out.append(LyricLine(time: t, text: text, translation: nil)) }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// 把翻译歌词按时间戳合并进原文
    static func merge(_ lines: [LyricLine], translation: [LyricLine]) -> [LyricLine] {
        var map: [Int: String] = [:]
        for t in translation where !t.text.isEmpty { map[Int((t.time * 100).rounded())] = t.text }
        guard !map.isEmpty else { return lines }
        return lines.map { line in
            var l = line
            l.translation = map[Int((line.time * 100).rounded())]
            return l
        }
    }
}

// MARK: - 匹配

enum Matcher {
    private static let bracket = try! NSRegularExpression(pattern: #"\s*[\(\[（【].*?[\)\]）】]"#)

    /// 去掉 (feat. xxx)、[Remastered] 之类的后缀
    static func cleanTitle(_ s: String) -> String {
        let ns = s as NSString
        let stripped = bracket.stringByReplacingMatches(
            in: s, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        let t = stripped.components(separatedBy: " - ").first ?? stripped
        let r = t.trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? s : r
    }

    /// 小写、繁转简、去空白和标点，用于比较
    static func norm(_ s: String) -> String {
        let simplified = s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s
        return simplified.lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }

    static func hasCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains {
            (0x4E00...0x9FFF).contains($0.value) || (0x3040...0x30FF).contains($0.value)
                || (0xAC00...0xD7AF).contains($0.value)
        }
    }

    static func score(track: TrackInfo, name: String, artists: [String], duration: Double) -> Int {
        var s = 0
        let want = norm(cleanTitle(track.title))
        let got = norm(cleanTitle(name))
        if !want.isEmpty && want == got { s += 3 }
        else if !want.isEmpty && !got.isEmpty && (got.contains(want) || want.contains(got)) { s += 1 }

        let trackArtist = norm(track.artist)
        if artists.map(norm).contains(where: {
            !$0.isEmpty && (trackArtist.contains($0) || $0.contains(trackArtist))
        }) { s += 3 }

        if track.duration > 0 && duration > 0 {
            let d = abs(track.duration - duration)
            if d < 2 { s += 3 } else if d < 5 { s += 2 } else if d < 10 { s += 1 } else if d > 15 { s -= 3 }
        }
        return s
    }
}

// MARK: - 歌词源

enum LyricsFetcher {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()

    static func fetch(_ track: TrackInfo) async -> LyricsResult? {
        let cjk = Matcher.hasCJK(track.title + track.artist)
        let order: [(TrackInfo) async -> LyricsResult?] = cjk ? [netease, lrclib] : [lrclib, netease]
        for provider in order {
            if let r = await provider(track), !r.lines.isEmpty { return r }
        }
        return nil
    }

    private static func json(_ url: URL, headers: [String: String]) async -> Any? {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private static func url(_ base: String, _ query: [String: String]) -> URL? {
        var c = URLComponents(string: base)
        c?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c?.url
    }

    // LRCLIB：开放接口，英文歌覆盖好
    static func lrclib(_ track: TrackInfo) async -> LyricsResult? {
        let headers = ["User-Agent": "FloatingLyrics/0.1"]
        if let u = url("https://lrclib.net/api/get", [
            "track_name": track.title, "artist_name": track.artist,
            "album_name": track.album, "duration": String(Int(track.duration.rounded())),
        ]), let obj = await json(u, headers: headers) as? [String: Any],
           let lines = lines(from: obj) {
            return LyricsResult(lines: lines, source: "LRCLIB")
        }

        guard let u = url("https://lrclib.net/api/search", [
            "track_name": Matcher.cleanTitle(track.title), "artist_name": track.artist,
        ]), let list = await json(u, headers: headers) as? [[String: Any]] else { return nil }

        // 同分时优先带逐词时间轴的版本
        let ranked = list.compactMap { item -> (Int, Int, [String: Any])? in
            guard item["syncedLyrics"] is String || item["lyricsfile"] is String else { return nil }
            let s = Matcher.score(
                track: track, name: item["trackName"] as? String ?? "",
                artists: [item["artistName"] as? String ?? ""],
                duration: item["duration"] as? Double ?? 0)
            guard s >= 4 else { return nil }
            return (s, (item["hasWordSync"] as? Bool ?? false) ? 1 : 0, item)
        }.sorted { ($0.0, $0.1) > ($1.0, $1.1) }

        for (_, _, item) in ranked.prefix(3) {
            if let lines = lines(from: item) { return LyricsResult(lines: lines, source: "LRCLIB") }
        }
        return nil
    }

    /// 优先用逐词歌词文件，没有再退回普通 LRC
    private static func lines(from item: [String: Any]) -> [LyricLine]? {
        if let file = item["lyricsfile"] as? String {
            let lines = LyricsFile.parse(file)
            if lines.count > 3, lines.contains(where: { $0.words != nil }) { return lines }
        }
        if let synced = item["syncedLyrics"] as? String {
            let lines = LRC.parse(synced)
            if !lines.isEmpty { return lines }
        }
        return nil
    }

    // 网易云：非官方接口，中文歌覆盖好，带翻译
    static func netease(_ track: TrackInfo) async -> LyricsResult? {
        let headers = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15",
            "Referer": "https://music.163.com/",
        ]
        let keyword = Matcher.cleanTitle(track.title) + " " + track.artist
        guard let u = url("https://music.163.com/api/cloudsearch/pc", [
            "s": keyword, "type": "1", "limit": "20",
        ]), let obj = await json(u, headers: headers) as? [String: Any],
              let result = obj["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return nil }

        let ranked = songs.compactMap { song -> (Int, Int)? in
            guard let id = song["id"] as? Int else { return nil }
            let artists = (song["ar"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let s = Matcher.score(
                track: track, name: song["name"] as? String ?? "", artists: artists,
                duration: (song["dt"] as? Double ?? 0) / 1000)
            return (s, id)
        }.filter { $0.0 >= 4 }.sorted { $0.0 > $1.0 }

        for (_, id) in ranked.prefix(3) {
            guard let u = url("https://music.163.com/api/song/lyric", [
                "id": String(id), "lv": "1", "tv": "1",
            ]), let obj = await json(u, headers: headers) as? [String: Any],
                  let lrc = (obj["lrc"] as? [String: Any])?["lyric"] as? String else { continue }
            var lines = LRC.parse(lrc)
            guard lines.count > 3 else { continue }
            if let t = (obj["tlyric"] as? [String: Any])?["lyric"] as? String {
                lines = LRC.merge(lines, translation: LRC.parse(t))
            }
            return LyricsResult(lines: lines, source: "网易云")
        }
        return nil
    }
}
