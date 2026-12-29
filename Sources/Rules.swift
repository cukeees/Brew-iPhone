import Foundation

// (1.2) The parts without a screen: playlists that fill themselves by rules, reading a playlist from a file, and lyrics in our letters.

/// One rule of a smart playlist.
struct SmartRule:Codable,Equatable,Identifiable {
    enum Kind:String,Codable,CaseIterable { case artist,title,album,genre,since,until,played,rarely,lately,away,fresh,liked,unliked,lyrics
        var words:Bool { [.artist,.title,.album,.genre].contains(self) }
        var number:Bool { [.since,.until,.played,.rarely,.lately,.away,.fresh].contains(self) }
        /// what the number starts with
        var usual:Int { switch self { case .since: return 2020; case .until: return 2010; case .played: return 5; case .rarely: return 1; case .lately: return 7; default: return 30 } }
    }
    var id = UUID()
    var kind = Kind.artist
    var text = ""
    var n = 0
}
struct SmartList:Codable,Equatable,Identifiable {
    enum Order:String,Codable,CaseIterable { case newest,most,least,recent,title,random }
    var id = UUID()
    var name = ""
    var every = true          // every rule must fit, or one is enough
    var rules = [SmartRule()]
    var order = Order.newest
    var most = 100
    /// what a song is asked about. Times in ms, like everywhere in Brew
    struct Facts { var plays = 0; var last = 0.0; var liked = false }
    /// rules that say something (an empty word fits nothing and is left out)
    var said:[SmartRule] { rules.filter { !$0.kind.words || !Song.key($0.text).isEmpty } }
    func fits(_ s:Song,_ f:Facts,now:Double) -> Bool {
        let list = said; if list.isEmpty { return false }
        func ok(_ r:SmartRule) -> Bool {
            let days = Double(r.n) * 86_400_000
            func has(_ v:String?) -> Bool { let k = Song.key(v ?? ""); return r.text.split(separator:",").contains { let q = Song.key(String($0)); return !q.isEmpty && k.contains(q) } }
            switch r.kind {
            case .artist: return has(s.artist); case .title: return has(s.title); case .album: return has(s.m.album); case .genre: return has(s.m.genre)
            case .since: return (Int((s.m.year ?? "").prefix(4)) ?? 0) >= r.n && !(s.m.year ?? "").isEmpty
            case .until: let y = Int((s.m.year ?? "").prefix(4)) ?? 0; return y > 0 && y <= r.n
            case .played: return f.plays >= r.n; case .rarely: return f.plays <= r.n
            case .lately: return f.last > now - days; case .away: return f.last <= now - days
            case .fresh: return (s.addedAt ?? 0) > now - days
            case .liked: return f.liked; case .unliked: return !f.liked; case .lyrics: return s.hasLyrics == true
            }
        }
        return every ? list.allSatisfy(ok) : list.contains(where:ok)
    }
    func fill(_ songs:[Song],now:Double,facts:(Song) -> Facts) -> [Song] {
        var got = songs.map { ($0,facts($0)) }.filter { fits($0.0,$0.1,now:now) }
        switch order {
        case .newest: got.sort { ($0.0.addedAt ?? 0) > ($1.0.addedAt ?? 0) }
        case .most: got.sort { ($0.1.plays,$0.1.last) > ($1.1.plays,$1.1.last) }
        case .least: got.sort { ($0.1.plays,$0.1.last) < ($1.1.plays,$1.1.last) }
        case .recent: got.sort { $0.1.last > $1.1.last }
        case .title: got.sort { $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending }
        case .random: // another order every day, the same all day long
            let day = UInt64(max(0,now / 86_400_000)), seed = { (s:Song) -> UInt64 in s.id.utf8.reduce(14_695_981_039_346_656_037 ^ day) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
            got = got.map { (seed($0.0),$0) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return Array(got.map(\.0).prefix(most <= 0 ? got.count : most))
    }
}

/// A playlist somebody wrote down: M3U, a CSV (like the ones made from Spotify), or just lines "Artist - Title".
enum ListText {
    struct Row:Equatable { var title:String; var artist:String }
    static func parse(_ raw:String) -> [Row] {
        let text = raw.replacingOccurrences(of:"\u{FEFF}",with:"").replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        let lines = text.components(separatedBy:"\n").map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return [] }
        if let t = table(text,first) { return t }
        let audio = ["mp3","m4a","flac","wav","ogg","opus","aac","aiff","aif","wma"]
        func isFile(_ l:String) -> Bool { audio.contains((l as NSString).pathExtension.lowercased()) }
        var out = [Row](), said:Row?
        for l in lines {
            if l.uppercased().hasPrefix("#EXTINF") { said = l.firstIndex(of:",").map { pair(String(l[l.index(after:$0)...])) }; continue }
            if l.hasPrefix("#") { continue }
            if let s = said { said = nil; if !s.title.isEmpty { out.append(s); continue } }
            if isFile(l) {
                let name = l.replacingOccurrences(of:"\\",with:"/").components(separatedBy:"/").last ?? l
                out.append(pair((((name.removingPercentEncoding ?? name)) as NSString).deletingPathExtension))
            } else if !l.contains("://") { out.append(pair(l)) }
        }
        return Array(out.filter { !$0.title.isEmpty }.prefix(5000))
    }
    /// "03. Artist - Title"
    static func pair(_ l:String) -> Row {
        let s = l.replacingOccurrences(of:#"^\s*\d{1,3}\s*[\.\)\-–]\s+"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespaces)
        for d in [" - "," – "," — ","\t"] { if let r = s.range(of:d) { return Row(title:s[r.upperBound...].trimmingCharacters(in:.whitespaces),artist:s[..<r.lowerBound].trimmingCharacters(in:.whitespaces)) } }
        return Row(title:s,artist:"")
    }
    private static func table(_ text:String,_ first:String) -> [Row]? {
        guard let sep = [",",";","\t"].max(by:{ first.components(separatedBy:$0).count < first.components(separatedBy:$1).count }), first.contains(sep), let mark = sep.first else { return nil }
        let rows = cells(text,mark); guard let head = rows.first?.map({ Song.key($0) }) else { return nil }
        guard let t = head.firstIndex(where:{ ["trackname","title","song","name","track","songname","titel"].contains($0) }) else { return nil }
        let a = head.firstIndex { ["artistnames","artistname","artist","artists","trackartist","kunstler","interpret"].contains($0) }
        return Array(rows.dropFirst().compactMap { r -> Row? in
            guard r.indices.contains(t), !r[t].trimmingCharacters(in:.whitespaces).isEmpty else { return nil }
            return Row(title:r[t].trimmingCharacters(in:.whitespaces),artist:a.flatMap { r.indices.contains($0) ? r[$0].trimmingCharacters(in:.whitespaces) : nil } ?? "")
        }.prefix(5000))
    }
    private static func cells(_ text:String,_ sep:Character) -> [[String]] {
        var rows = [[String]](), row = [String](), cell = "", quoted = false
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i], next = text.index(after:i)
            if quoted {
                if c == "\"" { if next < text.endIndex, text[next] == "\"" { cell.append("\""); i = text.index(after:next); continue }; quoted = false } else { cell.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == sep { row.append(cell); cell = "" }
            else if c == "\n" { row.append(cell); rows.append(row); row = []; cell = "" }
            else { cell.append(c) }
            i = next
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows.filter { $0.contains { !$0.isEmpty } }
    }
    /// which of your songs are meant, in the order of the list, and what you don't have
    static func match(_ rows:[Row],_ songs:[Song]) -> (ids:[String],missing:[Row]) {
        var full = [String:String](), base = [String:String](), byTitle = [String:[String]]()
        for s in songs {
            let t = Song.key(s.title), b = Song.key(Song.baseTitle(s.title))
            for a in Set(Song.all(s.artist).map(Song.key) + [Song.key(s.artist)]) { if full[a + "|" + t] == nil { full[a + "|" + t] = s.id }; if base[a + "|" + b] == nil { base[a + "|" + b] = s.id } }
            byTitle[t,default:[]].append(s.id)
        }
        var ids = [String](), seen = Set<String>(), missing = [Row]()
        func look(_ title:String,_ artist:String) -> String? {
            let t = Song.key(title), b = Song.key(Song.baseTitle(title.replacingOccurrences(of:#"\s+-\s+.*$"#,with:"",options:.regularExpression)))
            let who = Song.all(artist).map(Song.key) + [Song.key(artist)]
            for a in who { if let id = full[a + "|" + t] { return id } }
            for a in who { if let id = base[a + "|" + b] { return id } }
            return nil
        }
        for r in rows {
            var id = r.artist.isEmpty ? nil : look(r.title,r.artist) ?? look(r.artist,r.title)   // some write "Title - Artist"
            if id == nil && r.artist.isEmpty, let one = byTitle[Song.key(r.title)], one.count == 1 { id = one[0] }
            if let id { if seen.insert(id).inserted { ids.append(id) } } else { missing.append(r) }
        }
        return (ids,missing)
    }
}

/// Japanese, Korean, Chinese, Russian, Greek and other lyrics in our letters, made on the iPhone.
enum OurLetters {
    static func foreign(_ s:String) -> Bool { s.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x024F && !(0x1E00...0x1EFF).contains($0.value) && !(0xFF21...0xFF5A).contains($0.value) && !(0x02B0...0x036F).contains($0.value) } }
    static func needed(_ lines:[String]) -> Bool { lines.filter(foreign).count * 4 >= max(1,lines.filter { $0.contains(where:\.isLetter) }.count) }
    static func make(_ lines:[String]) -> [Int:String] {
        let japanese = lines.contains { $0.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) } }
        var out = [Int:String](), done = [String:String]()
        for (i,l) in lines.enumerated() where foreign(l) {
            if let d = done[l] { out[i] = d; continue }
            let t = (japanese ? japaneseText(l) : l.applyingTransform(.toLatin,reverse:false) ?? "").replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
            if !t.isEmpty && t != l { done[l] = t; out[i] = t }
        }
        return out
    }
    private static func japaneseText(_ s:String) -> String {
        let n = s as NSString, cf = s as CFString
        guard let k = CFStringTokenizerCreate(kCFAllocatorDefault,cf,CFRangeMake(0,n.length),kCFStringTokenizerUnitWordBoundary,Locale(identifier:"ja") as CFLocale) else { return "" }
        var words = [String]()
        while !CFStringTokenizerAdvanceToNextToken(k).isEmpty {
            let r = CFStringTokenizerGetCurrentTokenRange(k), own = n.substring(with:NSRange(location:r.location,length:r.length))
            if own.trimmingCharacters(in:.whitespaces).isEmpty { continue }
            let latin = foreign(own) ? CFStringTokenizerCopyCurrentTokenAttribute(k,kCFStringTokenizerAttributeLatinTranscription) as? String ?? own.applyingTransform(.toLatin,reverse:false) ?? own : own
            if own.contains(where:{ $0.isLetter || $0.isNumber }) || words.isEmpty { words.append(latin) } else { words[words.count - 1] += latin }
        }
        return words.joined(separator:" ")
    }
}
