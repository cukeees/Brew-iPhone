import Foundation

@main struct ListeningTests {
    static func main() throws {
        // (6.10) listening together: when to jump, how old an answer is
        precondition(SessionSync.shouldSeek(off:0.9,playing:true,sinceLast:0.5,loading:true))
        precondition(!SessionSync.shouldSeek(off:0.5,playing:true,sinceLast:2,loading:false) && SessionSync.shouldSeek(off:0.5,playing:true,sinceLast:6,loading:false))
        precondition(SessionSync.shouldSeek(off:0.5,playing:false,sinceLast:0,loading:false) && !SessionSync.shouldSeek(off:0.5,playing:true,sinceLast:6,loading:true))
        precondition(!SessionSync.shouldSeek(off:0.2,playing:true,sinceLast:60,loading:false))
        precondition(SessionSync.lag(roundTrip:0.3) == 0.15 && SessionSync.lag(roundTrip:0) == 0.03 && SessionSync.lag(roundTrip:9) == 1)
        let publicJSON = #"{"me":{"id":-1,"name":"Guest","kind":"biscuit","sample":true,"visit":true},"tracks":[{"id":"brewsample00","akey":"a/brewsample00/brew","m":{"title":"First Light","duration":24},"video":"brewsample00"}],"playlists":[],"state":[]}"#
        let publicCatalog = try JSONDecoder().decode(Library.self,from:Data(publicJSON.utf8))
        precondition(publicCatalog.me?.sample == true && publicCatalog.me?.visit == true)
        precondition(publicCatalog.tracks.first?.video == "brewsample00")
        let oldJSON = #"{"me":{"id":1,"name":"Owner","kind":"owner"},"tracks":[],"playlists":[],"state":[]}"#
        let oldCatalog = try JSONDecoder().decode(Library.self,from:Data(oldJSON.utf8))
        precondition(oldCatalog.me?.sample == nil && oldCatalog.me?.visit == nil)
        let fixture = #"""
        [
          {"id":"b","akey":"b","m":{"title":"Late","artist":"Simo","album":"club","trackNo":"10/14"}},
          {"id":"a","akey":"a","m":{"title":"Early","artist":"Simo feat. Bear","album":"Club","trackNo":"02/14","duration":"132"}},
          {"id":"d","akey":"d","m":{"title":"Again","albumArtist":"Simo","album":"Club","discNo":"2/2","trackNo":1}},
          {"id":"c","akey":"c","m":{"title":"Untitled","artist":"Simo","album":"Club"}}
        ]
        """#
        // (build 49) a playlist changed here keeps the songs this iPhone can't show, in their place
        let here: Set<String> = ["t:a","t:b","t:c"]
        precondition(BrewFiles.keepUnseen(["t:b","t:a","t:c"],old:["t:a","t:x","t:b","t:c"]) { here.contains($0) } == ["t:b","t:a","t:x","t:c"])   // reordered: t:x stays after t:a
        precondition(BrewFiles.keepUnseen(["t:a","t:c"],old:["t:y","t:a","t:b","t:c"]) { here.contains($0) } == ["t:y","t:a","t:c"])   // removed t:b; t:y stays first
        precondition(BrewFiles.keepUnseen(["t:a","t:b","t:s"],old:["t:a","t:x","t:b"]) { here.contains($0) || $0 == "t:s" } == ["t:a","t:x","t:b","t:s"])   // added a shared song
        precondition(BrewFiles.keepUnseen(["t:a","t:a"],old:[]) { _ in true } == ["t:a"])
        // (6.9) cloud songs: "p" + 16 hex letters, the fingerprint without "t:"
        precondition(BrewFiles.isCloud("p0123456789abcdef") && !BrewFiles.isCloud("p0123") && !BrewFiles.isCloud("f:0123456789abcdef") && !BrewFiles.isCloud("pzzzzzzzzzzzzzzzz"))
        precondition(BrewFiles.cloudFingerprint("p0123456789abcdef") == "t:0123456789abcdef" && BrewFiles.cloudID("t:0123456789abcdef") == "p0123456789abcdef")
        precondition(BrewFiles.cloudID("pl:abc") == nil && BrewFiles.cloudID("st:look") == nil)
        precondition(API.lyricsPath("p0123456789abcdef") == "/api/local/lyrics/t%3A0123456789abcdef" && API.lyricsPath("abc") == "/api/lyrics/abc")
        let cloudMe = try JSONDecoder().decode(Library.self,from:Data(#"{"me":{"id":7,"name":"A","own":true,"cloud":true},"tracks":[],"playlists":[],"state":[]}"#.utf8))
        precondition(cloudMe.me?.cloud == true && oldCatalog.me?.cloud == nil)
        let tracks = try JSONDecoder().decode([Song].self,from:Data(fixture.utf8))
        let catalog = Catalog(tracks)
        precondition(catalog.albums.count == 1)
        precondition(catalog.albums[0].tracks.map(\.id) == ["a","b","c","d"])
        let cal = Calendar(identifier:.gregorian)
        func date(_ m:Int,_ d:Int) -> Date {
            cal.date(from:DateComponents(year:2026,month:m,day:d))!
        }
        precondition(BrewSeason(date(12,26)) == .christmas)
        precondition(BrewSeason(date(12,27)) == .winter)
        precondition(BrewSeason(date(2,14)) == .love)
        precondition(BrewSeason(date(2,15)) == .winter)
        precondition(BrewSeason(date(3,1)) == .spring)
        precondition(BrewSeason(date(6,1)) == .summer)
        precondition(BrewSeason(date(10,1)) == .halloween)
        precondition(BrewSeason(date(11,16)) == .birthday)
        let start = date(1,1).timeIntervalSince1970*1000
        let end = date(2,1).timeIntervalSince1970*1000
        let data = try JSONSerialization.data(withJSONObject:["id":1,"rows":[["a",4,[start-1,start,end-1,end]],["missing",1,[start]]]] as [String:Any])
        let jan = try RecapData.calculate(data,id:1,year:2026,month:1,lookup:catalog.lookup)
        precondition(jan.total == 2 && jan.seconds == 264 && jan.days == 2 && jan.artist == "Simo")
        let year = try RecapData.calculate(data,id:1,year:2026,month:nil,lookup:catalog.lookup)
        precondition(year.total == 3)
        // 0.9 charts: all time counts every play (also old ones without a time stamp); ranges only stamped plays
        let log = try JSONDecoder().decode(ChartLog.self,from:data)
        let all = ChartsData.make(log,range:.all,lookup:catalog.lookup,versionKey:nil,main:{ _,list,_ in list[0] })
        precondition(all.plays == 4 && all.songs.first?.song.id == "a" && all.artists.first?.name == "Simo" && all.albums.first?.plays == 4)
        let week = ChartsData.make(log,range:.month,now:date(2,1),lookup:catalog.lookup,versionKey:nil,main:{ _,list,_ in list[0] })
        precondition(week.plays == 2 && week.unique == 1)
        // 0.9 search: exact first, then near ones; typos and words spread over fields are forgiven
        let words = ["Lucid Dreams Juice WRLD","Righteous Juice WRLD","Cookie Song cookie","Beyoncé Halo","Bandit"]
        precondition(BrewFind.rank(words,"lucid dremas") { $0 } == ["Lucid Dreams Juice WRLD"])
        precondition(BrewFind.rank(words,"juise") { $0 }.count == 2)
        precondition(BrewFind.rank(words,"wrld righteus") { $0 } == ["Righteous Juice WRLD"])
        precondition(BrewFind.rank(words,"beyonce") { $0 } == ["Beyoncé Halo"])
        precondition(BrewFind.rank(words,"bear") { $0 }.isEmpty)
        precondition(BrewFind.rank(words,"Cookie") { $0 } == ["Cookie Song cookie"])
        // 6.0: own files match the PC by fingerprint (values computed by Brew/app/js/account.js)
        precondition(BrewFiles.fingerprint(title:"Lucid Dreams",artist:"Juice WRLD") == "t:7ba6fb8be02ad3b3")
        precondition(BrewFiles.fingerprint(title:"Café (v1.2)",artist:"Beyoncé") == "t:58450e4cc2e009c4")
        precondition(BrewFiles.fingerprint(title:"嘘 🔥 Song",artist:"アーティスト") == "t:fa64b7fabdc908b2")
        let lrc = BrewFiles.lyricModel("[ar:Simo]\n[00:01.50]First line\n[00:04.00]<00:04.00>Second <00:04.50>line\n")
        precondition(((lrc?["model"] as? [String:Any])?["lines"] as? [[String:Any]])?.count == 2)
        precondition(BrewFiles.parseFileName("03 - Simo - Pink Skies.mp3",knownArtist:"").title == "Pink Skies")
        // build 47: a song's place on its album, when the tags don't say
        precondition(BrewFiles.leadingNumber("03 - Simo - Pink Skies.mp3") == (3,0))
        precondition(BrewFiles.leadingNumber("7. Miles Away.flac") == (7,0))
        precondition(BrewFiles.leadingNumber("12_Outro.m4a") == (12,0))
        precondition(BrewFiles.leadingNumber("2-05 Second Disc.mp3") == (5,2))
        precondition(BrewFiles.leadingNumber("1.11 Eleven.mp3") == (11,1))
        precondition(BrewFiles.leadingNumber("1 - 2 Step.mp3") == (1,0))
        precondition(BrewFiles.leadingNumber("1999.mp3") == (0,0))
        precondition(BrewFiles.leadingNumber("100 Miles.mp3") == (0,0))
        precondition(BrewFiles.leadingNumber("21 Guns.mp3") == (21,0))   // can't be told from a track number: tags win when the file has them
        precondition(BrewFiles.leadingNumber("7.mp3") == (0,0))
        precondition(BrewFiles.leadingNumber("Miles Away.mp3") == (0,0))
        precondition(BrewFiles.firstNumber("3/12") == 3 && BrewFiles.firstNumber(" 07 ") == 7 && BrewFiles.firstNumber("x") == 0)
        let numbered = try JSONDecoder().decode(Song.Meta.self,from:Data(#"{"title":"A","trackNo":"4/10","discNo":2}"#.utf8))
        precondition(numbered.track == 4 && numbered.disc == 2)
        // playlist pictures: data.coverId (PC) wins over cover; odd data never breaks decoding
        let mixes = try JSONDecoder().decode([Mix].self,from:Data(#"[{"id":"a","name":"A","ids":[],"cover":"c1","data":{"coverId":"c2"}},{"id":"b","name":"B","ids":[],"cover":"c3","data":"x"}]"#.utf8))
        precondition(mixes[0].picture == "c2" && mixes[1].picture == "c3")
        let own = try JSONDecoder().decode(Library.self,from:Data(#"{"me":{"id":7,"name":"Zed","username":"zed","kind":"listener","sample":true,"own":true},"tracks":[],"playlists":[],"state":[]}"#.utf8))
        precondition(own.me?.own == true && own.me?.username == "zed")
        // 1.2: long lyric lines in pieces for the Lock Screen
        func line(_ t:Double,_ text:String,_ w:[(String,Double)] = []) throws -> Lyrics.Line {
            let words = w.map { ["text":$0.0,"start":$0.1,"space":true] as [String:Any] }
            return try JSONDecoder().decode(Lyrics.Line.self,from:JSONSerialization.data(withJSONObject:["start":t,"text":text,"words":words.isEmpty ? NSNull() : words as Any]))
        }
        let short = LockLines.make([try line(1,"Pour another cup"),try line(4,"")])
        precondition(short.count == 2 && short[0].text == "Pour another cup" && short[1].text == "♪")
        let sung = ["I","been","running","through","the","city","with","my","headphones","on","all","night"]
        let long = LockLines.make([try line(10,sung.joined(separator:" "),sung.enumerated().map { ($1,10 + Double($0) * 0.5) }),try line(17,"Next")])
        precondition(long.count == 4 && long.map(\.text).joined(separator:" ") == sung.joined(separator:" ") + " Next")
        precondition(long.allSatisfy { LockLines.width($0.text) <= LockLines.room } && long[0].start == 10 && long[1].start > 11 && long[2].start > long[1].start && long[2].start < 17)
        let plain = LockLines.make([try line(5,"This one has no word times but it is far too long for the little card"),try line(9,"Next")])
        precondition(plain.count >= 4 && zip(plain,plain.dropFirst()).allSatisfy { $0.start < $1.start } && plain.last?.text == "Next")
        let wall = [try line(0,String(repeating:"a",count:90)),try line(3,"b")], kana = [try line(0,"桜の花が咲く頃にまた会いましょう約束したあの場所で"),try line(6,"b")]
        precondition(LockLines.make(wall).map(\.text).contains("b"))
        precondition(LockLines.make(kana).count >= 3 && LockLines.make(kana).allSatisfy { LockLines.width($0.text) <= LockLines.room })
        // smart playlists
        func song(_ id:String,_ t:String,_ a:String,year:String = "",added:Double = 0) throws -> Song { try JSONDecoder().decode(Song.self,from:JSONSerialization.data(withJSONObject:["id":id,"akey":"","m":["title":t,"artist":a,"year":year],"addedAt":added])) }
        let nowMs = 100.0 * 86_400_000, lib = [try song("1","Lucid Dreams","Juice WRLD",year:"2018",added:nowMs - 5 * 86_400_000),try song("2","Halo","Beyoncé",year:"2008"),try song("3","Bandit (v2)","Juice WRLD feat. YoungBoy",year:"2019-10-04",added:1),try song("4","No Year","slayr")]
        let facts = ["1":SmartList.Facts(plays:9,last:nowMs - 86_400_000,liked:true),"2":SmartList.Facts(plays:3,last:1,liked:false)]
        func ask(_ r:[SmartRule],every:Bool = true,_ o:SmartList.Order = .title,most:Int = 100) -> [String] { var l = SmartList(); l.rules = r; l.every = every; l.order = o; l.most = most; return l.fill(lib,now:nowMs) { facts[$0.id] ?? SmartList.Facts() }.map(\.id) }
        precondition(ask([SmartRule(kind:.artist,text:"juice wrld")]) == ["3","1"] && ask([SmartRule(kind:.artist,text:"beyonce, slayr")]) == ["2","4"])
        precondition(ask([SmartRule(kind:.artist,text:" ")]).isEmpty && ask([SmartRule(kind:.since,n:2010)]) == ["3","1"] && ask([SmartRule(kind:.until,n:2010)]) == ["2"])
        precondition(ask([SmartRule(kind:.away,n:30)]) == ["3","2","4"] && ask([SmartRule(kind:.fresh,n:30)]) == ["1"] && ask([SmartRule(kind:.lately,n:7),SmartRule(kind:.liked)]) == ["1"])
        precondition(ask([SmartRule(kind:.rarely,n:0),SmartRule(kind:.liked)],every:false,.most) .first == "1" && ask([SmartRule(kind:.rarely,n:99)],.random).count == 4 && ask([SmartRule(kind:.rarely,n:99)],.most,most:2) == ["1","2"])
        // playlists from a file
        let m3u = ListText.parse("#EXTM3U\n#EXTINF:240,Juice WRLD - Lucid Dreams\n/music/a.mp3\nC:\\Songs\\02 - Beyonc%C3%A9 - Halo.flac\n")
        precondition(m3u == [.init(title:"Lucid Dreams",artist:"Juice WRLD"),.init(title:"Halo",artist:"Beyoncé")])
        let csv = ListText.parse("\u{FEFF}\"Track Name\",\"Artist Name(s)\",\"Album\"\r\n\"Bandit, \"\"live\"\"\",\"Juice WRLD,YoungBoy\",x\r\nHalo,Beyoncé,y")
        precondition(csv == [.init(title:"Bandit, \"live\"",artist:"Juice WRLD,YoungBoy"),.init(title:"Halo",artist:"Beyoncé")])
        precondition(ListText.parse("1. Juice WRLD – Bandit\nhttps://x.y/z\n\nHalo") == [.init(title:"Bandit",artist:"Juice WRLD"),.init(title:"Halo",artist:"")])
        let hit = ListText.match([.init(title:"Lucid Dreams - Remastered 2020",artist:"Juice WRLD"),.init(title:"Beyonce",artist:"Halo"),.init(title:"Bandit",artist:"YoungBoy"),.init(title:"no year",artist:""),.init(title:"Nope",artist:"X"),.init(title:"Halo",artist:"Beyoncé")],lib)
        precondition(hit.ids == ["1","2","3","4"] && hit.missing.map(\.title) == ["Nope"])
        // lyrics in our letters
        precondition(!OurLetters.needed(["Café olé","It’s fine"]) && OurLetters.needed(["さくら さくら","oh yeah"]) && OurLetters.make(["Hello","Привет"]) [1]?.lowercased().hasPrefix("priv") == true)
        let sakura = OurLetters.make(["さくらが咲く","Love you"]); print("in our letters:",sakura)
        precondition(sakura[0]?.lowercased().contains("sakura") == true && sakura[1] == nil && !OurLetters.foreign(sakura[0] ?? "あ"))
        print("Brew album, calendar, recap, charts, search, files and fingerprint checks passed")
    }
}
