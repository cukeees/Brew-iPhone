import SwiftUI

/// (build 33) Listening together has its own place now: a bar above the player while a session runs (tap it for the
/// session sheet, Leave is right there), and one panel that the Friends screen and the sheet both show.

/// The line that says how you hear the song.
@MainActor func sessionStatus(_ t:Together,_ live:LiveSound) -> String {
    if t.song.isEmpty { return t.host ? "Play something: friends hear it with you." : "Waiting for the host to play something." }
    if t.host { return t.alone ? "Nobody else is here yet." : "Friends hear what you play." }
    if t.gettingPart >= 0 { return "Getting the song from the host: \(Int(t.gettingPart * 100)) %. " + (t.slowNet ? "The connection is slow, so this takes a moment." : "It starts when it's all here.") } // (build 40)
    if t.slowNet { return "Slow connection: you may be a moment behind the host." }
    if t.bridging { return live.state == "on" ? "Slow connection: live sound until the copy is here." : "Slow connection: fetching the host's copy…" }
    if t.copy { return "You hear the host's copy, for this session only." }
    if t.missing { return live.state == "on" ? "Live sound until the host's copy is here." : "Getting the host's copy…" }
    return "Your own copy, in sync with the host."
}

/// (build 34) the people listening with you, as overlapping faces
struct SessionFaces:View {
    @ObservedObject private var together = Together.shared
    var size:CGFloat = 26
    var max = 4
    var body:some View {
        let others = together.members.filter { $0.id != together.myUser }
        if !others.isEmpty {
            HStack(spacing:-size * 0.32) {
                ForEach(others.prefix(max)) { m in
                    Face(name:m.username,animal:m.animal,size:size,id:m.id,av:m.av)
                        .background(Color.roast,in:Circle()).overlay(Circle().stroke(Color.roast,lineWidth:1.5))
                }
                if others.count > max {
                    Text("+\(others.count - max)").font(.brew(size * 0.4,"ExtraBold")).foregroundStyle(Color.cream)
                        .frame(width:size,height:size).background(Color.mocha,in:Circle()).overlay(Circle().stroke(Color.roast,lineWidth:1.5))
                }
            }.accessibilityLabel(others.map { "@" + $0.username }.joined(separator:", "))
        }
    }
}

struct SessionBar:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var together = Together.shared
    @ObservedObject private var live = LiveSound.shared
    @State private var ending = false
    var open:() -> Void
    var body:some View {
        HStack(spacing:10) {
            Image(systemName:"person.2.wave.2.fill").font(.system(size:15,weight:.bold)).foregroundStyle(Color.ink)
                .frame(width:34,height:34).background(Color.rose,in:Circle())
                .symbolEffect(.pulse,isActive:p.playing)
            VStack(alignment:.leading,spacing:1) {
                Text(together.host ? "You're hosting" + (together.members.count > 1 ? " · \(together.members.count - 1) listening" : "")
                     : together.hostName.isEmpty ? "Listening together" : "Listening with @\(together.hostName)")
                    .font(.brew(14,"ExtraBold")).lineLimit(1)
                Text(sessionStatus(together,live)).font(.brew(11.5)).foregroundStyle(Color.cream.opacity(0.75)).lineLimit(1)
            }
            Spacer(minLength:4)
            SessionFaces(size:26,max:3)
            Button(together.host ? "End" : "Leave") { if together.host && together.members.count > 1 { ending = true } else { together.leave(); Haptics.tap() } }
                .font(.brew(13,"ExtraBold")).foregroundStyle(Color.cream)
                .buttonStyle(BrewPill(h:14,v:8,fill:Color.cream.opacity(0.16)))
        }
        .padding(.horizontal,10).padding(.vertical,8)
        .background(LinearGradient(colors:[Color.rose.opacity(0.5),Color.mocha],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:16,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).stroke(Color.rose.opacity(0.4),lineWidth:1))
        .contentShape(RoundedRectangle(cornerRadius:16,style:.continuous))
        .onTapGesture(perform:open)
        .padding(.horizontal,8).padding(.bottom,4)
        .foregroundStyle(Color.cream)
        .confirmationDialog("End the session for everyone?",isPresented:$ending,titleVisibility:.visible) {
            Button("End session",role:.destructive) { together.leave() }
        }
        .accessibilityElement(children:.contain).accessibilityLabel("Listening together")
    }
}

/// What a running session shows: the song, who's here, how you hear it, chat, and a big way out.
struct SessionPanel:View {
    @EnvironmentObject private var p:Player
    @ObservedObject private var together = Together.shared
    @ObservedObject private var live = LiveSound.shared
    @ObservedObject private var liveHost = LiveHost.shared
    var left:(() -> Void)? = nil
    private func note(_ t:String) -> some View {
        Text(t).font(.brew(12.5)).foregroundStyle(Color.cream.opacity(0.85)).padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.roast.opacity(0.45),in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            // the song
            HStack(spacing:14) {
                Cover(song:together.song.isEmpty ? nil : p.current,radius:12).frame(width:76,height:76)
                    .shadow(color:Color.rose.opacity(0.25),radius:14,y:5)
                VStack(alignment:.leading,spacing:4) {
                    Text(together.host ? "You're hosting" : together.hostName.isEmpty ? "Listening together" : "@\(together.hostName)'s session")
                        .font(.brew(12,"ExtraBold")).foregroundStyle(Color.rose).textCase(.uppercase).tracking(0.6)
                    if together.song.isEmpty { Text("Nothing playing yet").font(.brew(18,"ExtraBold")) }
                    else {
                        let parts = together.song.components(separatedBy:" — ")
                        Text(parts.first ?? together.song).font(.brew(19,"ExtraBold")).lineLimit(2)
                        if parts.count > 1 { Text(parts.dropFirst().joined(separator:" — ")).font(.brew(14)).foregroundStyle(Color.latte).lineLimit(1) }
                    }
                }
                Spacer(minLength:0)
            }
            note((together.host ? "🔒 Your music is being shared. " : "") + sessionStatus(together,live)
                 + (together.host ? " Anyone without a song gets a temporary copy of it, deleted when the session ends." : " The host picks, pauses and skips."))
            // who's here
            if !together.members.isEmpty {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:14) {
                        ForEach(together.members) { m in
                            VStack(spacing:5) {
                                Face(name:m.username,animal:m.animal,size:46,id:m.id,av:m.av,ring:m.id == together.hostId)
                                Text(m.id == together.hostId ? "host" : "@" + m.username).font(.brew(11,"Bold")).foregroundStyle(m.id == together.hostId ? Color.rose : Color.latte).lineLimit(1).frame(maxWidth:64)
                            }
                        }
                    }.padding(.vertical,3).padding(.horizontal,3)
                }
            }
            if together.host {
                if together.otherDevice {
                    HStack {
                        Text("You're hosting from another device. What plays here isn't shared.").font(.brew(12.5)).foregroundStyle(Color.latte)
                        Spacer()
                        Button("Host from here") { together.hostHere() }.font(.brew(13,"Bold")).buttonStyle(BrewPress()).foregroundStyle(Color.rose)
                    }
                }
                if together.alone { Text("A session ends after 15 minutes with nobody else in it.").font(.brew(12.5)).foregroundStyle(Color.latte) }
                Toggle(isOn:$liveHost.on) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("Live sound as backup").font(.brew(14,"Bold"))
                        Text("For the moments a copy is still on its way.").font(.brew(12)).foregroundStyle(Color.latte)
                    }
                }.tint(Color.rose)
            }
            if together.endsInMin > 0 { Text("This session ends in \(together.endsInMin) min (sessions last 4 hours at most).").font(.brew(12.5)).foregroundStyle(Color.latte) }
            if together.knowsWishes && (together.canWish || together.host) { SessionWishes(together:together) } // (1.2)
            SessionChat(together:together)
            Button { together.leave(); Haptics.tap(); left?() } label: {
                Label(together.host ? "End session for everyone" : "Leave session",systemImage:"rectangle.portrait.and.arrow.right")
                    .font(.brew(15,"ExtraBold")).foregroundStyle(Color.cream)
                    .frame(maxWidth:.infinity).padding(.vertical,13)
                    .background(Color.cream.opacity(0.12),in:Capsule())
                    .overlay(Capsule().stroke(Color.rose.opacity(0.6),lineWidth:1.5))
            }.buttonStyle(BrewPress())
        }
        .foregroundStyle(Color.cream)
    }
}

struct SessionSheet:View {
    @EnvironmentObject private var p:Player
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var together = Together.shared
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Text("Listening together").font(.custom("BagelFatOne-Regular",size:28)).foregroundStyle(Color.cream)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName:"xmark").font(.system(size:14,weight:.bold)).foregroundStyle(Color.cream).frame(width:34,height:34).background(Color.cream.opacity(0.1),in:Circle()) }.buttonStyle(BrewPress())
                }
                if together.id != nil { SessionPanel(left:{ dismiss() }).environmentObject(p) }
                else { Text(together.endedNote.isEmpty ? "The session has ended." : together.endedNote).font(.brew(15)).foregroundStyle(Color.latte) }
            }.padding(20)
        }
        .background(LinearGradient(colors:[Color.rose.opacity(0.28),Color.roast,Color.roast],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
        .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        .tint(Color.rose)
    }
}
