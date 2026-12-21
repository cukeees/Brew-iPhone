import SwiftUI
import WidgetKit

private struct CoffeeEntry:TimelineEntry { let date:Date }
private struct CoffeeProvider:TimelineProvider {
    func placeholder(in context:Context) -> CoffeeEntry { CoffeeEntry(date:Date()) }
    func getSnapshot(in context:Context,completion:@escaping (CoffeeEntry)->Void) { completion(placeholder(in:context)) }
    func getTimeline(in context:Context,completion:@escaping (Timeline<CoffeeEntry>)->Void) {
        let now = Date()
        let entries = (0..<12).compactMap { delta -> CoffeeEntry? in
            let hour = Calendar.current.dateInterval(of:.hour,for:now)?.start ?? now
            return CoffeeEntry(date:hour.addingTimeInterval(Double(delta)*3600))
        }
        completion(Timeline(entries:entries,policy:.atEnd))
    }
}
private func action(_ key:String) -> URL { URL(string:"cukeesbrew://"+key)! }
private let pink = Color(red:1,green:0.55,blue:0.73)
private let coffee = Color(red:0.12,green:0.074,blue:0.06)
private struct CoffeeFace:View {
    @Environment(\.widgetFamily) var family
    let entry:CoffeeEntry
    var title:String {
        switch Calendar.current.component(.hour,from:entry.date) {
        case 5..<12: return "morning brew"
        case 12..<18: return "afternoon brew"
        case 18..<23: return "evening brew"
        default: return "up late?"
        }
    }
    var body:some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack { AccessoryWidgetBackground(); Image(systemName:"cup.and.saucer.fill").widgetAccentable() }
                    .widgetURL(action("shuffle")).accessibilityLabel("Shuffle Brew")
            case .accessoryRectangular:
                VStack(alignment:.leading) {
                    Label("Brew",systemImage:"cup.and.saucer.fill").bold().widgetAccentable()
                    Text("Open lyrics").font(.caption)
                }.widgetURL(action("lyrics"))
            default:
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Text(title).font(.system(size:16,weight:.heavy,design:.rounded)).lineLimit(1).minimumScaleFactor(0.72)
                        Spacer(minLength:1)
                        if family == .systemMedium { Text("BREW").font(.caption2.bold()).tracking(2).foregroundStyle(pink) }
                    }
                    HStack(spacing:12) {
                        Image("brew-cup").resizable().scaledToFit().shadow(color:.black.opacity(0.32),radius:4,y:5)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                        if family == .systemMedium {
                            VStack(spacing:8) {
                                tile("heart.fill","Liked Songs","liked")
                                tile("quote.bubble.fill","Lyrics","lyrics")
                                tile("magnifyingglass","Search","search")
                            }.frame(maxWidth:.infinity)
                        }
                    }
                    Link(destination:action("shuffle")) {
                        Label("Shuffle",systemImage:"shuffle").font(.system(size:13,weight:.heavy,design:.rounded))
                            .frame(maxWidth:.infinity).padding(.vertical,6).background(pink,in:Capsule()).foregroundStyle(coffee)
                    }
                }.foregroundStyle(Color.white).widgetURL(action("shuffle"))
            }
        }.containerBackground(for:.widget) {
            LinearGradient(colors:[Color(red:0.37,green:0.15,blue:0.22),coffee],startPoint:.topLeading,endPoint:.bottomTrailing)
        }
    }
    func tile(_ icon:String,_ text:String,_ key:String)->some View {
        Link(destination:action(key)) {
            HStack(spacing:7) {
                Image(systemName:icon).foregroundStyle(pink).frame(width:16)
                Text(text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
            }.font(.system(size:12,weight:.bold,design:.rounded)).frame(maxHeight:.infinity)
        }
    }
}
struct BrewWidgets:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"BrewCoffee",provider:CoffeeProvider()) { CoffeeFace(entry:$0) }
            .configurationDisplayName("Brew")
            .description("Shuffle your music or jump into lyrics, search and likes.")
            .supportedFamilies([.systemSmall,.systemMedium,.accessoryCircular,.accessoryRectangular])
    }
}
