import Foundation

struct Song: Identifiable, Decodable {
    struct Meta: Decodable { let title, artist, album: String?; let lyricsOffset: Double?
        var albumArtist: String? = nil
        var genre: String? = nil
        var disc: Int? = nil
        var track: Int? = nil
        var videoOffset: Double? = nil
        var duration: Double? = nil
        var year: String? = nil
        enum CodingKeys: String, CodingKey { case title, artist, album, lyricsOffset, albumArtist, genre, discNo, track, trackNo, videoOffset, duration, year }
        init(title: String?, artist: String?, album: String?, lyricsOffset: Double?) {
            self.title = title; self.artist = artist; self.album = album; self.lyricsOffset = lyricsOffset
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(title: try? c.decode(String.self, forKey: .title), artist: try? c.decode(String.self, forKey: .artist),
                      album: try? c.decode(String.self, forKey: .album), lyricsOffset: try? c.decode(Double.self, forKey: .lyricsOffset))
            genre = try? c.decode(String.self, forKey: .genre)
            albumArtist = try? c.decode(String.self, forKey: .albumArtist)
            func number(_ key:CodingKeys) -> Int? {
                if let n = try? c.decode(Int.self,forKey:key), n > 0 { return n }
                guard let raw = try? c.decode(String.self,forKey:key),
                      let n = Int(raw.trimmingCharacters(in:.whitespaces).prefix(while:{ $0.isNumber })), n > 0 else { return nil }
                return n
            }
            disc = number(.discNo)
            track = number(.trackNo) ?? number(.track)
            videoOffset = try? c.decode(Double.self,forKey:.videoOffset)
            duration = try? c.decode(Double.self,forKey:.duration)
            if duration == nil, let raw = try? c.decode(String.self,forKey:.duration), let d = Double(raw), d.isFinite { duration = d }
            year = try? c.decode(String.self,forKey:.year)
            if let n = try? c.decode(Int.self,forKey:.year) { year = String(n) }
        }
     }
    let id, akey: String
    var cover: String?   // (var: a playlist's own picture is shown through its first song)
    let m: Meta
    let addedAt: Double?
    var updated: Double? = nil
    var video: String? = nil
    var hasLyrics: Bool? = nil
    var shared: Bool? = nil   // (build 48) a song of the library that is shared with you (it streams; it isn't yours to change)
    var title: String { m.title ?? "Untitled" }
    var artist: String { m.artist ?? "Unknown artist" }
    var leadArtist:String {
        let tag = m.albumArtist?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        return Song.main(tag.isEmpty ? artist : tag) ?? artist
    }
    // The first artist of the artist tag ("Juice WRLD feat. Halsey" → "Juice WRLD"), like the web's artist pages.
    var mainArtist:String { Song.main(artist) ?? artist }
    static func main(_ value:String) -> String? { all(value).first }
    // Every artist on the tag: "slayr, lucy bedroque" → slayr and lucy bedroque; "X feat. Y" → X and Y.
    // Names that contain "&" but are one artist stay together (like the web's ONE_ARTIST list).
    static let oneArtist = ["Them & I", "Tyler, The Creator", "Earth, Wind & Fire", "Simon & Garfunkel", "Florence + The Machine", "Florence & The Machine", "Mumford & Sons", "Hall & Oates", "Daryl Hall & John Oates", "Kool & The Gang", "Nick Cave & The Bad Seeds", "Bob Marley & The Wailers", "Crosby, Stills, Nash & Young", "Crosby, Stills & Nash", "Emerson, Lake & Palmer", "Blood, Sweat & Tears", "Peter, Paul & Mary", "Peter, Paul and Mary", "Captain & Tennille", "Ike & Tina Turner", "Sam & Dave", "Belle & Sebastian", "Iron & Wine", "Angus & Julia Stone", "Matt & Kim", "Chase & Status", "Above & Beyond", "Dan + Shay", "Brooks & Dunn", "Big & Rich", "Eric B. & Rakim", "Jack & Jack", "Huey Lewis & The News", "Derek & The Dominos", "Prince & The Revolution", "Joan Jett & The Blackhearts", "KC & The Sunshine Band", "Sly & The Family Stone", "Gladys Knight & The Pips", "Smokey Robinson & The Miracles", "Marina & The Diamonds", "Nico & Vinz", "Siouxsie & The Banshees", "Echo & The Bunnymen", "Hootie & The Blowfish", "Bill Haley & His Comets", "Milk & Bone", "Now, Now", "Seals & Crofts", "Zager & Evans"]
    private static let oneArtistPattern = "(?i)(?<![\\p{L}\\p{N}])(?:" + oneArtist.map { NSRegularExpression.escapedPattern(for:$0) }.joined(separator:"|") + "|(?=\\S)(?!(?:/|x|with|feat\\.?|ft\\.?|featuring)\\s)(?:(?!\\s(?:/|x|with|feat\\.?|ft\\.?|featuring)\\s)[^,;&+()])+ & (?:co|sons|daughters|company|his orchestra))(?![\\p{L}\\p{N}])"
    static func all(_ value:String) -> [String] {
        var text = value
        var kept = [String]()
        if text.contains(where:{ $0 == "&" || $0 == "," || $0 == "+" }) {
            while let r = text.range(of:oneArtistPattern,options:.regularExpression) {
                kept.append(String(text[r]))
                text.replaceSubrange(r,with:"\u{2}\(kept.count-1)\u{2}")
            }
        }
        let split = text.replacingOccurrences(of:#"(?i)\s*[,;]\s*|\s+(?:/|&|\+|x|with|\(?feat(?:uring)?\.?|ft\.?)\s+"#,
                                              with:"\u{1}",options:.regularExpression)
        var out = [String]()
        for piece in split.components(separatedBy:"\u{1}") {
            var name = piece
            for (i,original) in kept.enumerated() { name = name.replacingOccurrences(of:"\u{2}\(i)\u{2}",with:original) }
            name = name.replacingOccurrences(of:"(",with:"").replacingOccurrences(of:")",with:"").trimmingCharacters(in:.whitespaces)
            if !name.isEmpty && !out.contains(where:{ $0.caseInsensitiveCompare(name) == .orderedSame }) { out.append(name) }
        }
        return out
    }
    // The website's lookup key for names: lower case, no accents, letters and digits only.
    static func key(_ value:String) -> String {
        let folded = value.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:nil).lowercased()
        return String(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }
    // The same song with another picture (artist photo or album artwork chosen on the web).
    func pictured(_ key:String) -> Song {
        Song(id:id,akey:akey,cover:key,m:m,addedAt:addedAt,updated:updated,video:video,hasLyrics:hasLyrics)
    }
    var art: URL? { cover.map { BrewFiles.coverURL($0,large:false) ?? API.root.appendingPathComponent("m/c/" + $0 + ".t") } }
}
// Versions (0.7.1), like the web: "Burner (v1.2)" and "Burner [Sonic Master]" by the same main artist are one song.
extension Song {
    static func baseTitle(_ value:String) -> String {
        var b = value.replacingOccurrences(of:#"\s*[\(\[][^\)\]]*[\)\]]"#,with:"",options:.regularExpression)
        b = b.replacingOccurrences(of:#"\s{2,}"#,with:" ",options:.regularExpression)
        b = b.replacingOccurrences(of:#"[\s\-–—:|]+$"#,with:"",options:.regularExpression).trimmingCharacters(in:.whitespaces)
        return b.isEmpty ? value.trimmingCharacters(in:.whitespaces) : b
    }
    // What tells this version apart: "(v1.2)", "[Sonic Master]", or "Original".
    var versionLabel:String {
        guard let regex = try? NSRegularExpression(pattern:#"[\(\[][^\)\]]*[\)\]]"#) else { return "Original" }
        let text = title as NSString
        let parts = regex.matches(in:title,range:NSRange(location:0,length:text.length)).map { text.substring(with:$0.range) }
        return parts.isEmpty ? "Original" : parts.joined(separator:" ")
    }
    var versionKey:String { Song.key(Song.baseTitle(title)) + "|" + Song.key(leadArtist) }
}
// One row in a song list: the main version plus all its versions in the library (this list's first).
struct VersionGroup {
    let key:String
    let main:Song
    let members:[Song]
}

// cover: the picture chosen for the playlist on the PC or the web (6.0 fix). The PC keeps it in data.coverId, which wins.
struct Mix: Decodable, Identifiable {
    let id, name: String; let ids: [String]; var cover: String? = nil; var coverId: String? = nil
    var picture: String? { coverId ?? cover }
    init(id:String,name:String,ids:[String],cover:String? = nil) { self.id = id; self.name = name; self.ids = ids; self.cover = cover }
    private enum Keys: String, CodingKey { case id, name, ids, cover, data, coverId }
    // Careful: a playlist with an odd extra field must never stop the whole library from loading.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:Keys.self)
        id = try c.decode(String.self,forKey:.id)
        name = (try? c.decode(String.self,forKey:.name)) ?? "Playlist"
        ids = (try? c.decode([String].self,forKey:.ids)) ?? []
        cover = try? c.decode(String.self,forKey:.cover)
        if let extra = try? c.nestedContainer(keyedBy:Keys.self,forKey:.data) { coverId = try? extra.decode(String.self,forKey:.coverId) }
    }
}
// Pictures chosen on the web: ["juicewrld", {"avatarId": "…"}] for artists, "album:<album>|<artist>" for albums.
struct ArtistArt: Decodable {
    let key: String
    let avatar: String?
    private struct Pics: Decodable { let avatarId: String? }
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        key = (try? row.decode(String.self)) ?? ""
        avatar = (try? row.decode(Pics.self))?.avatarId
    }
}
struct Library: Decodable {
    struct Account: Decodable {
        let name: String; let kind: String?; let id:Int?; var sample:Bool? = nil; var visit:Bool? = nil
        // 6.0: the @username you sign in with, and own = your own music files (no access to cookie's library)
        var username:String? = nil; var own:Bool? = nil; var testflight:String? = nil
        // (6.9) cloud = this account has songs in its private cloud to show
        var cloud:Bool? = nil
        // (build 48) shared = cookie shares the library with this account: its songs come along, read-only
        var shared:Bool? = nil
    }
    let me: Account?
    struct Status: Decodable {
        let id: String
        let liked: Bool
        let likedAt, last: Double
        let plays: Int
        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            id = try row.decode(String.self)
            liked = try row.decode(Int.self) == 1
            likedAt = try row.decodeIfPresent(Double.self) ?? 0
            plays = try row.decodeIfPresent(Int.self) ?? 0
            last = try row.decodeIfPresent(Double.self) ?? 0
        }
    }
    var vm: [String]? = nil
    var artists: [ArtistArt]? = nil
    let tracks: [Song]
    let playlists: [Mix]
    let state: [Status]
}
/// (build 32) Songs that aren't in your library but play for a moment: the host's shared copy when you listen together
/// without having the song. id "tog:<fp>"; cover key "tog_<hex>". Kept in memory (and the Caches folder) only.
enum TempSongs {
    static var audio = [String:URL]()     // song id → local file (fetched early) or signed link on cukees.com
    static var mime = [String:String]()   // song id → type of a local file without a known extension
    static var art = [String:URL]()       // cover key → picture file
    static var lyrics = [String:Data]()   // song id → lyrics in the same form /api/lyrics answers
    static func clear() { audio.removeAll(); mime.removeAll(); art.removeAll(); lyrics.removeAll() }
}
struct Lyrics: Decodable {
    struct Word: Decodable { let text: String; let start: Double?; let space: Bool?; var end: Double? = nil }
    struct Line: Decodable {
        let start: Double?
        let text: String
        var words: [Word]? = nil
        var backgroundVocal = false
        var section: String? = nil
        enum CodingKeys: String, CodingKey { case start,text,words,bg,section }
        init(start: Double?,text:String) { self.start = start; self.text = text }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy:CodingKeys.self)
            start = try? c.decode(Double.self,forKey:.start)
            text = (try? c.decode(String.self,forKey:.text)) ?? ""
            words = try? c.decode([Word].self,forKey:.words)
            backgroundVocal = (try? c.decode(Bool.self,forKey:.bg)) ?? false
            section = try? c.decode(String.self,forKey:.section)
        }
    }
    struct Model: Decodable { let synced: Bool?; let lines: [Line] }
    let model: Model?
}
enum API {
    /// (6.9 build 27) Which Brew server the app talks to: cukees.com, or for a test build the one named in project.yml
    /// (Info.plist key BrewServer, for example https://your-test-server.example).
    static let root:URL = {
        if let s = Bundle.main.object(forInfoDictionaryKey:"BrewServer") as? String, s.hasPrefix("https://"), let u = URL(string:s) { return u }
        return URL(string: "https://cukees.com")!
    }()
    static func call(_ path: String, _ body: [String:Any]? = nil, method: String? = nil) async throws -> Data {
        var req = URLRequest(url: URL(string:path,relativeTo:root)!.absoluteURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if let method { req.httpMethod = method; req.setValue("1", forHTTPHeaderField:"X-Brew") }
        if let body {
            req.httpMethod = method ?? "POST"
            req.setValue("1", forHTTPHeaderField:"X-Brew")
            req.setValue("application/json", forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        let (data,response) = try await URLSession.shared.data(for:req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            // 6.0: say what cukees.com said ("Wrong username or password.", "Too many tries…") when it says something
            let said = (try? JSONSerialization.jsonObject(with:data) as? [String:Any])?["error"] as? String
            let text = said.flatMap { $0.isEmpty || $0.count > 200 ? nil : $0 }
                ?? (status == 401 ? "Please check your username and password, or sign in again." : "Brew returned HTTP \(status). Try again.")
            throw NSError(domain:"Brew",code:status,userInfo:[NSLocalizedDescriptionKey:text])
        }
        return data
    }
    /// (1.2) a picture or another file as it is
    static func send(_ path:String,_ bytes:Data,_ type:String,song:String? = nil) async throws -> Data {
        var req = URLRequest(url:URL(string:path,relativeTo:root)!.absoluteURL)
        req.httpMethod = "POST"
        req.setValue("1",forHTTPHeaderField:"X-Brew"); req.setValue(type,forHTTPHeaderField:"Content-Type")
        if let song { req.setValue(song,forHTTPHeaderField:"X-Brew-Song") }
        let (data,response) = try await URLSession.shared.upload(for:req,from:bytes)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let said = (try? JSONSerialization.jsonObject(with:data) as? [String:Any])?["error"] as? String
            throw NSError(domain:"Brew",code:status,userInfo:[NSLocalizedDescriptionKey:said ?? "Brew returned HTTP \(status). Try again."])
        }
        return data
    }
    // (6.9) Lyrics of a cloud song are kept with your account by fingerprint, like the lyrics of your own files.
    static func lyricsPath(_ id:String) -> String {
        guard let fp = BrewFiles.cloudFingerprint(id) else { return "/api/lyrics/" + id }
        return "/api/local/lyrics/" + (fp.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? fp)
    }
    static func library() async throws -> Library {
        let data = try await call("/api/library?view=phone")
        return try JSONDecoder().decode(Library.self,from:data)
    }
}

struct CollectionCard: Identifiable {
    let id, name, subtitle: String
    let tracks: [Song]
    var face: Song? = nil
    // What the tile shows: the picture chosen on the web, else the first song.
    var faceSong: Song? { face ?? tracks.first }
    var round: Bool { id.hasPrefix("artist:") }
    static func count(_ n: Int) -> String { n == 1 ? L("1 song") : String(format:L("%lld songs"),n) }
}

struct Catalog {
    var lookup = [String: Song]()
    var albums = [CollectionCard]()
    var artists = [CollectionCard]()
    var picks = [String]()
    var versionKeys = [String:String]()
    var versions = [String:[Song]]()
    init(_ songs: [Song] = [], art: [String:String] = [:]) {
        var counts = [String:Int]()
        for t in songs {
            lookup[t.id] = t
            let vk = t.versionKey
            versionKeys[t.id] = vk
            versions[vk, default:[]].append(t)
            for key in [t.artist, t.m.genre ?? ""] where !key.isEmpty && key.count <= 32 && key != "Unknown artist" {
                counts[key, default: 0] += 1
            }
        }
        picks = Array(counts.keys.sorted {
            counts[$0] == counts[$1] ? $0 < $1 : counts[$0,default:0] > counts[$1,default:0]
        }.prefix(6))
        let groups = Dictionary(grouping: songs.filter { !($0.m.album ?? "").isEmpty }) {
            (($0.m.album ?? "").trimmingCharacters(in:.whitespaces) + "|" + $0.leadArtist).folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
        }
        for (key, tracks) in groups where tracks.count >= 2 {
            guard let first = tracks.first, let name = first.m.album else { continue }
            let ordered = tracks.sorted { a,b in
                let da = a.m.disc ?? 1, db = b.m.disc ?? 1
                if da != db { return da < db }
                let na = a.m.track ?? Int.max, nb = b.m.track ?? Int.max
                if na != nb { return na < nb }
                let order = a.title.localizedStandardCompare(b.title)
                return order == .orderedSame ? a.id < b.id : order == .orderedAscending
            }
            var card = CollectionCard(id:"album:"+key, name:name, subtitle:first.leadArtist, tracks:ordered)
            if let pic = art["album:" + Song.key(name) + "|" + Song.key(first.leadArtist)], let lead = ordered.first {
                card.face = lead.pictured(pic)
            }
            albums.append(card)
        }
        albums.sort { a,b in
            let x = a.tracks.compactMap { $0.addedAt }.max() ?? 0
            let y = b.tracks.compactMap { $0.addedAt }.max() ?? 0
            return x == y ? a.id < b.id : x > y
        }
        // One page per artist. A song by "slayr, lucy bedroque" is on both pages.
        var byArtist = [String:[Song]](), names = [String:String]()
        for t in songs {
            for name in Song.all(t.artist) {
                let key = Song.key(name)
                guard !key.isEmpty, name != "Unknown artist" else { continue }
                byArtist[key,default:[]].append(t)
                if names[key] == nil { names[key] = name }
            }
        }
        for (key, tracks) in byArtist {
            var card = CollectionCard(id:"artist:"+key, name:names[key] ?? key, subtitle:CollectionCard.count(tracks.count), tracks:tracks)
            if let pic = PicturePaths.key("artist:" + key) ?? art[key], let lead = tracks.first { // (build 32) a picture chosen on this iPhone first
                card.face = lead.pictured(pic)
            } else {
                card.face = tracks.first { $0.cover != nil }
            }
            artists.append(card)
        }
        artists.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
struct LyricHit: Decodable, Identifiable { let id, line: String; let start: Double? }

extension CollectionCard {
    var albumInfo:String {
        var parts = [String]()
        if let year = tracks.first?.m.year, !year.isEmpty { parts.append(year) }
        parts.append(Self.count(tracks.count))
        let times = tracks.compactMap { $0.m.duration }
        let total = times.reduce(0,+)
        if times.count == tracks.count && total >= 60 && total < 1e9 { parts.append("\(Int(total/60)) min") }
        return parts.joined(separator:" · ")
    }
}

extension Catalog {
    // Collapses a list into one row per song (like the web's groupList). The main row is the version you
    // picked as main, else the most played one in this list, else the oldest.
    func grouped(_ tracks:[Song], plays:[String:Int], main pref:[String:String]) -> [VersionGroup] {
        var order = [String](), here = [String:[Song]]()
        for t in tracks {
            let k = versionKeys[t.id] ?? t.versionKey
            if here[k] == nil { order.append(k) }
            if !(here[k] ?? []).contains(where:{ $0.id == t.id }) { here[k, default:[]].append(t) }
        }
        return order.compactMap { k -> VersionGroup? in
            guard let list = here[k], let first = list.first else { return nil }
            let main = list.first { $0.id == pref[k] } ?? list.min { a,b in
                let pa = plays[a.id] ?? 0, pb = plays[b.id] ?? 0
                if pa != pb { return pa > pb }
                return (a.addedAt ?? 0) < (b.addedAt ?? 0)
            } ?? first
            let inList = Set(list.map(\.id))
            let others = list.filter { $0.id != main.id } + (versions[k] ?? []).filter { !inList.contains($0.id) }
            return VersionGroup(key:k, main:main, members:[main] + others)
        }
    }
}

/// (build 32) Where pictures chosen on this iPhone live (PhonePictures in Pictures.swift keeps the list). Safe from any thread.
enum PicturePaths {
    static let storeKey = "brewPhonePictures"
    static let folder:URL = {
        let u = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("Brew pictures",isDirectory:true)
        try? FileManager.default.createDirectory(at:u,withIntermediateDirectories:true)
        return u
    }()
    static func key(_ card:String) -> String? { (UserDefaults.standard.dictionary(forKey:storeKey) as? [String:String])?[card] }
    static func url(_ key:String,large:Bool) -> URL? {
        guard key.hasPrefix("pic_"), key.dropFirst(4).allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        let u = folder.appendingPathComponent(key + (large ? ".jpg" : ".t.jpg"))
        return FileManager.default.fileExists(atPath:u.path) ? u : nil
    }
}
