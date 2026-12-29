import Foundation

enum BrewSeason {
    case christmas, winter, love, spring, summer, autumn, halloween, birthday
    init(_ date:Date) {
        let parts = Calendar(identifier:.gregorian).dateComponents([.month,.day],from:date)
        switch (parts.month ?? 0, parts.day ?? 0) {
        case (11,16): self = .birthday
        case (12,1...26): self = .christmas
        case (2,1...14): self = .love
        case (12,_),(1,_),(2,_): self = .winter
        case (3...5,_): self = .spring
        case (6...8,_): self = .summer
        case (10,_): self = .halloween
        default: self = .autumn
        }
    }
    var particle:String? {
        switch self {
        case .christmas,.winter: return "snowflake"
        case .love: return "heart.fill"
        case .spring: return "camera.macro"
        case .summer: return nil
        default: return "leaf.fill"
        }
    }
}
struct ChartLog:Decodable {
    let id:String
    let rows:[Entry]
    struct Entry:Decodable {
        let key:String
        let total:Int      // every play ever counted (older plays have no time stamp)
        let times:[Double]
        init(from decoder:Decoder) throws {
            var c = try decoder.unkeyedContainer()
            key = try c.decode(String.self)
            total = try c.decode(Int.self)
            times = try c.decode([Double].self)
        }
    }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:Keys.self)
        id = String(try c.decode(Int.self,forKey:.id))
        rows = try c.decode([Entry].self,forKey:.rows)
    }
    enum Keys:String,CodingKey { case id,rows }
}

struct RecapArtist {
    let name:String
    let plays:Int
    let song:Song?
}
struct RecapData {
    let title:String
    var songs = [Song]()
    var counts = [String:Int]()
    var artist = ""
    var total = 0
    var seconds = 0.0
    var peak = ""
    var days = 0
    var artists = [RecapArtist]()
    var mood = ""          // morning, afternoon, evening or night: when most of the plays happened
    var moodShare = 0      // percent of the plays in that part of the day
    var buckets = [Int]()  // plays per month (a year) or per day (a month)
    static func timeText(_ seconds:Double) -> String {
        let minutes = Int(max(0,min(seconds/60,1e9)))
        if minutes >= 120 { return Int((Double(minutes)/60).rounded()).formatted() + " hours" }
        return minutes.formatted() + (minutes == 1 ? " minute" : " minutes")
    }
    static func block(_ hour:Int) -> String {
        switch hour {
        case 5...11: return "morning"
        case 12...16: return "afternoon"
        case 17...21: return "evening"
        default: return "night"
        }
    }
    static func read(_ id:Int, year:Int, month:Int?, lookup:[String:Song]) async throws -> Self {
        let data = try await API.call("/api/charts/"+String(id))
        return try calculate(data,id:id,year:year,month:month,lookup:lookup)
    }
    static func calculate(_ data:Data,id:Int,year:Int,month:Int?,lookup:[String:Song]) throws -> Self {
        let log = try JSONDecoder().decode(ChartLog.self,from:data)
        guard log.id == String(id) else { throw URLError(.badServerResponse) }
        let cal = Calendar(identifier:.gregorian)
        guard let start = cal.date(from:DateComponents(year:year,month:month ?? 1,day:1)),
              let end = cal.date(byAdding:month == nil ? .year : .month,value:1,to:start) else { throw URLError(.badURL) }
        let label = month == nil ? String(year) : start.formatted(.dateTime.month(.wide).year())
        var result = Self(title:label)
        let slots = month == nil ? 12 : (cal.range(of:.day,in:.month,for:start)?.count ?? 31)
        result.buckets = Array(repeating:0,count:slots)
        var artists = [String:Int](), hours = [Int:Int]()
        var dates = Set<Date>()
        for row in log.rows {
            try Task.checkCancellation()
            guard let song = lookup[row.key] else { continue }
            var n = 0
            for stamp in row.times {
                let date = Date(timeIntervalSince1970:stamp/1000)
                guard date >= start && date < end else { continue }
                hours[cal.component(.hour,from:date),default:0] += 1
                dates.insert(cal.startOfDay(for:date))
                let slot = (month == nil ? cal.component(.month,from:date) : cal.component(.day,from:date)) - 1
                if result.buckets.indices.contains(slot) { result.buckets[slot] += 1 }
                n += 1
            }
            guard n > 0 else { continue }
            result.counts[row.key] = n
            result.songs.append(song)
            result.total += n
            result.seconds += Double(n) * max(0,song.m.duration ?? 0)
            artists[song.leadArtist,default:0] += n
        }
        result.days = dates.count
        result.artist = artists.keys.sorted().max { artists[$0,default:0] < artists[$1,default:0] } ?? ""
        let hour = hours.keys.sorted().max { hours[$0,default:0] < hours[$1,default:0] } ?? 0
        result.peak = String(format:"%02d:00",hour)
        let scores = result.counts
        result.songs.sort { a,b in
            let x = scores[a.id,default:0], y = scores[b.id,default:0]
            return x == y ? a.title < b.title : x > y
        }
        let ranked = result.songs
        let leaders = artists.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.prefix(5)
        result.artists = leaders.map { pair in
            RecapArtist(name:pair.key,plays:pair.value,song:ranked.first { $0.leadArtist == pair.key })
        }
        var blocks = [String:Int]()
        for (h,n) in hours { blocks[block(h),default:0] += n }
        if result.total > 0, let best = blocks.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }) {
            result.mood = best.key
            result.moodShare = Int((Double(best.value) / Double(result.total) * 100).rounded())
        }
        return result
    }
}


// Charts (0.9), like Charts on desktop Brew: top 10 songs, artists and albums for a time range.
enum ChartRange:String,CaseIterable,Identifiable {
    case week = "7", month = "30", year, all
    var id:String { rawValue }
    var label:String {
        switch self {
        case .week: return "Last 7 days"
        case .month: return "Last 30 days"
        case .year: return "This year"
        case .all: return "All time"
        }
    }
    func since(_ now:Date) -> Double {
        let cal = Calendar(identifier:.gregorian)
        switch self {
        case .week: return (now.timeIntervalSince1970 - 7*86400) * 1000
        case .month: return (now.timeIntervalSince1970 - 30*86400) * 1000
        case .year: return (cal.date(from:cal.dateComponents([.year],from:now))?.timeIntervalSince1970 ?? 0) * 1000
        case .all: return 0
        }
    }
}
struct ChartSong:Identifiable { let id:String; let song:Song; let plays:Int; let versions:Int }
struct ChartGroup:Identifiable { let id:String; let name:String; let detail:String; let plays:Int; let face:Song? }
struct ChartsData {
    var plays = 0
    var seconds = 0.0
    var unique = 0
    var songs = [ChartSong]()
    var artists = [ChartGroup]()
    var albums = [ChartGroup]()
    static func albumKey(_ song:Song) -> String? {
        guard let album = song.m.album?.trimmingCharacters(in:.whitespaces), !album.isEmpty else { return nil }
        return (album + "|" + song.leadArtist).folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
    }
    // versionKey: which songs count as one (versions grouped), nil = every file on its own.
    // main: which version represents a group (the one picked as main, else the most played).
    static func make(_ log:ChartLog, range:ChartRange, now:Date = Date(), lookup:[String:Song],
                     versionKey:((Song) -> String)?, main:(String,[Song],[String:Int]) -> Song) -> Self {
        let since = range.since(now)
        var result = Self()
        var counts = [String:Int](), order = [String](), members = [String:[Song]]()
        var artists = [String:(name:String,plays:Int,face:Song?)](), albums = [String:(name:String,artist:String,plays:Int,face:Song?)]()
        for row in log.rows {
            guard let song = lookup[row.key] else { continue }
            let n = range == .all ? max(row.total,row.times.count) : row.times.filter { $0 >= since }.count
            guard n > 0 else { continue }
            counts[song.id] = n
            result.plays += n
            result.seconds += Double(n) * max(0,song.m.duration ?? 0)
            let k = versionKey?(song) ?? song.id
            if members[k] == nil { order.append(k) }
            members[k,default:[]].append(song)
            let lead = song.mainArtist
            if lead != "Unknown artist" {
                let ak = Song.key(lead)
                var a = artists[ak] ?? (name:lead,plays:0,face:nil)
                a.plays += n
                if a.face == nil && song.cover != nil { a.face = song }
                artists[ak] = a
            }
            if let bk = albumKey(song), let name = song.m.album {
                var b = albums[bk] ?? (name:name,artist:song.leadArtist,plays:0,face:nil)
                b.plays += n
                if b.face == nil && song.cover != nil { b.face = song }
                albums[bk] = b
            }
        }
        result.unique = order.count
        var rankedSongs = [ChartSong]()
        for key in order {
            guard let list = members[key], !list.isEmpty else { continue }
            var total = 0
            for song in list { total += counts[song.id, default: 0] }
            let representative = main(key, list, counts)
            rankedSongs.append(ChartSong(id: key, song: representative, plays: total, versions: list.count))
        }
        rankedSongs.sort { (a: ChartSong, b: ChartSong) -> Bool in
            if a.plays != b.plays { return a.plays > b.plays }
            return a.song.title < b.song.title
        }
        result.songs = Array(rankedSongs.prefix(10))

        func topGroups(_ groups: [ChartGroup]) -> [ChartGroup] {
            let ranked = groups.sorted { (a: ChartGroup, b: ChartGroup) -> Bool in
                if a.plays != b.plays { return a.plays > b.plays }
                return a.name < b.name
            }
            return Array(ranked.prefix(10))
        }
        var artistRows = [ChartGroup]()
        for (key, artist) in artists {
            let row = ChartGroup(id: "artist:" + key, name: artist.name, detail: "",
                                 plays: artist.plays, face: artist.face)
            artistRows.append(row)
        }
        result.artists = topGroups(artistRows)

        var albumRows = [ChartGroup]()
        for (key, album) in albums {
            let row = ChartGroup(id: "album:" + key, name: album.name, detail: album.artist,
                                 plays: album.plays, face: album.face)
            albumRows.append(row)
        }
        result.albums = topGroups(albumRows)
        return result
    }
}

// Search that forgives (0.9): every word of the search somewhere in the text, exactly or with one typo
// (a wrong, missing, extra or swapped letter; two in words of 8+ letters). Exact matches are listed first.
enum BrewFind {
    static func fold(_ s:String) -> String {
        s.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:nil).lowercased()
    }
    static func words(_ s:String) -> [String] {
        fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    static func rank<T>(_ items:[T],_ query:String,_ text:(T) -> String) -> [T] {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var exact = [T](), near = [T]()
        let parts = words(q)
        for item in items {
            let t = text(item)
            if t.localizedStandardContains(q) { exact.append(item) }
            else if !parts.isEmpty && matches(t,parts) { near.append(item) }
        }
        return exact + near
    }
    static func matches(_ text:String,_ parts:[String]) -> Bool {
        let hay = words(text)
        let squeezed = hay.joined()
        return parts.allSatisfy { w in
            squeezed.contains(w) || (w.count >= 4 && (hay.contains { near(Array($0),Array(w)) || ($0.count > w.count && near(Array($0.prefix(w.count)),Array(w))) } || slide(Array(squeezed),Array(w))))
        }
    }
    // the typo check inside text without spaces ("juicewrld" for "wrdl")
    private static func slide(_ hay:[Character],_ w:[Character]) -> Bool {
        let limit = w.count >= 8 ? 2 : 1
        guard hay.count >= w.count - limit else { return false }
        for i in 0..<hay.count {
            if hay[i] != w[0] && (i+1 >= hay.count || hay[i+1] != w[1]) && hay[i] != w[1] { continue }
            for len in (w.count - limit)...(w.count + limit) where len > 0 && i + len <= hay.count {
                if near(Array(hay[i..<(i+len)]),w) { return true }
            }
        }
        return false
    }
    static func near(_ a:[Character],_ b:[Character]) -> Bool {
        if a == b { return true }
        let limit = b.count >= 8 ? 2 : b.count >= 4 ? 1 : 0
        guard limit > 0, abs(a.count - b.count) <= limit else { return false }
        var before = [Int](), prev = Array(0...b.count)
        for i in 1...max(1,a.count) where a.count > 0 {
            var cur = [i] + Array(repeating:0,count:b.count)
            var best = i
            for j in 1...b.count {
                var v = min(prev[j] + 1, cur[j-1] + 1, prev[j-1] + (a[i-1] == b[j-1] ? 0 : 1))
                if i > 1 && j > 1 && a[i-1] == b[j-2] && a[i-2] == b[j-1] && !before.isEmpty { v = min(v, before[j-2] + 1) }
                cur[j] = v
                best = min(best,v)
            }
            if best > limit { return false }
            before = prev; prev = cur
        }
        return prev[b.count] <= limit
    }
}

/// (6.10) Listening together: the decisions that need no player, kept here so the tests can check them.
enum SessionSync {
    /// Jump to the host's place? A gap over 0.75 s: at once. Over 0.35 s: at once while paused, at most every
    /// 5 seconds while playing, and not while the song is still loading (a jump would only start the loading again).
    static func shouldSeek(off:Double,playing:Bool,sinceLast:Double,loading:Bool) -> Bool {
        if off > 0.75 { return true }
        if off > 0.35 && !loading { return !playing || sinceLast > 5 }
        return false
    }
    /// How old the session's answer is when it arrives: half of the round trip, between 0.03 and 1 second.
    static func lag(roundTrip:Double) -> Double { min(1,max(0.03,roundTrip / 2)) }
}

// (1.2) Lyrics on the Lock Screen, in Control Center, in the car and on the Watch: iOS cuts a long title off, so a long line is
// shown in pieces there, each at the moment it is sung. Only for those places: the lines in Brew itself stay as they are.
enum LockLines {
    static let room = 28   // letters that fit the player on the Lock Screen
    typealias Piece = (start:Double,text:String)
    /// how wide a text is, in letters: Japanese, Chinese and Korean letters are twice as wide
    static func width(_ s:String) -> Int {
        s.unicodeScalars.reduce(0) { n,c in
            let v = c.value
            return n + (CharacterSet.nonBaseCharacters.contains(c) ? 0 : (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFF60).contains(v) ? 2 : 1)
        }
    }
    static func make(_ lines:[Lyrics.Line]) -> [Piece] {
        let timed = lines.filter { $0.start != nil }.sorted { ($0.start ?? 0) < ($1.start ?? 0) }
        var out = [Piece]()
        for (i,l) in timed.enumerated() {
            let text = l.text.trimmingCharacters(in:.whitespacesAndNewlines), start = l.start ?? 0
            if text.isEmpty { out.append((start,"♪")); continue }
            let next = i + 1 < timed.count ? timed[i + 1].start ?? start + 8 : start + 8
            out += split(tokens(l,text,start,next)).enumerated().map { k,p in (k == 0 ? start : max(start,min(p.start,max(start,next - 0.3))),p.text) }
        }
        return out.enumerated().sorted { ($0.element.start,$0.offset) < ($1.element.start,$1.offset) }.map(\.element)
    }
    /// the words with the moment they are sung; without word times the moments are spread over the line
    private static func tokens(_ l:Lyrics.Line,_ text:String,_ start:Double,_ next:Double) -> [Piece] {
        if let words = l.words, words.count > 1, words.allSatisfy({ $0.start != nil }) {
            let said = words.contains { $0.space != nil }
            var out = [Piece](), glue = false
            for w in words {
                let t = w.text.trimmingCharacters(in:.whitespaces); if t.isEmpty { continue }
                if glue, let last = out.last { out[out.count - 1] = (last.start,last.text + t) } else { out.append((w.start ?? start,t)) }
                glue = !(w.space ?? !said) && w.text.last?.isWhitespace != true
            }
            if out.map(\.text).joined().filter({ !$0.isWhitespace }) == text.filter({ !$0.isWhitespace }) { return out }
        }
        var parts = text.split(whereSeparator:\.isWhitespace).map(String.init)
        if parts.count == 1 && width(text) > room { parts = text.map(String.init) }   // Japanese has no spaces
        let all = Double(max(1,parts.reduce(0) { $0 + width($1) + 1 })), length = min(max(0.4,next - start),all * 0.11)
        var at = 0.0
        return parts.map { p in defer { at += Double(width(p) + 1) }; return (start + at / all * length,p) }
    }
    /// as few pieces as possible, about equally long
    static func split(_ t:[Piece]) -> [Piece] {
        guard !t.isEmpty else { return [] }
        let letters = t.count > 1 && t.allSatisfy { $0.text.count == 1 && width($0.text) == 2 || $0.text.count == 1 && !$0.text.allSatisfy(\.isASCII) }
        let gap = letters ? "" : " ", g = letters ? 0 : 1
        func pack(_ most:Int) -> [Piece] {
            var out = [Piece]()
            for w in t { if let last = out.last, width(last.text) + g + width(w.text) <= most { out[out.count - 1] = (last.start,last.text + gap + w.text) } else { out.append(w) } }
            return out
        }
        let best = pack(room); if best.count < 2 { return best }
        for most in min(room,width(t.map(\.text).joined(separator:gap)) / best.count)...room { let p = pack(most); if p.count == best.count { return p } }
        return best
    }
}
