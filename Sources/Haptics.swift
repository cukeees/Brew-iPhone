import UIKit

// "Real haptics" (0.7): the little taps you feel from the iPhone's vibration motor (the Taptic Engine).
// Light ones for buttons and "Feel the beat" on the player.
// They only play while Brew is on screen, and Settings → Sounds & motion → Haptics turns them off.
@MainActor enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style:.soft)
    private static let light = UIImpactFeedbackGenerator(style:.light)
    private static let medium = UIImpactFeedbackGenerator(style:.medium)
    private static let rigid = UIImpactFeedbackGenerator(style:.rigid)
    private static let picker = UISelectionFeedbackGenerator()
    private static let notice = UINotificationFeedbackGenerator()
    static var on:Bool {
        UserDefaults.standard.object(forKey:"brewHaptics") as? Bool ?? true
            && UIApplication.shared.applicationState == .active
    }
    static func tap(_ intensity:CGFloat = 0.7) { guard on else { return }; light.impactOccurred(intensity:intensity) }
    static func gentle() { guard on else { return }; soft.impactOccurred(intensity:0.8) }
    static func firm() { guard on else { return }; medium.impactOccurred() }
    static func tick() { guard on else { return }; picker.selectionChanged() }
    static func success() { guard on else { return }; notice.notificationOccurred(.success) }
    static func warning() { guard on else { return }; notice.notificationOccurred(.warning) }
    // A kick drum: stronger when the bass is stronger.
    static func beat(_ level:Double) {
        guard on else { return }
        rigid.impactOccurred(intensity:CGFloat(max(0.35,min(1,level))))
    }
    static func prepare() { guard on else { return }; rigid.prepare(); light.prepare() }
}
