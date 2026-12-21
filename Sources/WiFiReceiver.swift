import Foundation
import Network
import UIKit
import SwiftUI

// 6.3: copy music from a computer over home Wi-Fi, the way foobar2000 mobile does it.
// While this screen is open, the iPhone runs a tiny web page on the local network. On the PC, open the address in any
// browser and drop songs, folders or .lrc files onto it. They go straight from the PC to this iPhone: nothing passes
// through cukees.com, no account is needed for the transfer and it costs nobody storage but the phone's own.
//
// Safety: only on Wi-Fi (never mobile data or the internet), only while this screen is open, a random code in the address
// (wrong codes are counted and the server stops after 30), only music and lyric file types, never a file path from the
// PC, nothing can be read or deleted from the phone through it, and it stops by itself after 10 idle minutes.
@MainActor final class WiFiReceiver: ObservableObject {
    static let shared = WiFiReceiver()

    @Published private(set) var running = false
    @Published private(set) var address: String?
    @Published private(set) var problem: String?
    /// (build 39) the receiver is being set up (it used to block the whole app for up to 5 seconds)
    @Published private(set) var starting = false
    /// (build 39) true only when this iPhone really has no Wi-Fi address; any other problem says what it is
    @Published private(set) var noWiFi = false
    @Published private(set) var received = 0
    @Published private(set) var added = 0
    @Published private(set) var same = 0
    @Published private(set) var failed = 0
    @Published private(set) var lyrics = 0
    @Published private(set) var current = ""
    var onImported: (() -> Void)?

    private var server: LocalUploadServer?
    private var pending = [URL]()
    private var lyricFiles = [URL]()
    private var importing = false
    private var finishing = false
    private var idle: Task<Void,Never>?
    private var attempt = 0
    /// (build 39) one address for as long as Brew runs, so a page that is already open on the computer keeps working
    private let code = LocalUploadServer.newCode()

    nonisolated static var staging: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Brew Wi-Fi",isDirectory:true)
        try? FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        return url
    }

    func start() {
        guard !running, !starting else { return }
        problem = nil; noWiFi = false; received = 0; added = 0; same = 0; failed = 0; lyrics = 0; current = ""
        guard let ip = LocalUploadServer.wifiAddress() else {
            noWiFi = true
            problem = "Connect this iPhone to Wi-Fi first (the same network as your computer)."
            return
        }
        try? FileManager.default.removeItem(at:WiFiReceiver.staging)
        let srv = LocalUploadServer(code:code)
        srv.events = { [weak self] event in Task { @MainActor in self?.handle(event) } }
        starting = true; attempt += 1
        let mine = attempt, code = self.code
        // (build 39) set up off the main thread: the screen opens at once and shows the address when it is ready
        srv.start { [weak self] result in
            Task { @MainActor in
                guard let self, self.attempt == mine, self.starting else { srv.stop(); return }
                self.starting = false
                switch result {
                case .success(let port):
                    self.server = srv
                    self.address = "http://\(ip):\(port)/\(code)/"
                    self.running = true
                    UIApplication.shared.isIdleTimerDisabled = true   // the phone must stay awake while the computer sends
                    self.touch()
                case .failure(let error):
                    self.problem = "Brew couldn't open its Wi-Fi receiver (\(error.localizedDescription)). If iPhone Settings → Privacy & Security → Local Network has Brew switched off, switch it on."
                }
            }
        }
    }

    func stop() {
        if starting { starting = false; attempt += 1 }
        guard running else { return }
        server?.stop(); server = nil
        running = false; address = nil
        idle?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        Task { await finish() }
    }

    private func touch() {
        idle?.cancel()
        idle = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(600)) } catch { return }
            self?.problem = "Wi-Fi transfer stopped after 10 quiet minutes."
            self?.stop()
        }
    }

    private func handle(_ event:LocalUploadServer.Event) {
        switch event {
        case .started(let name): current = name; touch()
        case .file(let url):
            received += 1; touch(); status()
            if LocalUploadServer.lyricTypes.contains(url.pathExtension.lowercased()) { lyricFiles.append(url) } else { pending.append(url); pump() }
        case .rejected(let why): problem = why
        case .done:
            finishing = true; status()
            Task { await finish(); finishing = false; status() }
        case .tooManyTries: problem = "Stopped: too many wrong addresses were tried."; stop()
        }
    }

    // songs are added one batch at a time, while more keep arriving
    private func pump() {
        guard !importing else { return }
        importing = true
        Task {
            while !pending.isEmpty {
                while MyMusic.shared.working { try? await Task.sleep(for:.milliseconds(250)) }
                let batch = pending; pending = []
                let r = await MyMusic.shared.add(batch)
                added += r.added; same += r.same; failed += r.failed
                for url in batch { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
                onImported?()
                status()
            }
            importing = false
            status()
        }
    }

    // lyric files go last, so they find songs that arrived after them
    private func finish() async {
        while importing || !pending.isEmpty { try? await Task.sleep(for:.milliseconds(250)) }
        guard !lyricFiles.isEmpty else { status(); return }
        while MyMusic.shared.working { try? await Task.sleep(for:.milliseconds(250)) }
        let files = lyricFiles; lyricFiles = []
        let r = await MyMusic.shared.add(files)
        lyrics += r.lyrics
        for url in files { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        onImported?()
        status()
    }
    private func status() {
        server?.report = ["received":received,"added":added,"same":same,"failed":failed,"lyrics":lyrics,"busy":importing || finishing || !pending.isEmpty ? 1 : 0]
    }
    var summary: String {
        var parts = ["\(received) received"]
        if added > 0 { parts.append("\(added) added") }
        if same > 0 { parts.append("\(same) already here") }
        if failed > 0 { parts.append("\(failed) couldn't play") }
        if lyrics > 0 { parts.append("\(lyrics) lyric \(lyrics == 1 ? "file" : "files")") }
        return parts.joined(separator:" · ")
    }
}

// A deliberately small HTTP/1.1 server: one request per connection, Content-Length bodies only, streamed to disk.
private final class FailureBox: @unchecked Sendable { var error: Error? }
final class LocalUploadServer: @unchecked Sendable {
    // the same file types as MyMusic (kept here so the network queue never touches main-actor state)
    static let audioTypes: Set<String> = ["mp3","m4a","aac","wav","aif","aiff","aifc","flac","alac","caf","mp4","m4b","3gp","amr"]
    static let lyricTypes: Set<String> = ["lrc","txt"]
    enum Event { case started(String), file(URL), rejected(String), done, tooManyTries }
    var events: ((Event) -> Void)?
    var report: [String:Int] = [:] { didSet { lock.lock(); reportCopy = report; lock.unlock() } }
    private var reportCopy: [String:Int] = [:]
    private let lock = NSLock()
    private let code: String
    private var listener: NWListener?
    private let queue = DispatchQueue(label:"brew.wifi")
    private var wrongTries = 0
    static let maxFile: Int64 = 2_000_000_000

    init(code:String) { self.code = code }

    static func newCode() -> String {
        let letters = Array("abcdefghjkmnpqrstuvwxyz23456789")
        return String((0..<8).map { _ in letters[Int.random(in:0..<letters.count)] })
    }

    /// (build 39) Answers once, on the server's own queue: the port it listens on, or why it can't. Port 8765 first
    /// (the address stays the same from one time to the next); if that one is still taken or doesn't come up within
    /// 4 seconds, any free port.
    func start(_ done:@escaping @Sendable (Result<UInt16,Error>) -> Void) { open(fixed:true,done) }
    private func open(fixed:Bool,_ done:@escaping @Sendable (Result<UInt16,Error>) -> Void) {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wifi          // never mobile data
        params.allowLocalEndpointReuse = true
        let made: NWListener?
        if fixed, let port = NWEndpoint.Port(rawValue:8765) { made = try? NWListener(using:params,on:port) }
        else { made = try? NWListener(using:params) }
        guard let l = made else {
            if fixed { open(fixed:false,done) } else { done(.failure(URLError(.cannotConnectToHost))) }
            return
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        let once = FirstCallOnly()
        l.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                guard once.take() else { return }
                if let port = l.port?.rawValue { self?.listener = l; done(.success(port)) }
                else { l.cancel(); done(.failure(URLError(.cannotConnectToHost))) }
            case .failed(let e):
                guard once.take() else { return }
                l.cancel()
                if fixed, let self { self.open(fixed:false,done) } else { done(.failure(e)) }
            default: break
            }
        }
        l.start(queue:queue)
        queue.asyncAfter(deadline:.now() + 4) { [weak self] in
            guard once.take() else { return }
            l.cancel()
            if fixed, let self { self.open(fixed:false,done) } else { done(.failure(URLError(.timedOut))) }
        }
    }
    func stop() { listener?.cancel(); listener = nil }

    // ---------------- one connection ----------------
    private func accept(_ c:NWConnection) {
        let conn = Conn(c,server:self)
        c.start(queue:queue)
        conn.read()
    }

    final class Conn {
        let c: NWConnection
        unowned let server: LocalUploadServer
        var head = Data()
        var method = "", path = ""
        var length: Int64 = 0, got: Int64 = 0
        var out: FileHandle?, target: URL?
        var headerDone = false
        init(_ c:NWConnection,server:LocalUploadServer) { self.c = c; self.server = server }

        func read() {
            c.receive(minimumIncompleteLength:1,maximumLength:1 << 20) { [self] data,_,done,error in
                if let data, !data.isEmpty { take(data) }
                if error != nil || (done && !finished) { abort(); return }
                if !finished { read() }
            }
        }
        var finished = false
        func take(_ data:Data) {
            if headerDone { body(data); return }
            head.append(data)
            guard let end = head.range(of:Data("\r\n\r\n".utf8)) else {
                if head.count > 16_384 { reply(431,"Header too large") }
                return
            }
            let text = String(decoding:head[..<end.lowerBound],as:UTF8.self)
            let rest = head[end.upperBound...]
            headerDone = true
            let lines = text.components(separatedBy:"\r\n")
            let first = lines.first?.split(separator:" ") ?? []
            guard first.count >= 2 else { reply(400,"Bad request"); return }
            method = String(first[0]); path = String(first[1])
            for line in lines.dropFirst() {
                let parts = line.split(separator:":",maxSplits:1)
                if parts.count == 2, parts[0].lowercased() == "content-length" { length = Int64(parts[1].trimmingCharacters(in:.whitespaces)) ?? -1 }
            }
            route(Data(rest))
        }
        func route(_ rest:Data) {
            let comps = URLComponents(string:path)
            let parts = (comps?.path ?? "").split(separator:"/").map(String.init)
            guard parts.first == server.code else {
                server.wrongTries += 1
                if server.wrongTries > 30 { server.events?(.tooManyTries) }
                reply(404,"Not found"); return
            }
            let action = parts.count > 1 ? parts[1] : ""
            switch (method,action) {
            case ("GET",""): reply(200,LocalUploadServer.page,type:"text/html; charset=utf-8")
            case ("GET","status"):
                server.lock.lock(); let r = server.reportCopy; server.lock.unlock()
                let json = (try? JSONSerialization.data(withJSONObject:r)).map { String(decoding:$0,as:UTF8.self) } ?? "{}"
                reply(200,json,type:"application/json")
            case ("POST","done"): server.events?(.done); reply(200,"{\"ok\":true}",type:"application/json")
            case ("PUT","up"):
                let raw = comps?.queryItems?.first(where: { $0.name == "n" })?.value ?? ""
                guard let name = LocalUploadServer.cleanName(raw) else { reply(415,"Only music files (MP3, M4A, FLAC, WAV, AIFF…) and .lrc/.txt lyrics"); return }
                guard length > 0, length <= LocalUploadServer.maxFile else { reply(413,"Files up to 2 GB"); return }
                if let free = LocalUploadServer.freeSpace(), free < length + 200_000_000 { reply(507,"This iPhone is almost full"); server.events?(.rejected("This iPhone is almost full.")); return }
                let dir = WiFiReceiver.staging.appendingPathComponent(UUID().uuidString,isDirectory:true)
                do {
                    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
                    let url = dir.appendingPathComponent(name)
                    FileManager.default.createFile(atPath:url.path,contents:nil)
                    out = try FileHandle(forWritingTo:url); target = url
                } catch { reply(500,"Couldn't save the file"); return }
                server.events?(.started(name))
                if !rest.isEmpty { body(rest) }
            default: reply(404,"Not found")
            }
        }
        func body(_ data:Data) {
            guard let out else { return }
            let take = data.prefix(Int(min(Int64(data.count),length - got)))
            do { try out.write(contentsOf:take) } catch { abort(); return }
            got += Int64(take.count)
            if got >= length {
                try? out.close(); self.out = nil
                if let target { server.events?(.file(target)) }
                target = nil
                reply(200,"{\"ok\":true}",type:"application/json")
            }
        }
        func abort() {
            try? out?.close(); out = nil
            if let target { try? FileManager.default.removeItem(at:target.deletingLastPathComponent()) }
            target = nil
            finished = true
            c.cancel()
        }
        func reply(_ status:Int,_ text:String,type:String = "text/plain; charset=utf-8") {
            guard !finished else { return }
            finished = true
            let body = Data(text.utf8)
            let reason = [200:"OK",400:"Bad Request",404:"Not Found",413:"Payload Too Large",415:"Unsupported Media Type",431:"Request Header Fields Too Large",500:"Internal Server Error",507:"Insufficient Storage"][status] ?? "OK"
            let head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
            c.send(content:Data(head.utf8) + body,completion:.contentProcessed { [c] _ in c.cancel() })
            if out != nil { try? out?.close(); out = nil; if let target { try? FileManager.default.removeItem(at:target.deletingLastPathComponent()) }; target = nil }
        }
    }

    // ---------------- helpers ----------------
    static func cleanName(_ raw:String) -> String? {
        var name = (raw as NSString).lastPathComponent
        name = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && $0 != "/" && $0 != "\\" && $0 != ":" })
        name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.count > 180 { let ext = (name as NSString).pathExtension; name = String(name.prefix(170)) + "." + ext }
        let ext = (name as NSString).pathExtension.lowercased()
        guard !name.isEmpty, audioTypes.contains(ext) || lyricTypes.contains(ext) else { return nil }
        return name
    }
    static func freeSpace() -> Int64? {
        let values = try? URL(fileURLWithPath:NSHomeDirectory()).resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
    static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for p in sequence(first:first,next:{ $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let sa = i.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), String(cString:i.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating:0,count:Int(NI_MAXHOST))
            if getnameinfo(sa,socklen_t(sa.pointee.sa_len),&host,socklen_t(host.count),nil,0,NI_NUMERICHOST) == 0 { return String(cString:host) }
        }
        return nil
    }

    // the page the computer's browser shows (no outside scripts, fonts or images)
    static let page = #"""
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Send music to Brew</title>
<style>
:root{color-scheme:dark}body{margin:0;font:16px/1.45 system-ui,-apple-system,Segoe UI,sans-serif;background:#1f1410;color:#f5e6d8;display:flex;justify-content:center}
main{width:min(720px,92vw);padding:40px 0}h1{font-size:30px;margin:0 0 6px}p{color:#cdb4a0;margin:0 0 18px}
#drop{border:3px dashed #ff7fb5;border-radius:22px;padding:48px 20px;text-align:center;background:#2b1c16;cursor:pointer;transition:.15s}
#drop.on{background:#3a2219;transform:scale(1.01)}#drop b{font-size:20px;color:#ff7fb5}
.btns{display:flex;gap:10px;justify-content:center;margin-top:14px;flex-wrap:wrap}button{font:inherit;font-weight:700;border:0;border-radius:99px;padding:10px 18px;background:#ff7fb5;color:#1f1410;cursor:pointer}
button.o{background:transparent;color:#ff7fb5;border:2px solid #ff7fb5}#sum{margin:22px 0 8px;font-weight:700}
.bar{height:10px;background:#3a2a22;border-radius:9px;overflow:hidden}.bar i{display:block;height:100%;width:0;background:#ff7fb5;transition:width .2s}
ul{list-style:none;padding:0;margin:14px 0;max-height:46vh;overflow:auto}li{display:flex;gap:10px;padding:6px 2px;border-bottom:1px solid #3a2a22;font-size:14px}li span{flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}li em{font-style:normal;color:#cdb4a0}li.ok em{color:#9be29b}li.bad em{color:#ff8f8f}
small{color:#a48c7a}
</style></head><body><main>
<h1>Send music to Brew 🐻</h1><p>Drop songs, albums or whole folders here. They go straight to the iPhone over your Wi-Fi. Add .lrc files with the same name and the lyrics follow. Keep Brew open on the iPhone until it's done.</p>
<div id="drop"><b>Drop music here</b><br><small>MP3 · M4A · AAC · FLAC · ALAC · WAV · AIFF · .lrc</small>
<div class="btns"><button id="pf">Choose files</button><button class="o" id="pd">Choose a folder</button></div></div>
<input id="f" type="file" multiple hidden><input id="d" type="file" webkitdirectory multiple hidden>
<div id="sum"></div><div class="bar"><i id="bar"></i></div><ul id="list"></ul>
<small>Nothing is uploaded to the internet. Your originals stay on this computer.</small>
<script>
const OK=/\.(mp3|m4a|aac|wav|aif|aiff|aifc|flac|alac|caf|mp4|m4b|3gp|amr|lrc|txt)$/i;
const q=[],list=document.getElementById('list'),sum=document.getElementById('sum'),bar=document.getElementById('bar');
let done=0,bad=0,total=0,bytes=0,sent=0,busy=false;
function add(files){for(const f of files){if(!OK.test(f.name))continue;const li=document.createElement('li');li.innerHTML='<span></span><em>waiting</em>';li.firstChild.textContent=f.webkitRelativePath||f.name;list.appendChild(li);q.push([f,li]);total++;bytes+=f.size}paint();if(!busy)next()}
function paint(){sum.textContent=total?`${done} of ${total} sent${bad?` · ${bad} failed`:''} · ${(sent/1e6).toFixed(0)} of ${(bytes/1e6).toFixed(0)} MB`:'';bar.style.width=(bytes?sent/bytes*100:0)+'%'}
function next(){const it=q.shift();if(!it){busy=false;fetch('done',{method:'POST'}).then(poll);return}busy=true;const [f,li]=it;li.lastChild.textContent='sending';
 const x=new XMLHttpRequest();let last=0;x.open('PUT','up?n='+encodeURIComponent(f.name));
 x.upload.onprogress=e=>{sent+=e.loaded-last;last=e.loaded;paint()};
 x.onload=()=>{sent+=f.size-last;if(x.status===200){done++;li.className='ok';li.lastChild.textContent='sent'}else{bad++;li.className='bad';li.lastChild.textContent=x.responseText||('error '+x.status)}paint();next()};
 x.onerror=()=>{sent-=last;paint();const n=(it[2]||0)+1;if(n<=4){it[2]=n;li.lastChild.textContent='connection lost, trying again ('+n+' of 4)';setTimeout(()=>{q.unshift(it);next()},n*2000)}else{bad++;sent+=f.size;li.className='bad';li.lastChild.textContent='connection lost: is Brew still open on the iPhone, on this screen?';paint();next()}};
 x.send(f)}
async function poll(){try{const r=await (await fetch('status')).json();if(r.received!=null)sum.textContent=`${r.added||0} added to Brew · ${r.same||0} already there${r.failed?` · ${r.failed} couldn't play`:''}${r.lyrics?` · ${r.lyrics} lyrics`:''}`;if(r.busy)setTimeout(poll,1500)}catch{}}
async function walk(entry,out){if(entry.isFile){out.push(await new Promise(r=>entry.file(r)));return}if(entry.isDirectory){const rd=entry.createReader();let batch;do{batch=await new Promise(r=>rd.readEntries(r));for(const e of batch)await walk(e,out)}while(batch.length)}}
const drop=document.getElementById('drop');
drop.addEventListener('dragover',e=>{e.preventDefault();drop.classList.add('on')});drop.addEventListener('dragleave',()=>drop.classList.remove('on'));
drop.addEventListener('drop',async e=>{e.preventDefault();drop.classList.remove('on');const out=[];const items=[...e.dataTransfer.items].map(i=>i.webkitGetAsEntry&&i.webkitGetAsEntry()).filter(Boolean);if(items.length){for(const it of items)await walk(it,out);add(out)}else add(e.dataTransfer.files)});
document.getElementById('pf').onclick=e=>{e.stopPropagation();document.getElementById('f').click()};
document.getElementById('pd').onclick=e=>{e.stopPropagation();document.getElementById('d').click()};
document.getElementById('f').onchange=e=>add(e.target.files);document.getElementById('d').onchange=e=>add(e.target.files);
</script></main></body></html>
"""#
}

// The sheet in Settings / Add music
struct WiFiReceiveSheet: View {
    @EnvironmentObject var p: Player
    @ObservedObject private var wifi = WiFiReceiver.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    if wifi.address == nil, let problem = wifi.problem {
                        // (build 35) no Wi-Fi (mobile data only): say so plainly instead of an empty "open this address"
                        // (build 39) "isn't on Wi-Fi" only when that is the reason; anything else says what went wrong
                        VStack(alignment:.leading,spacing:10) {
                            Label(wifi.noWiFi ? "This iPhone isn't on Wi-Fi" : "Copy from computer couldn't start",systemImage:wifi.noWiFi ? "wifi.slash" : "exclamationmark.triangle").font(.brew(18,"ExtraBold")).foregroundStyle(Color.rose)
                            Text(wifi.noWiFi ? "Copying from your computer only works over Wi-Fi, not over mobile data. Connect this iPhone to the same Wi-Fi as your computer, then tap Try again." : problem + " Then tap Try again.").font(.brew(14)).foregroundStyle(Color.cream)
                            Button { wifi.start() } label: {
                                Text("Try again").font(.brew(15,"ExtraBold")).foregroundStyle(Color.ink).frame(maxWidth:.infinity).padding(.vertical,11).background(Color.rose,in:Capsule()).contentShape(Capsule())
                            }.buttonStyle(BrewPress())
                        }.padding().frame(maxWidth:.infinity,alignment:.leading).background(Color.mocha,in:RoundedRectangle(cornerRadius:14))
                    } else {
                        Text("On your computer, open this address in a web browser (Chrome, Edge, Firefox, Safari):").font(.brew(15)).foregroundStyle(Color.latte)
                    }
                    if let address = wifi.address {
                        Text(address).font(.system(size:22,weight:.bold,design:.monospaced)).foregroundStyle(Color.rose).textSelection(.enabled)
                            .padding().frame(maxWidth:.infinity).background(Color.mocha,in:RoundedRectangle(cornerRadius:14))
                        Text("Then drop songs, albums or folders onto the page. Keep Brew open on this screen until it's done: iPhones pause transfers in the background.")
                            .font(.brew(14)).foregroundStyle(Color.latte)
                    } else if wifi.problem == nil {
                        ProgressView().tint(Color.rose).frame(maxWidth:.infinity)
                    }
                    if !wifi.current.isEmpty || wifi.received > 0 {
                        VStack(alignment:.leading,spacing:4) {
                            Text(wifi.summary).font(.brew(15,"Bold"))
                            // (build 40) where they went
                            Text("They are in Brew now: Home and Search show them. The files are in the Files app under On My iPhone → Brew → Brew Music, and Settings shows how much space your music takes. Your originals stay on the computer.")
                                .font(.brew(13)).foregroundStyle(Color.latte).fixedSize(horizontal:false,vertical:true)
                            if !wifi.current.isEmpty { Text("Last: " + wifi.current).font(.brew(13)).foregroundStyle(Color.latte).lineLimit(1) }
                        }
                    }
                    if let problem = wifi.problem, wifi.address != nil { Text(problem).font(.brew(14,"Bold")).foregroundStyle(Color.rose) }
                    Text("Both devices must be on the same Wi-Fi. Guest networks often keep devices apart: use your main network. Nothing goes over the internet and no account is needed for the copy.")
                        .font(.brew(13)).foregroundStyle(Color.latte)
                }.padding()
            }
            .background(Color.roast.ignoresSafeArea())
            .navigationTitle("Copy from computer").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear {
            let player = p
            wifi.onImported = { [weak player] in player?.applyOwn() }
            wifi.start()
        }
        .onDisappear {
            wifi.stop()
            if wifi.received > 0 { p.note(wifi.summary) }
        }
    }
}
