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
    var lines: [LyricLine]
    var source: String
    /// 这份歌词对应的那个录音有多长。同一首歌有好几个版本，时长是判断是不是同一个版本最可靠的依据
    var duration: Double = 0
    /// 时间有没有和别的来源核对过
    var verified = false
}

// MARK: - LRC 解析

enum LRC {
    private static let tag = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
    private static let credit = try! NSRegularExpression(
        pattern: #"^\s*(作词|作詞|作曲|编曲|編曲|制作|製作|监制|監製|和声|和聲|合声|吉他|贝斯|鼓|键盘|弦乐|录音|錄音|混音|母带|出品|发行|發行|原唱|翻唱|演唱|歌手|词|詞|曲|OP|SP|Producer|Composer|Lyricist|Arranger)[^:：]{0,20}[:：]"#,
        options: [.caseInsensitive])

    /// “作词：xxx”这类制作信息，不算歌词
    static func isCredit(_ text: String) -> Bool {
        credit.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    /// 开头二十秒里“歌手 - 歌名”或“某某：某某”这样的行，基本都是标题和制作信息
    static func isHeader(_ line: LyricLine) -> Bool {
        guard line.time < 20 else { return false }
        if line.text.contains(" - ") { return true }
        let head = line.text.prefix(12)
        return head.contains("：") || head.contains(":")
    }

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

// MARK: - 酷狗 KRC（逐字时间轴）

enum KRC {
    private static let key: [UInt8] = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105]
    private static let lineRe = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
    private static let wordRe = try! NSRegularExpression(pattern: #"<(\d+),(\d+),\d+>([^<]*)"#)

    /// 接口返回的是 base64：去掉 4 字节文件头，异或，再 zlib 解压
    static func decode(_ base64: String) -> [LyricLine]? {
        guard let raw = Data(base64Encoded: base64), raw.count > 8, raw.prefix(4) == Data("krc1".utf8) else {
            return nil
        }
        var bytes = [UInt8](raw.dropFirst(4))
        for i in bytes.indices { bytes[i] ^= key[i % key.count] }
        // NSData 的 zlib 解的是裸 deflate，要跳过 2 字节的 zlib 头
        guard let inflated = try? (Data(bytes.dropFirst(2)) as NSData).decompressed(using: .zlib) else { return nil }
        return parse(String(decoding: inflated as Data, as: UTF8.self))
    }

    static func parse(_ source: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var translations: [String] = []

        for raw in source.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r\u{FEFF}"))
            if line.hasPrefix("[language:") {
                translations = translation(fromTag: String(line.dropFirst(10).dropLast()))
                continue
            }
            let ns = line as NSString
            guard let m = lineRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let start = (Double(ns.substring(with: m.range(at: 1))) ?? 0) / 1000
            let body = ns.substring(with: m.range(at: 3))
            let bodyNS = body as NSString

            var words: [LyricWord] = []
            for w in wordRe.matches(in: body, range: NSRange(location: 0, length: bodyNS.length)) {
                let offset = (Double(bodyNS.substring(with: w.range(at: 1))) ?? 0) / 1000
                let duration = (Double(bodyNS.substring(with: w.range(at: 2))) ?? 0) / 1000
                words.append(LyricWord(start: start + offset, duration: duration, text: bodyNS.substring(with: w.range(at: 3))))
            }
            // 去掉行尾空格，保证居中时不偏
            while let last = words.last, last.text.trimmingCharacters(in: .whitespaces).isEmpty { words.removeLast() }
            if let last = words.indices.last {
                var end = words[last].text
                while end.hasSuffix(" ") { end.removeLast() }
                words[last] = LyricWord(start: words[last].start, duration: words[last].duration, text: end)
            }
            let text = words.isEmpty ? body : words.map(\.text).joined()
            lines.append(LyricLine(time: start, text: text, translation: nil, words: words.isEmpty ? nil : words))
        }

        // 翻译按行号对应，要在过滤制作信息之前配上
        if translations.count == lines.count {
            for i in lines.indices where !translations[i].isEmpty { lines[i].translation = translations[i] }
        }
        return lines.filter { !LRC.isCredit($0.text) && !LRC.isHeader($0) }.sorted { $0.time < $1.time }
    }

    /// [language:] 标签里是 base64 的 JSON，type 为 1 的是翻译
    private static func translation(fromTag tag: String) -> [String] {
        guard let data = Data(base64Encoded: tag),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = obj["content"] as? [[String: Any]],
              let item = content.first(where: { ($0["type"] as? Int) == 1 }),
              let rows = item["lyricContent"] as? [[String]] else { return [] }
        return rows.map { $0.joined().trimmingCharacters(in: .whitespaces) }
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

    static func artistMatches(_ track: TrackInfo, _ artists: [String]) -> Bool {
        let want = norm(track.artist)
        guard !want.isEmpty else { return true }
        return artists.map(norm).contains { !$0.isEmpty && (want.contains($0) || $0.contains(want)) }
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

    /// 手动指定来源时只查那一个
    static func fetch(_ track: TrackInfo, only source: String) async -> LyricsResult? {
        switch source {
        case "kugou": return await kugou(track)
        case "netease": return await netease(track)
        case "lrclib": return await lrclib(track)
        default: return await fetch(track)
        }
    }

    /// 自动选歌词。每份歌词在用之前都要过一遍核对：
    /// 1. 先定一个“参照”：网易云和 LRCLIB 里，录音时长和正在放的这首最接近的那份。
    /// 2. 酷狗有每个字的时间，但文件是用户传的，错的不少。它的时间必须和参照对得上，
    ///    或者整体挪一个固定的值之后对得上，才会用。
    /// 3. 酷狗通不过，就用参照自己（只有每句的时间，但是对的）。
    /// 4. 实在没有东西可以核对，才直接用酷狗，并且在菜单里标明没核对过。
    static func fetch(_ track: TrackInfo) async -> LyricsResult? {
        let cjk = Matcher.hasCJK(track.title + track.artist)
        func gap(_ r: LyricsResult) -> Double { r.duration > 0 ? abs(r.duration - track.duration) : 99 }

        // 中日韩的歌网易云基本都有，而且回得快，先只问它；它没有或者版本对不上再问 LRCLIB。其他歌两边都问
        async let neteaseTask = netease(track)
        var lrclibResult = cjk ? nil : await lrclib(track)
        let neteaseResult = await neteaseTask
        if cjk, neteaseResult.map({ gap($0) >= 4 }) ?? true { lrclibResult = await lrclib(track) }

        let reference = [neteaseResult, lrclibResult].compactMap { $0 }.min { gap($0) < gap($1) }
        func consistent(_ r: LyricsResult) -> Bool {
            guard let reference else { return true }
            return agrees(r.lines, with: reference.lines) && agrees(reference.lines, with: r.lines)
        }

        // 英文歌优先用 LRCLIB 的逐词歌词
        if !cjk, let lrclibResult, lrclibResult.lines.contains(where: { $0.words != nil }), consistent(lrclibResult) {
            return lrclibResult
        }

        let kugouResult = await kugou(track, reference: reference?.lines)
        if var kugouResult, kugouResult.verified {
            // 网易云的翻译是人工的，有的话带上。前提是两边确实是同一个版本
            if let neteaseResult, neteaseResult.lines.contains(where: { $0.translation != nil }),
               agrees(kugouResult.lines, with: neteaseResult.lines) {
                kugouResult.lines = borrowTranslations(for: kugouResult.lines, from: neteaseResult.lines)
                kugouResult.source = "酷狗，翻译来自网易云"
            }
            return kugouResult
        }

        guard let reference else {
            guard var kugouResult else { return nil }
            kugouResult.source = "酷狗，没能和别的来源核对"
            return kugouResult
        }
        // 酷狗和参照对不上。一般信参照；只有参照的版本明显不对、酷狗的时长反而吻合时才信酷狗
        if var kugouResult, gap(reference) >= 4, gap(kugouResult) < 2 {
            kugouResult.source = "酷狗，没能和别的来源核对"
            return kugouResult
        }
        if let lrclibResult, lrclibResult.lines.contains(where: { $0.words != nil }), consistent(lrclibResult) {
            return lrclibResult
        }
        return reference
    }

    /// 两边时间轴略有出入，按开始时间最接近的一行配对
    private static func borrowTranslations(for lines: [LyricLine], from source: [LyricLine]) -> [LyricLine] {
        let translated = source.filter { $0.translation != nil }
        guard !translated.isEmpty else { return lines }
        return lines.map { line in
            var l = line
            l.translation = nil
            if let nearest = translated.min(by: { abs($0.time - line.time) < abs($1.time - line.time) }),
               abs(nearest.time - line.time) < 0.8 {
                l.translation = nearest.translation
            }
            return l
        }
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
            return LyricsResult(lines: lines, source: "LRCLIB", duration: obj["duration"] as? Double ?? 0)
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
            if let lines = lines(from: item) {
                return LyricsResult(lines: lines, source: "LRCLIB", duration: item["duration"] as? Double ?? 0)
            }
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

    // 酷狗：非官方接口，中文歌覆盖好，提供每个字的真实时间
    static func kugou(_ track: TrackInfo, reference: [LyricLine]? = nil) async -> LyricsResult? {
        let headers = ["User-Agent": "Mozilla/5.0"]
        // 酷狗用繁体搜不到，先转成简体；带歌手搜不到再只用歌名试一次
        func simplified(_ s: String) -> String {
            s.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? s
        }
        let title = simplified(Matcher.cleanTitle(track.title))
        let artist = simplified(track.artist)
        var candidates: [[String: Any]] = []
        for keyword in artist.isEmpty ? [title] : ["\(artist) - \(title)", title] {
            guard let u = url("https://lyrics.kugou.com/search", [
                "ver": "1", "man": "yes", "client": "pc", "hash": "", "keyword": keyword,
                "duration": String(Int(track.duration * 1000)),
            ]), let obj = await json(u, headers: headers) as? [String: Any],
                  let found = obj["candidates"] as? [[String: Any]] else { continue }
            candidates = found.filter { Matcher.artistMatches(track, [$0["singer"] as? String ?? ""]) }
            if !candidates.isEmpty { break }
        }
        guard !candidates.isEmpty else { return nil }

        // 同分时按酷狗自己的推荐分排
        let ranked = candidates.compactMap { c -> (Int, Int, String, String, Double)? in
            guard let key = c["accesskey"] as? String else { return nil }
            let id = (c["id"] as? String) ?? (c["id"] as? Int).map(String.init) ?? ""
            // 酷狗上翻唱版本很多，时间轴和原唱对不上，所以歌手必须对得上
            guard Matcher.artistMatches(track, [c["singer"] as? String ?? ""]) else { return nil }
            let duration = (c["duration"] as? Double ?? 0) / 1000
            let s = Matcher.score(
                track: track, name: c["song"] as? String ?? "", artists: [c["singer"] as? String ?? ""],
                duration: duration)
            return s >= 4 && !id.isEmpty ? (s, c["score"] as? Int ?? 0, id, key, duration) : nil
        }.sorted { ($0.0, $0.1) > ($1.0, $1.1) }

        // 酷狗的歌词是用户上传的，同一首歌常有好几份，其中可能混着时间轴整体偏移的。
        // 所以多下载几份互相比对，选和其他版本最一致的那份；网易云的时间轴也算一票。
        let top = Array(ranked.prefix(6))
        let fetched = await withTaskGroup(of: (Int, [LyricLine]?).self) { group -> [[LyricLine]?] in
            for (i, c) in top.enumerated() {
                group.addTask { (i, await download(id: c.2, key: c.3, headers: headers)) }
            }
            var out = [[LyricLine]?](repeating: nil, count: top.count)
            for await (i, lines) in group { out[i] = lines }
            return out
        }
        // 同一份文件常被重复上传好几次，重复的只算一份，不然一份错的传了四遍就成了“多数”
        var seen = Set<String>()
        var valid: [(lines: [LyricLine], duration: Double)] = []
        for (i, lines) in fetched.enumerated() {
            guard let lines else { continue }
            let signature = lines.prefix(12).map { String(Int(($0.time * 10).rounded())) }.joined(separator: ",")
            if seen.insert(signature).inserted { valid.append((lines, top[i].4)) }
        }
        guard !valid.isEmpty else { return nil }

        var verified = false
        if let reference {
            // 参照是另一家的数据，和酷狗的错不会错到一块去。有对得上的版本就只在这些里面选
            let confirmed = valid.filter { agrees($0.lines, with: reference) }
            if !confirmed.isEmpty {
                valid = confirmed
                verified = true
            } else {
                // 一份都对不上：常见的是同一个录音、前面多了或少了一段空白，整体差一个固定的时间。
                // 这种把酷狗的时间整体挪一下就行，每个字的时间还能留着
                let shifted = valid.compactMap { v in aligned(v.lines, to: reference).map { (lines: $0, duration: v.duration) } }
                if !shifted.isEmpty {
                    valid = shifted
                    verified = true
                }
            }
        }

        // 剩下的里面选和别的版本最一致的；没有参照可核对时，时长和正在放的这首吻合的多算一票半
        var best = 0
        var bestSupport = -1.0
        for (i, candidate) in valid.enumerated() {
            var support = Double(valid.enumerated().filter { $0.offset != i && agrees(candidate.lines, with: $0.element.lines) }.count)
            if !verified, abs(candidate.duration - track.duration) < 2 { support += 1.5 }
            if support > bestSupport {
                best = i
                bestSupport = support
            }
        }
        return LyricsResult(lines: valid[best].lines, source: "酷狗", duration: valid[best].duration, verified: verified)
    }

    private static func download(id: String, key: String, headers: [String: String]) async -> [LyricLine]? {
        guard let u = url("https://lyrics.kugou.com/download", [
            "ver": "1", "client": "pc", "id": id, "accesskey": key, "fmt": "krc", "charset": "utf8",
        ]), let obj = await json(u, headers: headers) as? [String: Any],
              let content = obj["content"] as? String,
              let lines = KRC.decode(content), lines.count > 3,
              lines.contains(where: { $0.words != nil }), looksSane(lines) else { return nil }
        return lines
    }

    /// 酷狗的歌词是用户上传的，质量参差：跳过翻唱版本和时间明显标错的
    private static func looksSane(_ lines: [LyricLine]) -> Bool {
        if lines.prefix(5).contains(where: { $0.text.contains("翻唱") }) { return false }
        return !lines.contains { ($0.words ?? []).contains { $0.duration > 12 } }
    }

    /// 按歌词文字把两份歌词的行对起来，看时间是不是整体差一个固定的值。
    /// 是的话返回挪好的歌词；差得忽多忽少（节奏不同的另一个版本）就返回 nil。
    static func aligned(_ lines: [LyricLine], to reference: [LyricLine]) -> [LyricLine]? {
        let refs = reference.map { (Matcher.norm($0.text), $0.time) }.filter { $0.0.count >= 4 }
        // 参照的一行有时等于这边的两行，所以只要求开头一样。副歌会重复，一行可能配上好几处，全都记下来
        var diffs: [Double] = []
        var matched = 0
        for line in lines {
            let text = Matcher.norm(line.text)
            guard text.count >= 4 else { continue }
            let found = refs.filter { $0.0.hasPrefix(text) }.map { $0.1 - line.time }
            if !found.isEmpty { matched += 1 }
            diffs += found
        }
        guard matched >= 6 else { return nil }
        // 真正的偏移是出现最多的那个差值，配错的副歌会散在别处
        var best = 0.0
        var bestCount = 0
        for d in diffs {
            let count = diffs.filter { abs($0 - d) < 0.5 }.count
            if count > bestCount {
                best = d
                bestCount = count
            }
        }
        guard Double(bestCount) >= Double(matched) * 0.6 else { return nil }
        let near = diffs.filter { abs($0 - best) < 0.5 }.sorted()
        let shift = near[near.count / 2]
        guard abs(shift) > 0.3, abs(shift) < 90 else { return nil }

        let moved = lines.map { line in
            LyricLine(
                time: max(0, line.time + shift), text: line.text, translation: line.translation,
                words: line.words?.map { LyricWord(start: max(0, $0.start + shift), duration: $0.duration, text: $0.text) })
        }
        return agrees(moved, with: reference) ? moved : nil
    }

    /// 参照歌词里的大多数行，都能在这份歌词里找到开始时间相近的一行，才算同一个版本
    static func agrees(_ lines: [LyricLine], with reference: [LyricLine]?) -> Bool {
        guard let reference else { return true }
        let sample = reference.filter { !$0.text.isEmpty }.prefix(30)
        guard sample.count >= 5 else { return true }
        let close = sample.filter { ref in lines.contains { abs($0.time - ref.time) < 1.0 } }.count
        return Double(close) / Double(sample.count) >= 0.6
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

        let ranked = songs.compactMap { song -> (Int, Int, Double)? in
            guard let id = song["id"] as? Int else { return nil }
            let artists = (song["ar"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            let duration = (song["dt"] as? Double ?? 0) / 1000
            // 歌手对不上的多半是翻唱或同名的另一首歌，只有时长几乎一样才接受
            if !Matcher.artistMatches(track, artists), abs(duration - track.duration) > 1.5 { return nil }
            let s = Matcher.score(
                track: track, name: song["name"] as? String ?? "", artists: artists, duration: duration)
            return (s, id, duration)
        }.filter { $0.0 >= 4 }.sorted { $0.0 > $1.0 }

        for (_, id, duration) in ranked.prefix(3) {
            guard let u = url("https://music.163.com/api/song/lyric", [
                "id": String(id), "lv": "1", "tv": "1",
            ]), let obj = await json(u, headers: headers) as? [String: Any],
                  let lrc = (obj["lrc"] as? [String: Any])?["lyric"] as? String else { continue }
            var lines = LRC.parse(lrc)
            guard lines.count > 3 else { continue }
            if let t = (obj["tlyric"] as? [String: Any])?["lyric"] as? String {
                lines = LRC.merge(lines, translation: LRC.parse(t))
            }
            return LyricsResult(lines: lines, source: "网易云", duration: duration)
        }
        return nil
    }
}
