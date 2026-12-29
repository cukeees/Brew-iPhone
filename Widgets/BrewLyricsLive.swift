import ActivityKit
import SwiftUI
import WidgetKit

// Lyrics on the Lock Screen and in the Dynamic Island (Live Activity).
private let livePink = Color(red:1,green:0.55,blue:0.73)
private let liveCoffee = Color(red:0.12,green:0.074,blue:0.06)
private let liveURL = URL(string:"cukeesbrew://lyrics")!

private struct LiveLine:View {
    let state:BrewLyricsAttributes.ContentState
    var size:CGFloat = 19
    var body:some View {
        VStack(alignment:.leading,spacing:3) {
            Text(state.line)
                .font(.system(size:size,weight:.heavy,design:.rounded))
                .foregroundStyle(Color.white)
                .lineLimit(2).minimumScaleFactor(0.75)
                .id("line-" + state.line)
                .transition(.push(from:.bottom))
            if !state.next.isEmpty {
                Text(state.next)
                    .font(.system(size:size * 0.72,weight:.bold,design:.rounded))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
                    .id("next-" + state.next)
                    .transition(.push(from:.bottom))
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct LiveProgress:View {
    let state:BrewLyricsAttributes.ContentState
    let stale:Bool
    var body:some View {
        if state.duration > 0 {
            let start = state.stamp.addingTimeInterval(-state.elapsed)
            let end = start.addingTimeInterval(state.duration)
            if state.playing && !stale {
                // Runs by itself between updates, so the bar stays smooth while the phone is locked.
                ProgressView(timerInterval:start...end,countsDown:false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }.tint(livePink)
            } else {
                ProgressView(value:min(1,max(0,state.elapsed / state.duration))).tint(livePink)
            }
        }
    }
}

private struct LiveState:View {
    let playing:Bool
    var body:some View {
        Image(systemName:playing ? "waveform" : "pause.fill")
            .font(.system(size:14,weight:.bold))
            .foregroundStyle(livePink)
    }
}

private struct LyricLockView:View {
    let state:BrewLyricsAttributes.ContentState
    let stale:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:10) {
                Image(systemName:"cup.and.saucer.fill")
                    .font(.system(size:17,weight:.bold))
                    .foregroundStyle(livePink)
                    .frame(width:30,height:30)
                    .background(Color.white.opacity(0.08),in:Circle())
                VStack(alignment:.leading,spacing:1) {
                    Text(state.title).font(.system(size:13,weight:.heavy,design:.rounded)).foregroundStyle(Color.white).lineLimit(1)
                    Text(state.artist).font(.system(size:12,weight:.semibold,design:.rounded)).foregroundStyle(Color.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength:4)
                LiveState(playing:state.playing && !stale)
            }
            LiveLine(state:state)
            LiveProgress(state:state,stale:stale)
        }.padding(16)
    }
}

struct BrewLyricsLive:Widget {
    var body:some WidgetConfiguration {
        ActivityConfiguration(for:BrewLyricsAttributes.self) { context in
            LyricLockView(state:context.state,stale:context.isStale)
                .activityBackgroundTint(liveCoffee.opacity(0.94))
                .activitySystemActionForegroundColor(livePink)
                .widgetURL(liveURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName:"cup.and.saucer.fill").font(.system(size:20,weight:.bold)).foregroundStyle(livePink).padding(.leading,4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveState(playing:context.state.playing && !context.isStale).padding(.trailing,4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.system(size:14,weight:.heavy,design:.rounded)).foregroundStyle(Color.white).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment:.leading,spacing:8) {
                        LiveLine(state:context.state,size:17)
                        LiveProgress(state:context.state,stale:context.isStale)
                    }.padding(.horizontal,6)
                }
            } compactLeading: {
                Image(systemName:"cup.and.saucer.fill").foregroundStyle(livePink)
            } compactTrailing: {
                LiveState(playing:context.state.playing && !context.isStale)
            } minimal: {
                Image(systemName:"cup.and.saucer.fill").foregroundStyle(livePink)
            }
            .widgetURL(liveURL)
            .keylineTint(livePink)
        }
    }
}

@main struct BrewWidgetBundle:WidgetBundle {
    var body:some Widget {
        BrewNowWidget()
        BrewRecentWidget()
        BrewWidgets()
        BrewLyricsLive()
        if #available(iOSApplicationExtension 18.0,*) { BrewToggleControl(); BrewShuffleControl(); BrewLikedControl() }
    }
}
