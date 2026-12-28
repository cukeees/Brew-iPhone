import SwiftUI

// (1.1) How a profile looks: banner, two colours, a frame around the picture, the way the name is written, a mood.
// The same names and numbers as Brew on the computer and cukees.com (profile-look.js); the server checks every value.
struct BrewLookData:Codable,Equatable {
    var banner = "waves"
    var tint2:String? = nil
    var frame = "none"
    var font = "normal"
    var mood = ""
    var hide:[String] = []
    init() { }
    init(from decoder:Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        let b = (try? c.decode(String.self,forKey:.banner)) ?? "waves"; banner = b == "photo" || ProfileArt.banners.contains { $0.0 == b } ? b : "waves"
        tint2 = try? c.decode(String.self,forKey:.tint2)
        let f = (try? c.decode(String.self,forKey:.frame)) ?? "none"; frame = ProfileArt.frames.contains { $0.0 == f } ? f : "none"
        let n = (try? c.decode(String.self,forKey:.font)) ?? "normal"; font = ProfileArt.fonts.contains { $0.0 == n } ? n : "normal"
        mood = (try? c.decode(String.self,forKey:.mood)) ?? ""
        hide = (try? c.decode([String].self,forKey:.hide)) ?? []
    }
}

enum ProfileArt {
    static let banners = [("waves","Waves"),("gradient","Plain"),("stars","Night sky"),("hearts","Hearts"),("cookies","Cookies"),("bubbles","Bubbles"),("vinyl","Record"),("rain","Rain"),("petals","Petals"),("cover","Song cover")]
    static let frames = [("none","None"),("ring","Ring"),("ears","Ears"),("flower","Flower"),("cookie","Cookie"),("headphones","Headphones"),("crown","Crown"),("halo","Halo"),("sparkles","Sparkles")]
    static let fonts = [("normal","Brew"),("round","Bubbly"),("serif","Storybook"),("type","Typewriter")]
    static let lists = [("songs","Top songs"),("artists","Top artists"),("albums","Top albums")]
    static let tints = ["#ff8fbb","#ff6f91","#ff9d5c","#ffc23d","#a8e07a","#4fd6b0","#3df0ff","#7fa8ff","#c9a0ff","#f2f2f2"]
    static let deep = ["#5a2140","#5a2b1a","#6b4a12","#1f4d33","#12404a","#1b2f6b","#3a2a7a","#2a1810"]
    static let moods = ["🌙 up too late","📚 studying","☕ first coffee","🎧 on repeat","🍪 baking","💤 back soon"]
    static func rgb(_ hex:String?) -> (Double,Double,Double)? {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(),radix:16) else { return nil }
        return (Double(v >> 16 & 255) / 255,Double(v >> 8 & 255) / 255,Double(v & 255) / 255)
    }
    static func color(_ hex:String) -> Color { let c = rgb(hex) ?? (1,0.56,0.73); return Color(red:c.0,green:c.1,blue:c.2) }
    /// nobody picked a colour: one that goes with the name (the same one as on the computer)
    static func auto(_ name:String) -> String {
        var h:UInt32 = 7
        for u in name.unicodeScalars { h = h &* 31 &+ u.value }
        return tints[Int(h % UInt32(tints.count - 1))]
    }
    static func colours(_ name:String,_ tint:String?,_ look:BrewLookData) -> (Color,Color) {
        let first = rgb(tint) != nil ? tint! : auto(name)
        if let two = look.tint2, rgb(two) != nil { return (color(first),color(two)) }
        let a = rgb(first) ?? (1,0.56,0.73), b = (42.0 / 255,20.0 / 255,24.0 / 255), k = 0.62
        return (color(first),Color(red:a.0 * (1 - k) + b.0 * k,green:a.1 * (1 - k) + b.1 * k,blue:a.2 * (1 - k) + b.2 * k))
    }
    /// the same little random numbers as on the computer, so a banner is the same picture everywhere
    struct Dice { var s:Int32
        mutating func next() -> Double { s ^= s << 13; s ^= Int32(bitPattern:UInt32(bitPattern:s) >> 17); s ^= s << 5; return Double(UInt32(bitPattern:s)) / 4294967296 } }
    static func font(_ kind:String,_ size:CGFloat) -> Font {
        switch kind {
        case "round": return .custom("BagelFatOne-Regular",size:size * 0.98)
        case "serif": return .system(size:size,weight:.bold,design:.serif).italic()
        case "type": return .system(size:size * 0.92,weight:.bold,design:.monospaced)
        default: return .brew(size,"ExtraBold")
        }
    }
}

/// The banner, drawn once into a 1000 × 220 picture and scaled: nothing moves, so a list of friends stays light.
struct ProfileBanner:View {
    let name:String, tint:String?, look:BrewLookData
    var cover:URL? = nil
    var id:Int? = nil; var bn:Int? = nil // (1.2) their own banner picture
    private var photo:URL? { guard let id, let bn, bn > 0 else { return nil }; return URL(string:"/api/social/banner/\(id)?v=\(bn)",relativeTo:API.root)?.absoluteURL }
    var body:some View {
        let c = ProfileArt.colours(name,tint,look)
        let kind = look.banner == "cover" && cover == nil || look.banner == "photo" ? "gradient" : look.banner
        ZStack {
            LinearGradient(colors:[c.0,c.1],startPoint:.topLeading,endPoint:.bottomTrailing)
            if kind == "cover" { CoverPicture(url:cover,edge:500) { Color.clear }.overlay(LinearGradient(colors:[.black.opacity(0.1),.black.opacity(0.4)],startPoint:.top,endPoint:.bottom)) }
            else { Canvas { x,size in draw(&x,size,kind,c.0) } }
            if look.banner == "photo", let photo { GeometryReader { g in AsyncImage(url:photo) { $0.resizable().scaledToFill() } placeholder: { Color.clear }.frame(width:g.size.width,height:g.size.height).clipped() } }
        }.clipped().accessibilityHidden(true)
    }
    private func draw(_ x:inout GraphicsContext,_ size:CGSize,_ kind:String,_ a:Color) {
        let k = max(size.width / 1000,size.height / 220)
        x.translateBy(x:(size.width - 1000 * k) / 2,y:(size.height - 220 * k) / 2); x.scaleBy(x:k,y:k)
        func dot(_ cx:Double,_ cy:Double,_ r:Double) -> Path { Path(ellipseIn:CGRect(x:cx - r,y:cy - r,width:r * 2,height:r * 2)) }
        let white = { (o:Double) in GraphicsContext.Shading.color(Color.white.opacity(o)) }
        func heart(_ s:Double) -> Path { var p = Path(); p.move(to:CGPoint(x:0,y:7 * s)); p.addCurve(to:CGPoint(x:0,y:-4 * s),control1:CGPoint(x:-11 * s,y:-1 * s),control2:CGPoint(x:-7 * s,y:-9 * s)); p.addCurve(to:CGPoint(x:0,y:7 * s),control1:CGPoint(x:7 * s,y:-9 * s),control2:CGPoint(x:11 * s,y:-1 * s)); p.closeSubpath(); return p }
        func placed(_ p:Path,_ cx:Double,_ cy:Double,_ turn:Double) -> Path { p.applying(CGAffineTransform(translationX:cx,y:cy).rotated(by:turn * .pi / 180)) }
        switch kind {
        case "waves":
            for (y,up,o) in [(150.0,-50.0,0.16),(178.0,42.0,0.22)] {
                var p = Path(); p.move(to:CGPoint(x:0,y:y))
                for i in 0..<4 { let from = Double(i) * 250; p.addQuadCurve(to:CGPoint(x:from + 250,y:y),control:CGPoint(x:from + 125,y:y + (i % 2 == 0 ? up : -up))) }
                p.addLine(to:CGPoint(x:1000,y:280)); p.addLine(to:CGPoint(x:0,y:280)); p.closeSubpath(); x.fill(p,with:white(o))
            }
        case "gradient":
            for from in [620.0,820.0] { var p = Path(); p.move(to:CGPoint(x:from,y:-40)); p.addLine(to:CGPoint(x:1040,y:-40)); p.addLine(to:CGPoint(x:1040,y:300)); p.addLine(to:CGPoint(x:from - 200,y:300)); p.closeSubpath(); x.fill(p,with:white(0.07)) }
        case "stars":
            var r = ProfileArt.Dice(s:77); for _ in 0..<64 { _ = r.next(); let cx = r.next() * 1000, cy = r.next() * 210, s = 0.8 + r.next() * 2; x.fill(dot(cx,cy,s),with:white(0.35 + r.next() * 0.6)) }
            var moon = Path(); moon.addArc(center:CGPoint(x:850,y:82),radius:40,startAngle:.degrees(0),endAngle:.degrees(360),clockwise:false); x.fill(moon,with:.color(Color(red:1,green:0.96,blue:0.85))); x.fill(dot(868,68,34),with:.color(a.opacity(0.85)))
        case "hearts":
            var r = ProfileArt.Dice(s:31); for _ in 0..<30 { let s = 1 + r.next() * 3.4; _ = r.next(); let cx = r.next() * 1000, cy = r.next() * 220, t = r.next() * 50 - 25; x.fill(placed(heart(s),cx,cy,t),with:white(0.12 + r.next() * 0.3)) }
        case "cookies":
            var r = ProfileArt.Dice(s:53); let chip = GraphicsContext.Shading.color(Color(red:0.35,green:0.2,blue:0.125))
            for _ in 0..<17 { let s = 0.6 + r.next() * 1.15; _ = r.next(); let cx = r.next() * 1000, cy = r.next() * 220, t = r.next() * 360
                x.fill(dot(cx,cy,24 * s),with:.color(Color(red:0.85,green:0.63,blue:0.4)))
                for (dx,dy,q) in [(-9.0,-7.0,4.4),(8.0,-10.0,3.4),(10.0,7.0,4.6),(-6.0,10.0,3.6)] { let g = t * .pi / 180; x.fill(dot(cx + (dx * cos(g) - dy * sin(g)) * s,cy + (dx * sin(g) + dy * cos(g)) * s,q * s),with:chip) } }
        case "bubbles":
            var r = ProfileArt.Dice(s:11); for _ in 0..<26 { let s = 7 + r.next() * 40, cx = r.next() * 1000, cy = r.next() * 230; _ = r.next(); x.fill(dot(cx,cy,s),with:white(0.12)); x.stroke(dot(cx,cy,s),with:white(0.4),lineWidth:1.6); x.fill(dot(cx - s * 0.36,cy - s * 0.38,s * 0.15),with:white(0.7)) }
        case "vinyl":
            x.fill(dot(800,118,196),with:.color(Color(red:0.07,green:0.047,blue:0.043).opacity(0.92))); for q in [182.0,164,146,128,110,92] { x.stroke(dot(800,118,q),with:white(0.13),lineWidth:1.4) }
            x.fill(dot(800,118,70),with:.color(a)); x.stroke(dot(800,118,70),with:white(0.35),lineWidth:2); x.fill(placed(heart(2),800,82,0),with:white(0.85)); x.fill(dot(800,118,8),with:.color(Color(red:0.07,green:0.047,blue:0.043)))
        case "rain":
            var r = ProfileArt.Dice(s:19); for _ in 0..<80 { let px = r.next() * 1060, py = r.next() * 440 - 220, l = 12 + r.next() * 26; var p = Path(); p.move(to:CGPoint(x:px,y:py)); p.addLine(to:CGPoint(x:px - l * 0.28,y:py + l)); let w = 1 + r.next() * 1.6; x.stroke(p,with:white(0.16 + r.next() * 0.36),style:StrokeStyle(lineWidth:w,lineCap:.round)) }
        case "petals":
            var r = ProfileArt.Dice(s:41); for i in 0..<34 { _ = r.next(); let cx = r.next() * 1000, cy = r.next() * 220, t = r.next() * 360, s = 0.5 + r.next() * 0.9; var p = Path(); p.move(to:.zero); p.addCurve(to:CGPoint(x:30 * s,y:0),control1:CGPoint(x:10 * s,y:-14 * s),control2:CGPoint(x:26 * s,y:-12 * s)); p.addCurve(to:.zero,control1:CGPoint(x:26 * s,y:12 * s),control2:CGPoint(x:10 * s,y:14 * s)); x.fill(placed(p,cx,cy,t),with:.color((i % 2 == 1 ? Color.white : Color(red:1,green:0.85,blue:0.91)).opacity(0.25 + r.next() * 0.4))) }
        default: break
        }
    }
}

/// The picture with its frame. The picture is the circle of 100 in the middle of 160, like on the computer.
struct FramedFace:View {
    let name:String; let animal:String?; let tint:String?; let look:BrewLookData
    var size:CGFloat = 46
    var id:Int? = nil; var av:Int? = nil; var ring = false
    var body:some View {
        let c = ProfileArt.colours(name,tint,look), full = size * 1.6
        ZStack {
            Canvas { x,s in back(&x,s.width / 160,c.0,c.1) }.frame(width:full,height:full)
            Face(name:name,animal:animal,size:size,id:id,av:av,ring:ring && look.frame == "none")
                .background(Color.mocha,in:Circle())
            Canvas { x,s in front(&x,s.width / 160,c.0,c.1) }.frame(width:full,height:full)
        }.frame(width:size,height:size).padding(look.frame == "none" ? 0 : size * 0.18).allowsHitTesting(false).accessibilityHidden(true)
    }
    private func dot(_ cx:Double,_ cy:Double,_ r:Double,_ k:Double) -> Path { Path(ellipseIn:CGRect(x:(cx - r) * k,y:(cy - r) * k,width:r * 2 * k,height:r * 2 * k)) }
    private func back(_ x:inout GraphicsContext,_ k:Double,_ a:Color,_ b:Color) {
        switch look.frame {
        case "ears":
            for cx in [40.0,120] { x.fill(dot(cx,38,21,k),with:.color(a)); x.fill(dot(cx,38,11,k),with:.color(b.opacity(0.75))) }
            x.fill(dot(80,80,56,k),with:.color(a))
        case "flower":
            for i in 0..<9 { let t = Double(i) * 40 * .pi / 180; x.fill(dot(80 + sin(t) * 55,80 - cos(t) * 55,20,k),with:.color(a)); if i % 2 == 0 { x.fill(dot(80 + sin(t) * 55,80 - cos(t) * 55,20,k),with:.color(.white.opacity(0.22))) } }
            x.fill(dot(80,80,54,k),with:.color(b))
        case "cookie":
            x.fill(dot(80,80,66,k),with:.color(Color(red:0.85,green:0.63,blue:0.4)))
            for (cx,cy) in [(24.0,60.0),(20,98),(46,132),(84,140),(122,122),(42,32),(118,36)] { x.fill(dot(cx,cy,5,k),with:.color(Color(red:0.35,green:0.2,blue:0.125))) }
        case "crown","sparkles": x.fill(dot(80,80,54,k),with:.color(a))
        case "halo": x.stroke(Path(ellipseIn:CGRect(x:43 * k,y:6 * k,width:74 * k,height:20 * k)),with:.color(Color(red:1,green:0.91,blue:0.66)),lineWidth:7 * k)
        default: break
        }
    }
    private func front(_ x:inout GraphicsContext,_ k:Double,_ a:Color,_ b:Color) {
        let p = { (px:Double,py:Double) in CGPoint(x:px * k,y:py * k) }
        switch look.frame {
        case "ring":
            x.stroke(dot(80,80,56,k),with:.color(b),lineWidth:7 * k)
            var arc = Path(); arc.addArc(center:p(80,80),radius:56 * k,startAngle:.degrees(-70),endAngle:.degrees(145),clockwise:false); x.stroke(arc,with:.color(a),style:StrokeStyle(lineWidth:7 * k,lineCap:.round))
        case "headphones":
            var band = Path(); band.addArc(center:p(80,80),radius:57 * k,startAngle:.degrees(180),endAngle:.degrees(0),clockwise:false); x.stroke(band,with:.color(b),style:StrokeStyle(lineWidth:11 * k,lineCap:.round))
            for cx in [9.0,126] { x.fill(Path(roundedRect:CGRect(x:cx * k,y:70 * k,width:25 * k,height:42 * k),cornerRadius:12 * k),with:.color(a)) }
        case "crown":
            var c = Path(); c.move(to:p(48,40)); for q in [p(43,6),p(63,21),p(80,-2),p(97,21),p(117,6),p(112,40)] { c.addLine(to:q) }; c.closeSubpath()
            var y = x; y.translateBy(x:80 * k,y:26 * k); y.rotate(by:.degrees(-9)); y.translateBy(x:-80 * k,y:-26 * k); y.fill(c,with:.color(Color(red:1,green:0.81,blue:0.37))); y.stroke(c,with:.color(Color(red:0.85,green:0.6,blue:0.17)),style:StrokeStyle(lineWidth:2.5 * k,lineJoin:.round)); y.fill(dot(80,27,5,k),with:.color(Color(red:1,green:0.44,blue:0.57)))
        case "halo":
            var h = Path(); h.addArc(center:.zero,radius:1,startAngle:.degrees(0),endAngle:.degrees(180),clockwise:false); x.stroke(h.applying(CGAffineTransform(translationX:80 * k,y:16 * k).scaledBy(x:37 * k,y:10 * k)),with:.color(Color(red:1,green:0.84,blue:0.42)),style:StrokeStyle(lineWidth:7 * k,lineCap:.round))
        case "sparkles":
            for (cx,cy,s) in [(132.0,32.0,1.5),(24,48,1.05),(140,104,0.9),(38,128,1.3),(112,10,0.75)] { var t = Path(); let r = 12 * s, n = 2.2 * s; for i in 0..<8 { let g = Double(i) * .pi / 4, q = i % 2 == 0 ? r : n; let at = p(cx + sin(g) * q,cy - cos(g) * q); if i == 0 { t.move(to:at) } else { t.addLine(to:at) } }; t.closeSubpath(); x.fill(t,with:.color(Color(red:1,green:0.96,blue:0.82))) }
        default: break
        }
    }
}

/// Everything about your own look in one sheet, with the result on top.
struct ProfileEditor:View {
    @State var me:SocialData.Me
    let saved:() async -> Void
    @EnvironmentObject var p:Player
    @Environment(\.dismiss) private var dismiss
    @State private var look = BrewLookData()
    @State private var tint:String?
    @State private var bio = ""
    @State private var busy = false
    @State private var error = ""
    @State private var ready = false
    @State private var animal:String?
    @State private var pins = [SocialData.Pin]()
    private var cover:URL? { // the banner "Song cover" shows the first pinned song's cover, when that song is here
        guard let pin = pins.first else { return nil }
        return p.songs.first { $0.title.lowercased() == pin.title.lowercased() && $0.artist.lowercased() == pin.artist.lowercased() }?.art
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    ProfileTop(name:me.username ?? "you",animal:animal,bio:bio,tint:tint,look:look,id:me.id,av:me.av,bn:me.bn,cover:cover)
                    ProfilePictures(me:me,banner:look.banner,useBanner:{ look.banner = "photo" }) { await again() } // (1.2)
                    if (me.av ?? 0) == 0 { part("Animal") { LazyVGrid(columns:[GridItem(.adaptive(minimum:48),spacing:8)],alignment:.leading,spacing:8) { ForEach(animalList,id:\.0) { k,e in
                        Button { animal = k; Haptics.tick() } label: { Text(verbatim:e).font(.system(size:26)).frame(width:48,height:48).background(Color.rose.opacity(animal == k ? 0.3 : 0.1),in:Circle()).overlay(Circle().stroke(Color.rose,lineWidth:animal == k ? 2.5 : 0)) }.buttonStyle(BrewPress()).accessibilityLabel(Text(verbatim:k)).accessibilityAddTraits(animal == k ? .isSelected : [])
                    } } } }
                    part("Banner") { grid(ProfileArt.banners,look.banner) { k in ProfileBanner(name:me.username ?? "",tint:tint,look:with { $0.banner = k },cover:cover).frame(height:46) } pick:{ look.banner = $0 } }
                    part("Colour") { colours(tint,ProfileArt.tints + (me.plus == true ? (me.plusTints ?? []) : [])) { tint = $0 } }
                    part("Second colour") { colours(look.tint2,ProfileArt.deep + ProfileArt.tints) { look.tint2 = $0 } }
                    part("Frame") { grid(ProfileArt.frames,look.frame) { k in FramedFace(name:me.username ?? "?",animal:animal,tint:tint,look:with { $0.frame = k },size:34,id:me.id,av:me.av).frame(maxWidth:.infinity).frame(height:58) } pick:{ look.frame = $0 } }
                    part("Name") { grid(ProfileArt.fonts,look.font) { k in Text("@" + (me.username ?? "")).font(ProfileArt.font(k,15)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth:.infinity).frame(height:44) } pick:{ look.font = $0 } }
                    part("Mood") {
                        TextField("What are you up to?",text:$look.mood).onChange(of:look.mood) { if look.mood.count > 40 { look.mood = String(look.mood.prefix(40)) } }.modifier(BrewField())
                        ScrollView(.horizontal,showsIndicators:false) { HStack(spacing:8) { ForEach(ProfileArt.moods,id:\.self) { m in Button(L(m)) { look.mood = L(m) }.font(.brew(13,"Bold")).foregroundStyle(Color.pale).padding(.horizontal,12).padding(.vertical,8).background(Color.cream.opacity(0.08),in:Capsule()) } } }
                    }
                    part("About you") { TextField("A line or two about you",text:$bio,axis:.vertical).lineLimit(1...3).onChange(of:bio) { if bio.count > 160 { bio = String(bio.prefix(160)) } }.modifier(BrewField()) }
                    part((me.maxPins ?? 1) > 1 ? "Pinned songs" : "Pinned song") { ProfilePins(pins:$pins,most:me.maxPins ?? 1) }
                    part("Lists on your profile") {
                        ForEach(ProfileArt.lists,id:\.0) { k,label in Toggle(L(label),isOn:Binding(get:{ !look.hide.contains(k) },set:{ on in look.hide.removeAll { $0 == k }; if !on { look.hide.append(k) } })) }
                        Text("Lists you switch off are not sent to anyone else.").font(.brew(12.5)).foregroundStyle(Color.latte)
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(Color.rose) }
                }.padding(18).font(.brew(15)).foregroundStyle(Color.cream)
            }
            .background(Color.roast.ignoresSafeArea())
            .navigationTitle("Your profile").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy) }
            }
        }.tint(Color.rose)
        .onAppear { if !ready { ready = true; look = me.look ?? BrewLookData(); tint = me.tint; bio = me.bio; animal = me.animal; pins = me.pins ?? [] } }
    }
    private func with(_ change:(inout BrewLookData) -> Void) -> BrewLookData { var l = look; change(&l); return l }
    private func part<C:View>(_ title:String,@ViewBuilder _ c:() -> C) -> some View { VStack(alignment:.leading,spacing:10) { Text(L(title)).font(.brew(16,"ExtraBold")); c() } }
    private func grid<C:View>(_ list:[(String,String)],_ on:String,@ViewBuilder _ c:@escaping (String) -> C,pick:@escaping (String) -> Void) -> some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) {
            ForEach(list,id:\.0) { k,label in
                Button { pick(k); Haptics.tick() } label: {
                    VStack(spacing:6) { c(k).clipShape(RoundedRectangle(cornerRadius:10,style:.continuous)); Text(L(label)).font(.brew(12,"Bold")).lineLimit(1).minimumScaleFactor(0.7) }
                        .padding(7).background(Color.mocha,in:RoundedRectangle(cornerRadius:14,style:.continuous)).overlay(RoundedRectangle(cornerRadius:14,style:.continuous).stroke(on == k ? Color.rose : .clear,lineWidth:2.5))
                }.buttonStyle(BrewPress()).accessibilityAddTraits(on == k ? .isSelected : [])
            }
        }
    }
    private func colours(_ on:String?,_ list:[String],_ pick:@escaping (String?) -> Void) -> some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:44),spacing:8)],alignment:.leading,spacing:8) {
            Button { pick(nil) } label: { Text("Auto").font(.brew(11,"ExtraBold")).frame(width:40,height:40).background(Color.cream.opacity(0.1),in:Circle()).overlay(Circle().stroke(on == nil ? Color.rose : .clear,lineWidth:3)) }.buttonStyle(BrewPress())
            ForEach(list,id:\.self) { c in Button { pick(c); Haptics.tick() } label: { Circle().fill(ProfileArt.color(c)).frame(width:40,height:40).overlay(Circle().stroke(Color.cream,lineWidth:on == c ? 3 : 0).padding(-2)) }.buttonStyle(BrewPress()).accessibilityLabel(String(format:L("Colour %@"),c)) }
        }
    }
    /// a new picture is up: show it here too
    @MainActor private func again() async { if let d = try? await API.call("/api/social"), let s = try? JSONDecoder().decode(SocialData.self,from:d) { me.av = s.me.av; me.bn = s.me.bn; if (s.me.bn ?? 0) == 0 && look.banner == "photo" { look.banner = "waves" } }; await saved() }
    @MainActor private func save() async {
        busy = true; defer { busy = false }
        let l:[String:Any] = ["banner":look.banner,"tint2":look.tint2 ?? NSNull(),"frame":look.frame,"font":look.font,"mood":look.mood.trimmingCharacters(in:.whitespaces),"hide":look.hide]
        var body:[String:Any] = ["look":l,"tint":tint ?? NSNull(),"bio":bio.trimmingCharacters(in:.whitespacesAndNewlines)]
        if pins != (me.pins ?? []) { body["pins"] = pins.map { ["title":$0.title,"artist":$0.artist] } }
        do {
            if let animal, animal != me.animal { _ = try await API.call("/api/animal",["animal":animal]) }
            _ = try await API.call("/api/social/profile",body,method:"PUT"); Haptics.success(); await saved(); dismiss()
        }
        catch { self.error = error.localizedDescription }
    }
}
struct BrewField:ViewModifier { func body(content:Content) -> some View { content.font(.brew(15)).padding(12).background(Color.mocha,in:RoundedRectangle(cornerRadius:12,style:.continuous)) } }

/// The top of a profile: banner, picture in its frame, name, mood, badges, bio.
struct ProfileTop:View {
    let name:String; let animal:String?; let bio:String; let tint:String?; let look:BrewLookData
    var id:Int? = nil; var av:Int? = nil; var bn:Int? = nil; var cover:URL? = nil; var badges:[String] = []; var line = ""
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            ProfileBanner(name:name,tint:tint,look:look,cover:cover,id:id,bn:bn).frame(height:128)
            HStack(alignment:.bottom,spacing:10) {
                FramedFace(name:name,animal:animal,tint:tint,look:look,size:84,id:id,av:av)
                if !look.mood.isEmpty { Text(verbatim:look.mood).font(.brew(13,"Bold")).foregroundStyle(Color.ink).lineLimit(1).padding(.horizontal,12).padding(.vertical,7).background(Color.pale,in:Capsule()).padding(.bottom,10) }
                Spacer(minLength:0)
            }.padding(.horizontal,14).padding(.top,-46)
            VStack(alignment:.leading,spacing:6) {
                Text(verbatim:"@" + name).font(ProfileArt.font(look.font,26)).lineLimit(1).minimumScaleFactor(0.6)
                BadgeRow(ids:badges)
                if !bio.isEmpty { Text(verbatim:bio).font(.brew(14.5)).foregroundStyle(Color.cream.opacity(0.88)) }
                if !line.isEmpty { Text(verbatim:line).font(.brew(12.5)).foregroundStyle(Color.latte) }
            }.padding(.horizontal,16).padding(.top,8).padding(.bottom,16)
        }
        .frame(maxWidth:.infinity,alignment:.leading).background(Color.mocha).clipShape(RoundedRectangle(cornerRadius:24,style:.continuous))
    }
}

/// A friend in the list: their banner, picture, name and what they play or say.
struct FriendCard:View {
    let f:SocialData.Friend
    var body:some View {
        let look = f.look ?? BrewLookData()
        VStack(alignment:.leading,spacing:0) {
            ProfileBanner(name:f.username,tint:f.tint,look:look,id:f.id,bn:f.bn).frame(height:52)
            HStack(alignment:.top,spacing:0) {
                FramedFace(name:f.username,animal:f.animal,tint:f.tint,look:look,size:48,id:f.id,av:f.av,ring:f.live != nil)
                Spacer(minLength:4)
                if f.streak > 1 { Text(verbatim:"🔥\(f.streak)").font(.brew(12,"Bold")).padding(.top,30) }
            }.padding(.horizontal,8).padding(.top,-28)
            VStack(alignment:.leading,spacing:2) {
                HStack(spacing:5) { Text(verbatim:"@" + f.username).font(ProfileArt.font(look.font,15)).lineLimit(1).minimumScaleFactor(0.7); if f.plus == true { Text("PLUS").font(.brew(8,"ExtraBold")).foregroundStyle(Color.ink).padding(.horizontal,4).padding(.vertical,2).background(Color.pale,in:Capsule()) } }
                if let l = f.live { Text(verbatim:"▶ " + l.title).font(.brew(12.5,"Bold")).foregroundStyle(Color.rose).lineLimit(1) }
                else { Text(verbatim:look.mood.isEmpty ? (f.bio.isEmpty ? " " : f.bio) : look.mood).font(.brew(12.5)).foregroundStyle(Color.latte).lineLimit(1) }
            }.padding(.horizontal,10).padding(.top,4).padding(.bottom,11)
        }
        .frame(maxWidth:.infinity,alignment:.leading).background(Color.mocha).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).stroke(f.live != nil ? Color.rose.opacity(0.7) : Color.cream.opacity(0.06),lineWidth:f.live != nil ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius:18,style:.continuous))
    }
}
