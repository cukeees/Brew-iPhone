import AppIntents
import SwiftUI
import WidgetKit

// (1.2) Buttons for Control Center, the Lock Screen and the Action button (iOS 18 and newer).
@available(iOSApplicationExtension 18.0,*) struct BrewToggleControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"BrewToggle") { ControlWidgetButton(action:BrewTogglePlayback()) { Label("Play or pause",systemImage:"playpause.fill") } }
            .displayName("Play or pause Brew").description("Plays or pauses your music.")
    }
}
@available(iOSApplicationExtension 18.0,*) struct BrewShuffleControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"BrewShuffle") { ControlWidgetButton(action:BrewStartShuffle()) { Label("Shuffle Brew",systemImage:"shuffle") } }
            .displayName("Shuffle Brew").description("Starts all your songs, shuffled.")
    }
}
@available(iOSApplicationExtension 18.0,*) struct BrewLikedControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"BrewLiked") { ControlWidgetButton(action:BrewStartLiked()) { Label("Liked Songs",systemImage:"heart.fill") } }
            .displayName("Liked Songs").description("Plays your liked songs.")
    }
}
