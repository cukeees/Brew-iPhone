import SwiftUI

// Compute the same accent sequence as the desktop app once per song.
struct LyricInk {
    struct Piece {
        let value: String
        let tint: Color?
        let start: Double?
        let end: Double?
        let aside: Bool
    }
    let pieces: [Piece]
    let hasAside: Bool
    let hasLead: Bool
    let timed: Bool

    init(_ line: Lyrics.Line, index: Int) {
        var seed = Sprinkles(line.text + "|" + String(index))
        var parts = [Piece]()
        var tint: Color?
        var depth = 0
        let words = line.words ?? []
        let explicitSpaces = words.contains { $0.space != nil }
        var newWord = true
        if words.isEmpty {
            var buffer = ""
            func flush() {
                guard !buffer.isEmpty else { return }
                parts.append(Piece(value:buffer,tint:seed.next(buffer),start:nil,end:nil,aside:depth > 0))
                buffer = ""
            }
            for c in line.text {
                if c == "(" { flush(); depth += 1 }
                buffer.append(c)
                if c.isWhitespace { flush() }
                if c == ")" { flush(); depth = max(0,depth-1) }
            }
            flush()
        } else {
            for (i,w) in words.enumerated() {
                if newWord { tint = seed.next(w.text) }
                let last = i == words.count-1
                let next = last ? nil : words[i+1].start
                let addSpace = !last && (w.space ?? !explicitSpaces) && w.text.last?.isWhitespace != true && words[i+1].text.first?.isWhitespace != true
                newWord = addSpace || w.text.last?.isWhitespace == true
                if w.text.contains("(") { depth += 1 }
                parts.append(Piece(value:w.text + (addSpace ? " " : ""),tint:tint,
                                   start:w.start,end:w.end ?? next,aside:depth > 0))
                if w.text.contains(")") { depth = max(0,depth-1) }
            }
        }
        timed = parts.contains { $0.start != nil }
        pieces = parts
        hasAside = parts.contains { $0.aside }
        hasLead = parts.contains { !$0.aside && !$0.value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    }

    func text(aside:Bool = false, active:Bool, past:Bool, plain:Bool,
              time:Double, pink:Bool, reduced:Bool) -> Text {
        var result = Text("")
        for part in pieces where part.aside == aside {
            let base = part.tint ?? Color.cream
            let bright = part.tint ?? (pink ? Color.pale : Color.cream)
            let dim = part.tint == nil ? 0.37 : 0.59
            if !active {
                let alpha = plain ? 0.93 : (past ? 0.67 : dim)
                result = result + Text(verbatim:part.value).foregroundColor(base.opacity(alpha))
                continue
            }
            guard let start = part.start else {
                result = result + Text(verbatim:part.value).foregroundColor(bright)
                continue
            }
            let duration = max(0.08,(part.end ?? (start+0.32))-start)
            let fraction = (time-start)/duration
            let lift = reduced ? CGFloat.zero : CGFloat(max(0,min(1,(time-start)/0.23))) * 1.8
            if fraction < 0 || fraction >= 1 || reduced {
                let color = fraction < 0 ? base.opacity(dim) : bright
                result = result + Text(verbatim:part.value).foregroundColor(color).baselineOffset(lift)
            } else {
                // Keep line wrapping native, including syllables and composed characters.
                let fill = fraction * Double(max(1,part.value.count))
                for (j,c) in part.value.enumerated() {
                    let amount = min(1,max(0,fill-Double(j)))
                    let color = bright.opacity(dim + (1-dim)*amount)
                    result = result + Text(verbatim:String(c)).foregroundColor(color).baselineOffset(lift)
                }
            }
        }
        return result
    }
}
