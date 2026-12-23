import SwiftUI
import NaturalLanguage
import Translation

// (1.1) A translation under each line of the lyrics. Apple's translator does it on the iPhone (iOS 18 and newer): nothing is sent
// anywhere and Brew's server has no work with it. Brew only does this when the app itself is in another language than English, and only
// for songs that aren't in that language already. A song is translated once and kept while Brew is open.
struct LyricMeaning:ViewModifier {
    let song:String; let lines:[String]; let on:Bool; let done:([Int:String]) -> Void
    static var language:String { String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2)) }
    static func needed(_ lines:[String]) -> Bool {
        guard #available(iOS 18.0,*), language != "en", lines.count > 3 else { return false }
        guard let is_ = spoken(lines) else { return false }
        return is_ != language
    }
    static func spoken(_ lines:[String]) -> String? {
        let r = NLLanguageRecognizer(); r.processString(lines.prefix(60).joined(separator:"\n"))
        guard let l = r.dominantLanguage, l != .undetermined else { return nil }
        return l.rawValue
    }
    @MainActor static var kept = [String:[Int:String]]()
    func body(content:Content) -> some View {
        if #available(iOS 18.0,*) { content.modifier(Work(song:song,lines:lines,on:on,done:done)) } else { content }
    }
    @available(iOS 18.0,*) private struct Work:ViewModifier {
        let song:String; let lines:[String]; let on:Bool; let done:([Int:String]) -> Void
        @State private var plan:TranslationSession.Configuration?
        func body(content:Content) -> some View {
            // new lyrics for the same song are another text: the key holds the words too
            let key = song + "|\(lines.hashValue)"
            content.onChange(of:"\(on)|" + key,initial:true) {
                guard on, !lines.isEmpty, let from = LyricMeaning.spoken(lines) else { plan = nil; return }
                if let have = LyricMeaning.kept[key] { done(have); return }
                let next = TranslationSession.Configuration(source:Locale.Language(identifier:from),target:Locale.Language(identifier:LyricMeaning.language))
                if plan != nil && plan?.source == next.source && plan?.target == next.target { plan?.invalidate() } else { plan = next }
            }
            .translationTask(plan) { session in
                var places = [String:[Int]]() // a chorus is translated once
                for (i,l) in lines.enumerated() { let t = l.trimmingCharacters(in:.whitespacesAndNewlines); if t.contains(where:\.isLetter) { places[t,default:[]].append(i) } }
                let texts = Array(places.keys)
                guard !texts.isEmpty, let back = try? await session.translations(from:texts.map { TranslationSession.Request(sourceText:$0) }) else { return }
                var out = [Int:String]()
                for r in back where r.targetText.lowercased() != r.sourceText.lowercased() { for i in places[r.sourceText] ?? [] { out[i] = r.targetText } }
                await MainActor.run { LyricMeaning.kept[key] = out; if !Task.isCancelled { done(out) } }
            }
        }
    }
}
