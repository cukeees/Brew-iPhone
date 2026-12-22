import SwiftUI

struct QueuePage:View {
    @EnvironmentObject var p:Player
    var body:some View {
        ContinuePlayback(relay:p.relay)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(p.queue.indices,id:\.self) { i in
                        if i == 0 && p.index > 0 { heading("Previously played") }
                        if i == p.index { heading("Now playing").id("current") }
                        if i == p.index + 1 {
                            HStack {
                                heading("Up next")
                                Spacer()
                                if !p.guest && !p.sample { Button { saveQueue() } label: { Text("Save as playlist").font(.brew(13,"Bold")).foregroundStyle(Color.pale).padding(.top,6) }.padding(.trailing,14) }
                                Button { withAnimation(.snappy(duration:0.25)) { p.clearUpcoming() } } label: { Text("Clear").font(.brew(13,"Bold")).foregroundStyle(Color.pale).padding(.top,6) }
                            }
                        }
                        if i > p.index {
                            row(i,p.queue[i]).modifier(SwipeRow(direction:-1,icon:"minus.circle.fill",label:"Remove") {
                                p.editUpcoming(i,moveTo:nil)
                            })
                        } else {
                            row(i,p.queue[i])
                        }
                    }
                }.padding(.vertical,10)
            }.onChange(of:p.index,initial:true) { proxy.scrollTo("current",anchor:.top) }
        }
    }
    /// (1.0.1) the song that plays and everything after it, kept as a playlist
    private func saveQueue() {
        var seen = Set<String>()
        let ids = p.queue.dropFirst(p.index).map(\.id).filter { seen.insert($0).inserted }, day = Date().formatted(.dateTime.day().month(.wide))
        Task { if let mix = await p.createPlaylist(String(format:L("Queue of %@"),day),including:ids) { p.note(String(format:L("Saved as “%@”"),mix.name)) } }
    }
    func heading(_ name:String) -> some View {
        Text(name).font(.brew(17,"ExtraBold")).foregroundStyle(Color.cream).padding(.top,6)
    }
    func row(_ i:Int,_ song:Song) -> some View {
        HStack(spacing:4) {
            Button {
                guard !p.justSwiped else { return }
                if i == p.index { p.toggle() } else { p.start(p.queue,at:i) }
            } label: { TrackLabel(song:song,active:p.index == i) }
            if i == p.index { Meter(playing:p.playing) }
            if i > p.index {
                Menu {
                    if i > p.index+1 {
                        Button("Play next",systemImage:"arrow.up.to.line") { p.editUpcoming(i,moveTo:p.index+1) }
                        Button("Move up",systemImage:"arrow.up") { p.editUpcoming(i,moveTo:i-1) }
                    }
                    if i+1 < p.queue.count {
                        Button("Move down",systemImage:"arrow.down") { p.editUpcoming(i,moveTo:i+1) }
                    }
                    Button("Remove from queue",systemImage:"minus.circle",role:.destructive) { p.editUpcoming(i,moveTo:nil) }
                } label: { Glyph("more").frame(width:44,height:44) }.accessibilityLabel("Edit queue position")
            }
        }
    }
}

struct BrewSeek:View {
    @EnvironmentObject var p:Player
    @ObservedObject var progress:PlaybackProgress
    @Environment(\.accessibilityReduceMotion) private var reduce
    // While your finger is down: where the song will go (0…1). Grabbing the dot moves it from where it
    // was (no jump); touching elsewhere on the bar jumps there. It follows your finger 1:1, no notches.
    @State private var fraction:CGFloat?
    @State private var base:CGFloat = 0
    var body:some View {
        let total = max(0.001,p.duration)
        let played = CGFloat(min(1,max(0,progress.time/total)))
        let percent = fraction ?? played
        let held = fraction != nil
        VStack(spacing:0) {
            GeometryReader { g in
                let width = max(1,g.size.width)
                let x = width*percent
                ZStack(alignment:.leading) {
                    Capsule().fill(Color.veil.opacity(0.23)).frame(height:held ? 8 : 4)
                    Capsule().fill(held ? Color.rose : Color.cream).frame(width:max(held ? 8 : 4,x),height:held ? 8 : 4)
                    Circle().fill(Color.cream).frame(width:12,height:12).scaleEffect(held ? 1.6 : 1)
                        .shadow(color:.black.opacity(held ? 0.3 : 0),radius:4).offset(x:x-6)
                    if held {
                        Text(stamp(Double(percent)*total)).font(.brew(13,"Bold")).monospacedDigit()
                            .frame(width:62,height:30).background(Color.ink,in:Capsule())
                            .offset(x:min(max(0,x-31),max(0,width-62)),y:-34)
                            .transition(.opacity)
                    }
                }.frame(width:width,height:g.size.height,alignment:.leading).contentShape(Rectangle())
                .animation(reduce ? nil : .spring(response:0.28,dampingFraction:0.8),value:held)
                .highPriorityGesture(DragGesture(minimumDistance:0,coordinateSpace:.local)
                    .onChanged { event in
                        if fraction == nil {
                            let start = event.startLocation.x
                            // Near the dot: drag it from where it is. Anywhere else: jump to the finger.
                            base = abs(start - x) < 30 ? played : min(1,max(0,start/width))
                            Haptics.tick()
                        }
                        fraction = min(1,max(0,base + (event.location.x - event.startLocation.x)/width))
                    }
                    .onEnded { _ in
                        if let fraction { p.seek(Double(fraction)*total) }
                        fraction = nil
                        Haptics.tap(0.5)
                    })
            }.frame(height:44).disabled(p.duration <= 0)
            HStack { Text(stamp(Double(percent)*total)); Spacer(); Text("-" + stamp(max(0,p.duration - Double(percent)*total))) }
                .font(.brew(12)).monospacedDigit().foregroundStyle(Color.veil.opacity(0.76)).padding(.top,-10)
        }.accessibilityElement(children:.ignore).accessibilityLabel("Playback position")
        .accessibilityValue(stamp(progress.time)+" of "+stamp(p.duration))
        .accessibilityAdjustableAction { direction in
            p.seek(progress.time + (direction == .increment ? 10 : -10))
        }
    }
    func stamp(_ seconds:Double) -> String {
        String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
    }
}

struct MiniBackground:View {
    let song:Song
    @AppStorage("artBackdrop") private var backdrop = true
    var body:some View {
        Color.mocha.overlay {
            if backdrop,let url = song.art {
                AsyncImage(url:url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill().blur(radius:26).overlay(Color.roast.opacity(0.63))
                    }
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:12)).allowsHitTesting(false)
    }
}
