import ActivityKit
import Foundation

// Shared by the app and the widget extension: what the Lock Screen lyrics card shows.
// The app sends a new state when the line changes, when you pause or play, or after a seek.
// The progress bar animates on its own between updates (from `stamp`, `elapsed` and `duration`).
struct BrewLyricsAttributes:ActivityAttributes {
    struct ContentState:Codable,Hashable {
        var title:String
        var artist:String
        var line:String
        var next:String
        var playing:Bool
        var elapsed:Double
        var duration:Double
        var stamp:Date
    }
    var app = "Brew"
}
