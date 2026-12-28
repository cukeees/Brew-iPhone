import UIKit

/// (1.2) The rhythm game in the colours of the cover, worked out like on the computer (gameart.js): up to three real colours of the
/// picture, light enough for the dark road, and a pale one. A black and white cover stays grey and cream.
enum GameColours {
    static func from(_ image:UIImage) -> [UIColor]? {
        let n = 44
        var px = [UInt8](repeating:0,count:n * n * 4)
        guard let cg = image.cgImage, let space = CGColorSpace(name:CGColorSpace.sRGB) else { return nil }
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data:b.baseAddress,width:n,height:n,bitsPerComponent:8,bytesPerRow:n * 4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .medium; c.draw(cg,in:CGRect(x:0,y:0,width:n,height:n)); return true
        }
        guard drawn else { return nil }
        func lin(_ v:UInt8) -> Double { let x = Double(v) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055,2.4) }
        var bins = [(w:Double,a:Double,b:Double)](repeating:(0,0,0),count:36), all = 0.0
        for i in stride(from:0,to:px.count,by:4) {
            let r = lin(px[i]), g = lin(px[i+1]), b = lin(px[i+2])
            let l = cbrt(0.4122 * r + 0.5363 * g + 0.0515 * b), m = cbrt(0.2119 * r + 0.6807 * g + 0.1074 * b), s = cbrt(0.0883 * r + 0.2817 * g + 0.63 * b)
            let light = 0.2105 * l + 0.7936 * m - 0.0041 * s, x = 1.978 * l - 2.4286 * m + 0.4506 * s, y = 0.0259 * l + 0.7828 * m - 0.8087 * s
            let c = hypot(x,y); if c < 0.022 || light < 0.12 { continue }
            let w = pow(min(c,0.16),1.3) * min(1,light * 1.6), turn = (atan2(y,x) / (2 * .pi) + 1).truncatingRemainder(dividingBy:1), k = min(35,Int(turn * 36))
            bins[k].w += w; bins[k].a += x * w; bins[k].b += y * w; all += w
        }
        if all < Double(n * n) * 0.0007 { return [0xdedad6,0xa5a09c,0xf3f0ed,0xc4beb9].map { v in UIColor(red:Double(v >> 16 & 255) / 255,green:Double(v >> 8 & 255) / 255,blue:Double(v & 255) / 255,alpha:1) } }
        var sum = [(w:Double,a:Double,b:Double)]()
        for i in 0..<36 {
            var o = (w:0.0,a:0.0,b:0.0)
            for d in 35...37 { let q = bins[(i + d) % 36]; o.w += q.w; o.a += q.a; o.b += q.b }
            sum.append(o)
        }
        sum.sort { $0.w > $1.w }
        var got = [(h:Double,c:Double)]()
        for q in sum {
            if q.w < all * 0.05 || got.count > 2 { break }
            let h = atan2(q.b,q.a), c = hypot(q.a,q.b) / q.w
            if got.allSatisfy({ abs(atan2(sin($0.h - h),cos($0.h - h))) > 0.6 }) { got.append((h,c)) }
        }
        guard let a = got.first else { return nil }
        func say(_ g:(h:Double,c:Double),_ light:Double,_ k:Double = 1,_ t:Double = 0) -> UIColor { colour(light,min(0.17,max(0.07,g.c * 1.25)) * k,g.h + t) }
        let pale = colour(0.94,0.012,a.h)
        if got.count > 1 { return [say(a,0.74),say(got[1],0.72),pale,got.count > 2 ? say(got[2],0.72) : say(got[1],0.84,0.6)] }
        return [say(a,0.74),say(a,0.64,1,0.35),pale,say(a,0.84,0.65,-0.3)]
    }
    private static func colour(_ light:Double,_ chroma:Double,_ h:Double) -> UIColor {
        var c = chroma
        while true {
            let a = c * cos(h), b = c * sin(h)
            let l = pow(light + 0.3963 * a + 0.2158 * b,3), m = pow(light - 0.1056 * a - 0.0639 * b,3), s = pow(light - 0.0895 * a - 1.2915 * b,3)
            let v = [4.0767 * l - 3.3077 * m + 0.231 * s,-1.2685 * l + 2.6098 * m - 0.3413 * s,-0.0042 * l - 0.7034 * m + 1.7076 * s]
            if c > 0.004 && v.contains(where:{ $0 < -0.002 || $0 > 1.002 }) { c *= 0.94; continue }
            let o = v.map { x -> Double in let q = min(1,max(0,x)); return q <= 0.0031308 ? q * 12.92 : 1.055 * pow(q,1 / 2.4) - 0.055 }
            return UIColor(red:o[0],green:o[1],blue:o[2],alpha:1)
        }
    }
}
