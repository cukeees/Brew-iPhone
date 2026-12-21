import ActivityKit
import Foundation
import UIKit

// Lyrics on the Lock Screen as a Live Activity (0.6, retired in 0.7 — see endAll). One Live Activity follows whatever Brew plays.
// It is started while the app is open (Apple only allows starting one from the foreground),
// then updated from the player clock: a new line, play/pause, or a seek. Everything else
// (the moving progress bar) the system animates by itself, so the phone stays cool.
@MainActor final class LiveLyrics {
    static let shared = LiveLyrics()
    private var activity:Activity<BrewLyricsAttributes>?
    private var last:BrewLyricsAttributes.ContentState?
    private var chain:Task<Void,Never>?
    private var cleaned = false
    var allowed:Bool { UserDefaults.standard.object(forKey:"lockLyrics") as? Bool ?? true }
    // Not used since 0.7: iOS refuses Live Activity updates from an app that only plays audio in the
    // background, so the card froze on one line. Lyrics now go to the Now Playing card (Player.liveUpdate).
    // Kept for a possible server-push version later. This ends any card still on screen.
    static func endAll() {
        for old in Activity<BrewLyricsAttributes>.activities {
            Task { await old.end(nil,dismissalPolicy:.immediate) }
        }
    }

    func show(_ state:BrewLyricsAttributes.ContentState) {
        guard allowed else { stop(); return }
        if let current = activity, current.activityState == .ended || current.activityState == .dismissed {
            // Swiped away or ended by the system: start fresh the next time Brew is open and playing.
            activity = nil
            last = nil
        }
        guard let current = activity else { begin(state); return }
        guard changed(state) else { return }
        last = state
        let content = ActivityContent(state:state,staleDate:staleDate(state))
        let prior = chain
        chain = Task {
            await prior?.value
            await current.update(content)
        }
    }

    func stop() {
        guard let current = activity else { return }
        activity = nil
        last = nil
        let prior = chain
        chain = Task {
            await prior?.value
            await current.end(nil,dismissalPolicy:.immediate)
        }
    }

    private func begin(_ state:BrewLyricsAttributes.ContentState) {
        guard state.playing, UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if !cleaned {
            // Cards left over from an earlier run of the app (for example after a crash).
            cleaned = true
            for old in Activity<BrewLyricsAttributes>.activities {
                Task { await old.end(nil,dismissalPolicy:.immediate) }
            }
        }
        do {
            activity = try Activity<BrewLyricsAttributes>.request(
                attributes:BrewLyricsAttributes(),
                content:ActivityContent(state:state,staleDate:staleDate(state)),
                pushType:nil)
            last = state
        } catch {
            activity = nil
        }
    }

    private func changed(_ state:BrewLyricsAttributes.ContentState) -> Bool {
        guard let last else { return true }
        if last.line != state.line || last.next != state.next || last.title != state.title
            || last.artist != state.artist || last.playing != state.playing
            || abs(last.duration - state.duration) > 1 { return true }
        // A seek: the clock jumped away from where the card thinks it is.
        let expected = last.elapsed + (last.playing ? state.stamp.timeIntervalSince(last.stamp) : 0)
        return abs(expected - state.elapsed) > 2
    }

    // If Brew stops sending updates (closed from the app switcher), the card shows itself as paused.
    private func staleDate(_ state:BrewLyricsAttributes.ContentState) -> Date {
        let left = max(0,state.duration - state.elapsed)
        return Date().addingTimeInterval(state.playing ? left + 90 : 20*60)
    }
}
