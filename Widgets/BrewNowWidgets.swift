import AppIntents
import UIKit
import SwiftUI
import WidgetKit

// Home Screen widgets with your music (0.7): "Now brewing" (cover, song, play/pause and next)
// and "Recently played" (your last songs, tap one to play it).
private let nowPink = Color(red:1,green:0.55,blue:0.73)
private let nowCoffee = Color(red:0.12,green:0.074,blue:0.06)
private let nowCream = Color(red:0.965,green:0.92,blue:0.875)

private struct ShelfEntry:TimelineEntry {
    let date:Date
    let snapshot:BrewShared.Snapshot?
}
private struct ShelfProvider:TimelineProvider {
    func placeholder(in context:Context) -> ShelfEntry {
        ShelfEntry(date:Date(),snapshot:BrewShared.Snapshot(now:BrewShared.Now(id:"",title:"Your song",artist:"Brew",playing:true,cover:nil,line:nil),recent:[]))
    }
    func getSnapshot(in context:Context,completion:@escaping (ShelfEntry) -> Void) {
        completion(ShelfEntry(date:Date(),snapshot:BrewShared.load() ?? placeholder(in:context).snapshot))
    }
    func getTimeline(in context:Context,completion:@escaping (Timeline<ShelfEntry>) -> Void) {
        // Brew asks for a refresh itself when the song changes.
        completion(Timeline(entries:[ShelfEntry(date:Date(),snapshot:BrewShared.load())],policy:.never))
    }
}

private struct CoverArt:View {
    let file:String?
    var radius:CGFloat = 12
    var body:some View {
        Group {
            if let file, let url = BrewShared.imageFile(file), let image = UIImage(contentsOfFile:url.path) {
                Image(uiImage:image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors:[Color(red:0.58,green:0.28,blue:0.39),nowCoffee],startPoint:.topLeading,endPoint:.bottomTrailing)
                    Image(systemName:"cup.and.saucer.fill").font(.system(size:22,weight:.bold)).foregroundStyle(nowPink)
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:radius))
    }
}

private struct RoundButton:View {
    let icon:String
    let filled:Bool
    var body:some View {
        Image(systemName:icon)
            .font(.system(size:15,weight:.heavy))
            .foregroundStyle(filled ? nowCoffee : nowCream)
            .frame(width:36,height:36)
            .background(filled ? nowPink : Color.white.opacity(0.14),in:Circle())
    }
}

private struct NowFace:View {
    @Environment(\.widgetFamily) private var family
    let entry:ShelfEntry
    var body:some View {
        Group {
            if let now = entry.snapshot?.now {
                switch family {
                case .accessoryInline: Label(now.title + " · " + now.artist,systemImage:now.playing ? "music.note" : "pause.fill")
                case .accessoryRectangular: lock(now)
                case .systemSmall: small(now)
                default: medium(now)
                }
            } else if family == .accessoryInline || family == .accessoryRectangular {
                Label("Open Brew and play a song",systemImage:"cup.and.saucer.fill")
            } else {
                VStack(spacing:8) {
                    Image(systemName:"cup.and.saucer.fill").font(.system(size:30,weight:.bold)).foregroundStyle(nowPink)
                    Text("Open Brew and play a song").font(.system(size:13,weight:.bold,design:.rounded))
                        .foregroundStyle(nowCream).multilineTextAlignment(.center)
                }.widgetURL(URL(string:"cukeesbrew://home"))
            }
        }
        .containerBackground(for:.widget) {
            // on the Lock Screen the system draws its own background
            if family != .accessoryInline && family != .accessoryRectangular { ZStack {
                nowCoffee
                if let file = entry.snapshot?.now?.cover, let url = BrewShared.imageFile(file), let image = UIImage(contentsOfFile:url.path) {
                    Image(uiImage:image).resizable().scaledToFill().blur(radius:22).opacity(0.55)
                }
                LinearGradient(colors:[.clear,nowCoffee.opacity(0.85)],startPoint:.top,endPoint:.bottom)
            } }
        }
    }
    /// (1.0.1) the Lock Screen: the song and a play button
    private func lock(_ now:BrewShared.Now) -> some View {
        HStack(spacing:8) {
            Button(intent:BrewTogglePlayback()) {
                Image(systemName:now.playing ? "pause.fill" : "play.fill").font(.system(size:16,weight:.heavy)).frame(width:34,height:34)
                    .background(.white.opacity(0.18),in:Circle())
            }.buttonStyle(.plain).widgetAccentable()
            VStack(alignment:.leading,spacing:1) {
                Text(now.title).font(.system(size:14,weight:.heavy,design:.rounded)).lineLimit(1)
                Text(now.artist).font(.system(size:12,weight:.semibold,design:.rounded)).opacity(0.75).lineLimit(1)
            }
            Spacer(minLength:0)
        }.widgetURL(URL(string:"cukeesbrew://lyrics"))
    }
    private func small(_ now:BrewShared.Now) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(alignment:.top) {
                CoverArt(file:now.cover,radius:10).frame(width:58,height:58).shadow(color:.black.opacity(0.35),radius:6,y:4)
                Spacer(minLength:4)
                Button(intent:BrewTogglePlayback()) { RoundButton(icon:now.playing ? "pause.fill" : "play.fill",filled:true) }
                    .buttonStyle(.plain)
            }
            Spacer(minLength:0)
            Text(now.title).font(.system(size:14,weight:.heavy,design:.rounded)).foregroundStyle(nowCream).lineLimit(1)
            Text(now.artist).font(.system(size:12,weight:.semibold,design:.rounded)).foregroundStyle(nowCream.opacity(0.65)).lineLimit(1)
        }.widgetURL(URL(string:"cukeesbrew://lyrics"))
    }
    private func medium(_ now:BrewShared.Now) -> some View {
        HStack(spacing:14) {
            CoverArt(file:now.cover,radius:14).frame(width:118,height:118).shadow(color:.black.opacity(0.4),radius:8,y:5)
            VStack(alignment:.leading,spacing:4) {
                Text(now.playing ? "NOW BREWING" : "PAUSED").font(.system(size:10,weight:.heavy,design:.rounded)).tracking(1.5).foregroundStyle(nowPink)
                Text(now.title).font(.system(size:17,weight:.heavy,design:.rounded)).foregroundStyle(nowCream).lineLimit(2)
                Text(now.artist).font(.system(size:13,weight:.semibold,design:.rounded)).foregroundStyle(nowCream.opacity(0.65)).lineLimit(1)
                Spacer(minLength:0)
                HStack(spacing:10) {
                    Button(intent:BrewTogglePlayback()) { RoundButton(icon:now.playing ? "pause.fill" : "play.fill",filled:true) }
                        .buttonStyle(.plain)
                    Button(intent:BrewNextSong()) { RoundButton(icon:"forward.fill",filled:false) }
                        .buttonStyle(.plain)
                    Spacer(minLength:0)
                    Link(destination:URL(string:"cukeesbrew://lyrics")!) { RoundButton(icon:"quote.bubble.fill",filled:false) }
                }
            }
        }
    }
}

private struct RecentFace:View {
    @Environment(\.widgetFamily) private var family
    let entry:ShelfEntry
    var body:some View {
        let songs = Array((entry.snapshot?.recent ?? []).prefix(family == .systemLarge ? 6 : 3))
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("Recently played").font(.system(size:15,weight:.heavy,design:.rounded)).foregroundStyle(nowCream)
                Spacer()
                Image(systemName:"cup.and.saucer.fill").foregroundStyle(nowPink)
            }
            if songs.isEmpty {
                Text("Play some songs in Brew and they show up here.").font(.system(size:13,weight:.semibold,design:.rounded))
                    .foregroundStyle(nowCream.opacity(0.7)).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) {
                    ForEach(songs,id:\.id) { song in
                        Link(destination:URL(string:"cukeesbrew://play/" + (song.id.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""))
                                ?? URL(string:"cukeesbrew://home")!) {
                            VStack(alignment:.leading,spacing:4) {
                                CoverArt(file:song.cover,radius:10).aspectRatio(1,contentMode:.fit)
                                Text(song.title).font(.system(size:11,weight:.bold,design:.rounded)).foregroundStyle(nowCream).lineLimit(1)
                            }
                        }
                    }
                }
                Spacer(minLength:0)
            }
        }
        .containerBackground(for:.widget) {
            LinearGradient(colors:[Color(red:0.37,green:0.15,blue:0.22),nowCoffee],startPoint:.topLeading,endPoint:.bottomTrailing)
        }
    }
}

struct BrewNowWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"BrewNow",provider:ShelfProvider()) { NowFace(entry:$0) }
            .configurationDisplayName("Now brewing")
            .description("The song that's playing, with play, pause and next.")
            .supportedFamilies([.systemSmall,.systemMedium,.accessoryRectangular,.accessoryInline])
    }
}
struct BrewRecentWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"BrewRecent",provider:ShelfProvider()) { RecentFace(entry:$0) }
            .configurationDisplayName("Recently played")
            .description("Your last songs in Brew. Tap one to play it.")
            .supportedFamilies([.systemMedium,.systemLarge])
    }
}
