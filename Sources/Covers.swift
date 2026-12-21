import SwiftUI
import ImageIO
import CryptoKit

// (1.0.1) Covers on screen. AsyncImage read and decoded a cover again every time a row scrolled back into view. Brew now
// keeps the decoded, right-sized pictures in memory (the system empties it when memory gets tight) and draws a known cover
// in the same frame, without a flash.
@MainActor final class CoverStore {
    static let shared = CoverStore()
    private let cache = NSCache<NSString,UIImage>()
    private var running = [String:Task<UIImage?,Never>]()
    private init() { cache.totalCostLimit = 70 * 1024 * 1024 }
    private static func key(_ url:URL,_ edge:Int) -> String { "\(edge)|\(url.absoluteString)" }
    func ready(_ url:URL,_ edge:Int) -> UIImage? { cache.object(forKey:Self.key(url,edge) as NSString) }
    func drop() { cache.removeAllObjects() }
    func load(_ url:URL,_ edge:Int) async -> UIImage? {
        let key = Self.key(url,edge)
        if let hit = cache.object(forKey:key as NSString) { return hit }
        if let task = running[key] { return await task.value }
        let task = Task.detached(priority:.userInitiated) { () -> UIImage? in
            let source:CGImageSource?
            if url.isFileURL { source = CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary) }
            else {
                var req = URLRequest(url:url); req.timeoutInterval = 20
                guard let (data,res) = try? await URLSession.shared.data(for:req), (res as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                source = CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary)
            }
            guard let source, let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:edge,kCGImageSourceShouldCacheImmediately:true] as CFDictionary) else { return nil }
            return UIImage(cgImage:cg)
        }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image { cache.setObject(image,forKey:key as NSString,cost:Int(image.size.width * image.size.height * image.scale * image.scale) * 4) }
        return image
    }
}
struct CoverPicture<Blank:View>:View {
    let url:URL?
    var edge = 400
    @ViewBuilder let blank:() -> Blank
    @State private var image:UIImage?
    @State private var shown:URL?
    init(url:URL?,edge:Int = 400,@ViewBuilder blank:@escaping () -> Blank) {
        self.url = url; self.edge = edge; self.blank = blank
        let hit = url.flatMap { CoverStore.shared.ready($0,edge) }
        _image = State(initialValue:hit); _shown = State(initialValue:hit == nil ? nil : url)
    }
    var body:some View {
        ZStack {
            if let image, shown == url { Image(uiImage:image).resizable().scaledToFill().transition(.opacity) } else { blank() }
        }
        .task(id:url) {
            guard let url else { image = nil; shown = nil; return }
            if shown == url { return }
            if let hit = CoverStore.shared.ready(url,edge) { image = hit; shown = url; return }
            guard let got = await CoverStore.shared.load(url,edge), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration:0.16)) { image = got; shown = url }
        }
    }
}

// (1.0.1) The same picture is kept once. When a song brings a cover Brew already has (the same file, or the same picture
// in another size or quality), the song simply uses the one that's there.
struct CoverPrint:Codable,Equatable {
    var sha:String
    var look:[UInt8]      // the picture shrunk to 16 × 16, colours only
    var ratio:Double      // width / height
    /// The same picture? Tiny differences come from saving it again; a sticker or other text changes at least one spot clearly.
    func same(_ o:CoverPrint) -> Bool {
        if sha == o.sha { return true }
        guard look.count == 768, o.look.count == 768, abs(ratio - o.ratio) < 0.02 else { return false }
        var total = 0, worst = 0
        for i in 0..<768 { let d = abs(Int(look[i]) - Int(o.look[i])); total += d; if d > worst { worst = d } }
        guard total <= 768 * 2 && worst <= 14 else { return false }
        // an almost empty picture (one flat colour) says too little: only the same file counts there
        let lo = look.min() ?? 0, hi = look.max() ?? 0
        return hi - lo > 40
    }
    static func make(_ data:Data) -> CoverPrint? {
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                  kCGImageSourceThumbnailMaxPixelSize:256] as CFDictionary) else { return nil }
        var px = [UInt8](repeating:0,count:16 * 16 * 4)
        let ok = px.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data:raw.baseAddress,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,space:CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(cg,in:CGRect(x:0,y:0,width:16,height:16)); return true
        }
        guard ok else { return nil }
        var look = [UInt8](); look.reserveCapacity(768)
        for i in 0..<256 { look.append(px[i*4]); look.append(px[i*4+1]); look.append(px[i*4+2]) }
        let sha = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
        return CoverPrint(sha:sha,look:look,ratio:Double(cg.width) / Double(max(1,cg.height)))
    }
}
/// What every cover on this iPhone looks like: key → print, in a small file next to the covers.
actor CoverPrints {
    static let shared = CoverPrints()
    private var map:[String:CoverPrint]?
    private var file:URL { MyMusic.folder.appendingPathComponent("cover-prints.json") }
    private func all() -> [String:CoverPrint] {
        if let map { return map }
        let m = (try? Data(contentsOf:file)).flatMap { try? JSONDecoder().decode([String:CoverPrint].self,from:$0) } ?? [:]
        map = m; return m
    }
    /// a cover already here that is this picture (only keys whose file still exists)
    func find(_ print:CoverPrint) -> String? {
        for (key,p) in all() where p.same(print) {
            if let url = BrewFiles.coverURL(key,large:true), FileManager.default.fileExists(atPath:url.path) { return key }
        }
        return nil
    }
    func keep(_ key:String,_ print:CoverPrint) { var m = all(); m[key] = print; map = m; save() }
    /// covers saved before 1.0.1 get their print from the stored picture; returns which keys show the same picture (copy → the one to keep)
    func twins(_ keys:[String]) -> [String:String] {
        var m = all(); let live = Set(keys)
        for k in m.keys where !live.contains(k) { m[k] = nil }
        for k in keys where m[k] == nil {
            autoreleasepool { if let url = BrewFiles.coverURL(k,large:true), let d = try? Data(contentsOf:url), let p = CoverPrint.make(d) { m[k] = p } }
        }
        map = m; save()
        var kept = [(String,CoverPrint)](), out = [String:String]()
        for k in keys { guard let p = m[k] else { continue }
            if let hit = kept.first(where:{ $0.1.same(p) }) { out[k] = hit.0 } else { kept.append((k,p)) } }
        return out
    }
    private func save() { if let map, let d = try? JSONEncoder().encode(map) { try? d.write(to:file,options:.atomic) } }
}
