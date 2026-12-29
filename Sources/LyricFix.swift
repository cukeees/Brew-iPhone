import SwiftUI
import JavaScriptCore
import UniformTypeIdentifiers

/// (1.2) Small fixes to synced lyrics on the iPhone, with the computer's own code (LyrFixCode): the words that stay keep their
/// time, only what changed gets new times.
enum LyricFix {
    private static let lock = NSLock()
    nonisolated(unsafe) private static let engine:JSValue? = JSContext()?.evaluateScript(LyrFixCode.source)
    /// one of the computer's functions. Arguments and answer are JSON.
    static func run(_ name:String,_ args:[Any]) -> Any? {
        guard let json = try? JSONSerialization.data(withJSONObject:args) else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let out = engine?.call(withArguments:[name,String(decoding:json,as:UTF8.self)]), out.isString, let text = out.toString() else { return nil }
        return try? JSONSerialization.jsonObject(with:Data(text.utf8),options:[.fragmentsAllowed])
    }
    static func model(_ data:Data) -> [String:Any]? {
        guard let raw = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let m = raw["model"] as? [String:Any], let lines = m["lines"] as? [[String:Any]], !lines.isEmpty else { return nil }
        return m
    }
    static func lines(_ data:Data) -> [String]? { model(data)?["lines"].flatMap { $0 as? [[String:Any]] }?.map { $0["text"] as? String ?? "" } }
    /// the same words at the same times
    static func alike(_ a:[String:Any],_ b:[String:Any]) -> Bool {
        (a["synced"] as? Bool ?? false) == (b["synced"] as? Bool ?? false) && (a["lines"] as? NSArray).map { $0.isEqual(b["lines"]) } == true
    }
    /// what the lyrics say as one short number, to know them again
    static func sig(_ data:Data) -> String? {
        guard let l = lines(data) else { return nil }
        return (run("sig",[["lines":l.map { ["text":$0] }]]) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
    static func text(_ m:[String:Any]) -> String { run("toText",[m]) as? String ?? "" }
    static func line(_ m:[String:Any],_ i:Int,_ text:String) -> [String:Any]? { run("setLine",[m,i,text]) as? [String:Any] }
    static func whole(_ m:[String:Any],_ text:String) -> [String:Any]? { run("text",[m,text]) as? [String:Any] }
    static func move(_ m:[String:Any],_ i:Int,_ by:Double) -> [String:Any]? { (run("moveLine",[m,i,by]) as? [String:Any])?["model"] as? [String:Any] }
    /// the right words, without any timing
    static func untimed(_ m:[String:Any]) -> [String:Any] {
        let lines = (m["lines"] as? [[String:Any]] ?? []).map { l -> [String:Any] in
            var o:[String:Any] = ["start":NSNull(),"end":NSNull(),"words":NSNull(),"text":l["text"] as? String ?? ""]
            o["section"] = l["section"] ?? NSNull(); if let bg = l["bg"] as? Bool { o["bg"] = bg }
            return o
        }
        return ["synced":false,"kind":"plain","lines":lines]
    }
    /// what Brew keeps: the lyrics as before, with the new lines
    static func file(_ m:[String:Any],from old:Data?) -> Data? {
        var raw = old.flatMap { try? JSONSerialization.jsonObject(with:$0) as? [String:Any] } ?? [:]
        let words = { (x:[String:Any]?) in (x?["lines"] as? [[String:Any]] ?? []).reduce(0) { $0 + (($1["words"] as? [Any])?.count ?? 0) } }
        if words(raw["model"] as? [String:Any]) != words(m) { raw["sylTap"] = nil }   // taps for other words don't fit any more
        raw["model"] = m; raw["plain"] = (m["lines"] as? [[String:Any]] ?? []).map { $0["text"] as? String ?? "" }.joined(separator:"\n")
        return try? JSONSerialization.data(withJSONObject:raw)
    }
    /// a picture as a small JPEG
    static func jpeg(_ data:Data,edge:CGFloat,most:Int) -> Data? {
        guard let image = UIImage(data:data), image.size.width > 0, image.size.height > 0 else { return nil }
        let k = min(1,edge / max(image.size.width * image.scale,image.size.height * image.scale)) * image.scale
        return draw(image,CGSize(width:max(1,(image.size.width * k).rounded()),height:max(1,(image.size.height * k).rounded())),most)
    }
    /// cut to fill this size, from the middle
    static func filled(_ data:Data,_ size:CGSize,most:Int) -> Data? { UIImage(data:data).flatMap { draw($0,size,most) } }
    private static func draw(_ image:UIImage,_ size:CGSize,_ most:Int) -> Data? {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let k = max(size.width / image.size.width,size.height / image.size.height), w = image.size.width * k, h = image.size.height * k
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let out = UIGraphicsImageRenderer(size:size,format:format).image { _ in image.draw(in:CGRect(x:(size.width - w) / 2,y:(size.height - h) / 2,width:w,height:h)) }
        for q in [0.86,0.74,0.6,0.45,0.3] { if let d = out.jpegData(compressionQuality:q), d.count <= most { return d } }
        return nil
    }
    /// lyrics of this song may be changed here: your own file, or a song in your own cloud
    static func mine(_ id:String) -> Bool { MyMusic.isLocal(id) || BrewFiles.cloudFingerprint(id) != nil }
}
struct LyricJob:Identifiable { let id = UUID(); let song:Song; var line:Int? = nil }

/// Lyrics → pen, or hold a line. Everything saves at once and can be undone.
struct LyricFixSheet:View {
    let job:LyricJob
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var model:[String:Any]?
    @State private var raw:Data?
    @State private var loaded = false
    @State private var all = false
    @State private var text = ""
    @State private var open:Int?
    @State private var word = ""
    @State private var undo = [Data?]()
    @State private var pick = false
    @State private var note:LocalizedStringKey = ""
    @State private var wrong = false
    @State private var busy = false
    @FocusState private var typing:Bool
    private var song:Song { job.song }
    private var lines:[[String:Any]] { model?["lines"] as? [[String:Any]] ?? [] }
    private var synced:Bool { model?["synced"] as? Bool == true }
    var body:some View {
        NavigationStack {
            Group {
                if !loaded { ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity) }
                else if model == nil { gone }
                else if all { whole }
                else { list }
            }
            .background(Color.roast.ignoresSafeArea()).foregroundStyle(Color.cream)
            .navigationTitle("Fix lyrics").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { if !undo.isEmpty { Button("Undo") { back() }.disabled(busy).accessibilityIdentifier("LyricUndo") } }
                ToolbarItem(placement:.confirmationAction) { Button("Done") { if all { saveAll() } else { keep(); dismiss() } }.disabled(busy) }
            }
        }.tint(.rose).presentationDetents([.large])
        .interactiveDismissDisabled(all)
        .onDisappear { keep() }   // swiped away with a line still open: that is saved too
        .task { await load() }
        .fileImporter(isPresented:$pick,allowedContentTypes:[.json,.plainText] + ["lrc"].compactMap { UTType(filenameExtension:$0) }) { r in if case .success(let url) = r { use(url) } }
    }
    private var gone:some View {
        VStack(spacing:16) {
            BearEmpty(title:"No lyrics on this song",text:"Wrong lyrics you remove don't come back by themselves.")
            Button { pick = true } label: { big("Choose a lyric file","doc.badge.plus",Color.rose,Color.ink) }
            if !undo.isEmpty { Button { back() } label: { big("Undo","arrow.uturn.backward",Color.rose.opacity(0.16),Color.rose) } }
            say
        }.buttonStyle(BrewPress()).padding(22).frame(maxHeight:.infinity)
    }
    private var whole:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Change anything. Words that stay keep their timing.").font(.brew(14)).foregroundStyle(Color.latte)
            TextEditor(text:$text).font(.brew(17,"Bold")).scrollContentBackground(.hidden).padding(10).background(Color.mocha,in:RoundedRectangle(cornerRadius:16)).focused($typing).autocorrectionDisabled()
            HStack { Button { all = false } label: { big("Cancel",nil,Color.cream.opacity(0.12),Color.cream) }; Button { saveAll() } label: { big("Save",nil,Color.rose,Color.ink) } }.buttonStyle(BrewPress())
        }.padding(18)
    }
    private var list:some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    HStack(spacing:10) {
                        Button { keep(); text = LyricFix.text(model ?? [:]); all = true } label: { big("All the words","text.alignleft",Color.rose.opacity(0.16),Color.rose) }
                        Button { withAnimation(.snappy) { wrong.toggle() } } label: { big("Wrong lyrics?","exclamationmark.bubble",Color.rose.opacity(wrong ? 0.3 : 0.16),Color.rose) }.accessibilityIdentifier("WrongLyrics")
                    }.buttonStyle(BrewPress())
                    if wrong { trouble }
                    say
                    Text("Tap a line to change it.").font(.brew(14)).foregroundStyle(Color.latte)
                    LazyVStack(alignment:.leading,spacing:4) {
                        ForEach(lines.indices,id:\.self) { i in
                            // one box per line that stays the same view; what is inside changes when it is opened
                            VStack(alignment:.leading,spacing:4) {
                                if let s = lines[i]["section"] as? String, !s.isEmpty { Text(verbatim:s).font(.brew(12,"ExtraBold")).tracking(1).foregroundStyle(Color.latte).padding(.top,12) }
                                if open == i { editor(i) } else {
                                    Button { edit(i) } label: {
                                        Text(verbatim:lines[i]["text"] as? String ?? "").font(.brew(18,"Bold")).multilineTextAlignment(.leading).frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                                    }.buttonStyle(BrewPress()).accessibilityIdentifier("LyricRow\(i)")
                                }
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }.padding(18)
            }.scrollDismissesKeyboard(.interactively)
            .onChange(of:loaded) { if let i = job.line, lines.indices.contains(i) { edit(i); proxy.scrollTo(i,anchor:.center) } }
        }
    }
    private func editor(_ i:Int) -> some View {
        VStack(alignment:.leading,spacing:12) {
            TextField("Line",text:$word,axis:.vertical).font(.brew(19,"ExtraBold")).focused($typing).autocorrectionDisabled().submitLabel(.done).accessibilityIdentifier("LyricField")
                .onChange(of:word) { if word.contains("\n") { word = word.replacingOccurrences(of:"\n",with:""); keep() } }
            HStack(spacing:8) {
                if synced {
                    small("Earlier","",text:"−0.1") { nudge(i,-0.1) }
                    small("Later","",text:"+0.1") { nudge(i,0.1) }
                }
                Spacer()
                small("Delete line","trash") { word = ""; keep(delete:true) }
                small("Save","checkmark",on:true) { keep() }
            }
            if synced, let t = lines[i]["start"] as? Double { Text(verbatim:String(format:"%d:%05.2f",Int(t) / 60,t.truncatingRemainder(dividingBy:60))).font(.brew(12.5)).monospacedDigit().foregroundStyle(Color.latte) }
        }.padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).stroke(Color.rose.opacity(0.6),lineWidth:1.5))
        .task { for _ in 0..<6 where !typing { typing = true; try? await Task.sleep(for:.milliseconds(120)) } }
    }
    private var trouble:some View {
        VStack(spacing:10) {
            Button { put(nil,"Lyrics removed") } label: { big("Remove these lyrics","trash",Color.rose,Color.ink) }.accessibilityIdentifier("RemoveLyrics")
            if synced { Button { if let model { put(LyricFix.untimed(model),"Timing removed") } } label: { big("Right words, wrong timing","clock.badge.xmark",Color.cream.opacity(0.1),Color.cream) } }
            Button { pick = true } label: { big("Use another file","doc.badge.plus",Color.cream.opacity(0.1),Color.cream) }
            Text("Your lyric file stays where it is. Your other devices follow.").font(.brew(13)).foregroundStyle(Color.latte).multilineTextAlignment(.center)
        }.buttonStyle(BrewPress()).padding(14).background(Color.mocha,in:RoundedRectangle(cornerRadius:18))
    }
    @ViewBuilder private var say:some View { if note != "" { Text(note).font(.brew(14,"Bold")).foregroundStyle(Color.pale) } }
    private func big(_ t:LocalizedStringKey,_ icon:String?,_ fill:Color,_ ink:Color) -> some View {
        HStack(spacing:8) { if let icon { Image(systemName:icon) }; Text(t).lineLimit(1).minimumScaleFactor(0.7) }.font(.brew(15,"ExtraBold")).foregroundStyle(ink).padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:48).background(fill,in:Capsule()).contentShape(Capsule())
    }
    private func small(_ t:LocalizedStringKey,_ icon:String,text:String? = nil,on:Bool = false,_ go:@escaping () -> Void) -> some View {
        Button(action:go) { Group { if let text { Text(verbatim:text).font(.brew(15,"ExtraBold")).monospacedDigit() } else { Image(systemName:icon).font(.system(size:16,weight:.bold)) } }.frame(width:46,height:42).foregroundStyle(on ? Color.ink : Color.cream).background(on ? Color.rose : Color.cream.opacity(0.1),in:Capsule()) }.buttonStyle(BrewPress()).accessibilityLabel(t)
    }
    private func edit(_ i:Int) { keep(); guard lines.indices.contains(i) else { return }; word = lines[i]["text"] as? String ?? ""; withAnimation(.snappy(duration:0.18)) { open = i } }
    private func keep(delete:Bool = false) {
        guard let i = open else { return }
        open = nil; typing = false
        guard let model, lines.indices.contains(i) else { return }
        let t = word.trimmingCharacters(in:.whitespacesAndNewlines), old = lines[i]["text"] as? String ?? ""
        if delete { put(LyricFix.line(model,i,""),"Line deleted") } else if !t.isEmpty && t != old, let m = LyricFix.line(model,i,t) { put(m,"Saved") }
    }
    private func nudge(_ i:Int,_ by:Double) { if let model, let m = LyricFix.move(model,i,by) { Haptics.tick(); put(m,"") } }
    private func saveAll() {
        all = false; typing = false
        guard let model, text != LyricFix.text(model) else { return }
        put(LyricFix.whole(model,text),"Saved")
    }
    private func put(_ m:[String:Any]?,_ said:LocalizedStringKey) { let data = m.flatMap { LyricFix.file($0,from:raw) }; if m != nil && data == nil { return }; undo.append(raw); store(data,said) }
    private func back() { guard let last = undo.popLast() else { return }; open = nil; all = false; store(last,"Back as it was",undoing:true) }
    private func store(_ data:Data?,_ said:LocalizedStringKey,undoing:Bool = false) {
        let before = raw
        raw = data; model = data.flatMap(LyricFix.model); note = said; if data == nil { wrong = false; Haptics.success() }
        if p.preview { return }
        if MyMusic.isLocal(song.id) {
            // the other versions of the song that carry the very same lyrics change with it
            if twins == nil { twins = MyMusic.shared.lyricTwins(song.id) }
            MyMusic.shared.setLyrics(twins ?? [song.id],data,undo:undoing); p.applyOwn(); return
        }
        // one after the other, and only the newest when you change several things quickly
        if serial == 0 { kept = before }
        serial += 1; busy = true
        let mine = serial, ahead = saving
        saving = Task { @MainActor in
            await ahead?.value
            guard mine == serial else { return }
            defer { if mine == serial { busy = false } }
            do { try await MyMusic.shared.setCloudLyrics(song.id,data); kept = data; p.applyOwn() }
            catch {
                if mine == serial { raw = kept; model = kept.flatMap(LyricFix.model); if !undoing { _ = undo.popLast() }; note = "That didn't save. Check your internet and try again." }
                p.note(L("That didn't save. Check your internet and try again."))
            }
        }
    }
    @State private var serial = 0
    @State private var saving:Task<Void,Never>?
    @State private var kept:Data?   // what the account has for sure
    @State private var twins:[String]?
    private func use(_ url:URL) {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = MyMusic.readLyrics(url), LyricFix.model(data) != nil else { note = "Brew can't read this file. It takes JSON and LRC."; return }
        undo.append(raw); store(data,"New lyrics are on")
    }
    private func load() async {
        guard !loaded else { return }
        if p.preview { raw = Data(#"{"model":{"synced":true,"kind":"line","lines":[{"start":0,"end":1.4,"text":"Pour another cup","section":"Verse 1","words":null},{"start":1.5,"end":2.9,"text":"Leave the light on","section":null,"words":null},{"start":3,"end":4.4,"text":"Watch the sky turn pink","section":null,"words":null}]}}"#.utf8) }
        else if let d = MyMusic.lyrics(song.id) { raw = d }
        else if !MyMusic.isLocal(song.id) { raw = try? await API.call(API.lyricsPath(song.id)) }
        model = raw.flatMap(LyricFix.model); if model == nil { raw = nil }
        loaded = true
    }
}
