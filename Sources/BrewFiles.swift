import Foundation

// 6.0: helpers for your own music files that need nothing but Foundation (so the tests can build them on a Mac too).
// MyMusic (MyMusic.swift) uses these; Library.swift uses coverURL for the covers of your own files.
enum BrewFiles {
    static func safe(_ text:String) -> String {
        String(text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? Character($0) : "_" })
    }
    static func number(_ v:Any?) -> Double {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String, let n = Double(s) { return n }
        return 0
    }
    static let folder: URL = {
        let base = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let url = base.appendingPathComponent("Brew Music",isDirectory:true)
        for sub in ["files","covers","lyrics"] {
            try? FileManager.default.createDirectory(at:url.appendingPathComponent(sub,isDirectory:true),withIntermediateDirectories:true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = !UserDefaults.standard.bool(forKey:"brewBackupMusic")    // the music is yours already; don't fill iCloud backups with it (1.1: unless you want that)
        var marked = url
        try? marked.setResourceValues(values)
        return url
    }()
    static func isLocal(_ id:String) -> Bool { id.hasPrefix("f:") }
    // (6.9) a song kept in your private Brew cloud: "p" + the 16 letters of its fingerprint, the same id as on cukees.com.
    // It streams from /m/p/<16 letters> and its cover is /m/c/p-<16 letters>; only your own account can open either.
    static func isCloud(_ id:String) -> Bool {
        id.count == 17 && id.hasPrefix("p") && id.dropFirst().allSatisfy { $0.isHexDigit }
    }
    static func cloudFingerprint(_ id:String) -> String? { isCloud(id) ? "t:" + String(id.dropFirst()) : nil }
    static func cloudID(_ fp:String) -> String? {
        let id = "p" + String(fp.dropFirst(2))
        return fp.hasPrefix("t:") && isCloud(id) ? id : nil
    }
    static func coverURL(_ key:String,large:Bool) -> URL? {
        if let temp = TempSongs.art[key] { return temp } // (build 32) the host's cover while listening together
        if key.hasPrefix("pic_") { return PicturePaths.url(key,large:large) } // (build 32) a picture chosen on this iPhone
        guard key.hasPrefix("l_") else { return nil }
        let url = folder.appendingPathComponent("covers/" + BrewFiles.safe(key) + (large ? ".jpg" : ".t.jpg"))
        return FileManager.default.fileExists(atPath:url.path) ? url : nil
    }
    static func lyricsFile(_ id:String) -> URL { folder.appendingPathComponent("lyrics/" + BrewFiles.safe(id) + ".json") }
    static func lyrics(_ id:String) -> Data? { isLocal(id) ? try? Data(contentsOf:lyricsFile(id)) : nil }
    // Exactly like Brew on the PC (account.js): lower case, accents off, only letters and numbers, FNV-1a over UTF-16.
    static func nrm(_ s:String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.lowercased().decomposedStringWithCompatibilityMapping.unicodeScalars {
            if (0x300...0x36F).contains(u.value) { continue }
            switch u.properties.generalCategory {
            case .uppercaseLetter,.lowercaseLetter,.titlecaseLetter,.modifierLetter,.otherLetter,.decimalNumber,.letterNumber,.otherNumber: out.append(u)
            default: continue
            }
        }
        return String(out)
    }
    static func fnv(_ s:String) -> String {
        var h: UInt32 = 0x811c9dc5
        for c in s.utf16 { h ^= UInt32(c); h = h &* 16777619 }
        return String(format:"%08x",h)
    }
    /// (build 49) A playlist changed on this iPhone: the songs it shows, in their new order, plus the songs of the old list
    /// that this iPhone can't show (only on the computer, or from a shared library that isn't here). Those keep their place
    /// after the song that came before them, so a change made here never takes them out of the playlist.
    static func keepUnseen(_ shown:[String],old:[String],seen:(String) -> Bool) -> [String] {
        var out = [String]()
        for fp in shown where !out.contains(fp) { out.append(fp) }
        for (n,fp) in old.enumerated() where !seen(fp) && !out.contains(fp) {
            let before = old[..<n].last { out.contains($0) }
            out.insert(fp,at:before.flatMap { out.firstIndex(of:$0) }.map { $0 + 1 } ?? 0)
        }
        return out
    }
    static func fingerprint(title:String,artist:String) -> String {
        let k = nrm(title) + "|" + nrm(artist)
        return "t:" + fnv(k) + fnv("brew:" + k)
    }
    // Like the PC: "Artist - Title", "12 - Title", "12. Title"; the artist tag decides which part is the artist.
    /// (build 47) "03 - Title.flac", "3. Title.mp3", "1-03 Title.m4a" (disc-track), "103 Title" is NOT read as a number.
    /// Used when the file's tags don't say where the song sits on its album.
    static func leadingNumber(_ name:String) -> (track:Int,disc:Int) {
        let stem = (name as NSString).deletingPathExtension.trimmingCharacters(in:.whitespaces)
        var digits = "", rest = Substring(stem)
        while let c = rest.first, c.isASCII, c.isNumber, digits.count < 3 { digits.append(c); rest = rest.dropFirst() }
        guard !digits.isEmpty, digits.count <= 2, let first = Int(digits), first > 0 else { return (0,0) }
        // disc-track: "1-03 Title" or "1.03 Title"
        if let sep = rest.first, sep == "-" || sep == ".", digits.count == 1 {
            var second = "", after = rest.dropFirst()
            while let c = after.first, c.isASCII, c.isNumber, second.count < 3 { second.append(c); after = after.dropFirst() }
            if second.count == 2, let n = Int(second), n > 0, let c = after.first, c == " " || c == "-" || c == "." || c == "_" { return (n,first) }
        }
        guard let next = rest.first, next == " " || next == "-" || next == "." || next == "_" || next == ")" else { return (0,0) }
        return rest.dropFirst().contains(where:{ $0.isLetter || $0.isNumber }) ? (first,0) : (0,0)
    }
    /// "3", "3/12", "03" → 3
    static func firstNumber(_ text:String) -> Int {
        let digits = text.trimmingCharacters(in:.whitespaces).prefix(while:{ $0.isASCII && $0.isNumber })
        return min(Int(digits) ?? 0, 999)
    }
    static func parseFileName(_ name:String,knownArtist:String) -> (title:String?,artist:String?) {
        var base = (name as NSString).deletingPathExtension.replacingOccurrences(of:"_",with:" ")
        base = base.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
        var parts = base.components(separatedBy:CharacterSet(charactersIn:"-–—")).count > 1
            ? base.replacingOccurrences(of:#"\s+[-–—]\s+"#,with:"\u{0}",options:.regularExpression).components(separatedBy:"\u{0}")
            : [base]
        parts = parts.map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
        if let first = parts.first, let m = first.range(of:#"^\d{1,4}(?:[.\s)]+(.+))?$"#,options:.regularExpression), m.lowerBound == first.startIndex {
            let rest = first.replacingOccurrences(of:#"^\d{1,4}[.\s)]*"#,with:"",options:.regularExpression)
            if rest.isEmpty { parts.removeFirst() } else { parts[0] = rest }
        }
        if parts.isEmpty { return (base.isEmpty ? nil : base,nil) }
        if parts.count == 1 { return (parts[0],nil) }
        let ka = nrm(knownArtist)
        if !ka.isEmpty {
            let rest = parts.filter { nrm($0) != ka }
            if !rest.isEmpty && rest.count < parts.count { return (rest.joined(separator:" - "),knownArtist) }
        }
        return (parts.dropFirst().joined(separator:" - "),parts[0])
    }
    // .lrc (timed lines, also with <word> tags) or plain text → Brew's lyric model, the same shape the PC uses.
    static func lyricModel(_ text:String) -> [String:Any]? {
        let stamp = try! NSRegularExpression(pattern:#"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
        let tag = try! NSRegularExpression(pattern:#"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#)
        var offset = 0.0
        var timed = [(Double,String)](), plain = [String]()
        for raw in text.replacingOccurrences(of:"\r",with:"").components(separatedBy:"\n") {
            let line = raw.trimmingCharacters(in:.whitespaces)
            if let m = line.range(of:#"^\[offset:\s*([+-]?\d+)\]"#,options:[.regularExpression,.caseInsensitive]) {
                offset = (Double(line[m].filter { $0.isNumber || $0 == "-" }) ?? 0) / 1000; continue
            
            }
            let ns = line as NSString
            let hits = stamp.matches(in:line,range:NSRange(location:0,length:ns.length))
            if hits.isEmpty {
                if line.range(of:#"^\[[a-z]+:"#,options:[.regularExpression,.caseInsensitive]) == nil { plain.append(line) }
                continue
            }
            var words = ns.substring(from:hits.last!.range.location + hits.last!.range.length)
            words = tag.stringByReplacingMatches(in:words,range:NSRange(location:0,length:(words as NSString).length),withTemplate:"")
                .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
            for h in hits {
                let mm = Double(ns.substring(with:h.range(at:1))) ?? 0
                let ss = Double(ns.substring(with:h.range(at:2)).replacingOccurrences(of:":",with:".")) ?? 0
                timed.append((max(0,mm * 60 + ss - offset),words))
            }
        }
        if timed.count >= 2 {
            timed.sort { $0.0 < $1.0 }
            var lines = [[String:Any]]()
            for (i,t) in timed.enumerated() {
                var line: [String:Any] = ["start":(t.0 * 1000).rounded() / 1000,"text":t.1,"words":NSNull(),"section":NSNull()]
                line["end"] = i + 1 < timed.count ? (timed[i + 1].0 * 1000).rounded() / 1000 : NSNull()
                lines.append(line)
            }
            return ["model":["synced":true,"kind":"line","lines":lines],"plain":timed.map { $0.1 }.filter { !$0.isEmpty }.joined(separator:"\n")]
        }
        let body = plain.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        let lines = body.components(separatedBy:"\n").map { ["start":NSNull(),"end":NSNull(),"text":$0,"words":NSNull(),"section":NSNull()] as [String:Any] }
        return ["model":["synced":false,"kind":"plain","lines":lines],"plain":body]
    }
}
