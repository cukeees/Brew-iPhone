import SwiftUI
import Network

/// (build 31) Whether this iPhone has internet right now, kept up to date. The screens that need cukees.com (friends,
/// profiles, charts, listening together) say so at the top instead of loading forever; your own songs keep playing.
@MainActor final class Net:ObservableObject {
    static let shared = Net()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()
    private init() {
        monitor.pathUpdateHandler = { path in
            let up = path.status == .satisfied
            Task { @MainActor in if Net.shared.online != up { Net.shared.online = up } }
        }
        monitor.start(queue:DispatchQueue(label:"brew.net"))
    }
}

/// The small note at the top of a screen that needs the internet.
struct OfflineNote:View {
    @ObservedObject private var net = Net.shared
    var text:String
    var body:some View {
        if !net.online {
            HStack(alignment:.top,spacing:10) {
                Image(systemName:"wifi.slash").font(.system(size:14,weight:.bold)).foregroundStyle(Color.rose)
                VStack(alignment:.leading,spacing:2) {
                    Text("You're offline").font(.brew(14,"ExtraBold"))
                    Text(text + " Your own music keeps playing.").font(.brew(12.5)).foregroundStyle(Color.latte)
                }
                Spacer(minLength:0)
            }
            .padding(12)
            .background(Color.rose.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(Color.rose.opacity(0.28),lineWidth:1))
        }
    }
}
