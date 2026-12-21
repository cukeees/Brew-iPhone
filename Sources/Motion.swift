import CoreMotion
import SwiftUI

// The player cover leans a little as you tilt the phone, with a soft shine sliding across it (0.7).
// Calm on purpose (0.7.1): heavy smoothing and a small dead zone, so it never twitches with your hand.
// Settings → Sounds & motion → "Tilt the cover" turns it off.
final class Tilt:ObservableObject {
    @Published var x = 0.0
    @Published var y = 0.0
    private var smoothX = 0.0
    private var smoothY = 0.0
    private let manager = CMMotionManager()
    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0/30
        manager.startDeviceMotionUpdates(to:.main) { [weak self] motion,_ in
            guard let self, let g = motion?.gravity else { return }
            // Upright in the hand is about y = -0.6: that's "straight".
            self.smoothX += (max(-1,min(1,g.x)) - self.smoothX) * 0.07
            self.smoothY += (max(-1,min(1,g.y + 0.6)) - self.smoothY) * 0.07
            if abs(self.smoothX - self.x) > 0.012 { self.x = self.smoothX }
            if abs(self.smoothY - self.y) > 0.012 { self.y = self.smoothY }
        }
    }
    func stop() { manager.stopDeviceMotionUpdates() }
}

struct Tilted<Content:View>:View {
    var radius:CGFloat = 10
    @ViewBuilder let content:Content
    @StateObject private var tilt = Tilt()
    @AppStorage("brewTilt") private var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    private var moving:Bool { enabled && !reduce }
    var body:some View {
        let x = moving ? tilt.x : 0, y = moving ? tilt.y : 0
        content
            .overlay {
                LinearGradient(colors:[.white.opacity(0.14),.clear,.clear],
                               startPoint:UnitPoint(x:0.2 - x*0.5,y:-0.1 + y*0.3),endPoint:UnitPoint(x:0.9 - x*0.5,y:1))
                    .blendMode(.plusLighter)
                    .clipShape(RoundedRectangle(cornerRadius:radius))
                    .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(x * 6),axis:(x:0,y:1,z:0),perspective:0.4)
            .rotation3DEffect(.degrees(y * -5),axis:(x:1,y:0,z:0),perspective:0.4)
            .onAppear { if moving { tilt.start() } }
            .onDisappear { tilt.stop() }
            .onChange(of:phase) { if phase == .active && moving { tilt.start() } else { tilt.stop() } }
            .onChange(of:enabled) { if moving { tilt.start() } else { tilt.stop() } }
    }
}

// Soft edges: a picture or video fades out at its borders instead of ending in a hard box.
struct SoftEdges:ViewModifier {
    var feather:CGFloat = 24
    func body(content:Content) -> some View {
        content.mask {
            RoundedRectangle(cornerRadius:feather * 1.5)
                .padding(feather * 0.6)
                .blur(radius:feather * 0.6)
        }
    }
}

// The cover's colours bleeding out behind it, so the art and the background become one.
struct AmbientGlow:View {
    let song:Song
    @AppStorage("artBackdrop") private var backdrop = true
    var body:some View {
        Color.clear.overlay {
            if backdrop {
                AsyncImage(url:song.art) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill().saturation(1.25).blur(radius:42).opacity(0.8)
                    }
                }
            }
        }
        .scaleEffect(1.22)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
