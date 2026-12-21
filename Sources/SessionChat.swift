import SwiftUI

/// (build 30) Chat in a listening session, as on the computer and the phone site: short lines between the people in
/// it, kept with the session only. A reaction is a chat line too.
struct SessionChat:View {
    @ObservedObject var together:Together
    @State private var text = ""
    @State private var sending = false
    @State private var problem = ""
    private let quick = ["🔥","💗","😭","🕺","🍪","🤯","👀","🎧"]

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:6) {
                        if together.chat.isEmpty {
                            Text("Say hi. Only the people in this session see it.")
                                .font(Font.brew(12.5)).foregroundStyle(Color.latte)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                        ForEach(together.chat) { line in
                            bubble(line).id(line.id)
                        }
                    }
                    .padding(.vertical,4)
                }
                .frame(height:150)
                .onChange(of:together.chat.count) { _ in
                    if let last = together.chat.last?.id {
                        withAnimation(.easeOut(duration:0.2)) { proxy.scrollTo(last,anchor:.bottom) }
                    }
                }
            }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:10) {
                    ForEach(quick,id:\.self) { e in
                        Button(e) { send(e,fromField:false) }.buttonStyle(.borderless).font(.system(size:24))
                    }
                }
            }
            HStack(spacing:8) {
                TextField("Say something…",text:$text)
                    .submitLabel(.send)
                    .onSubmit { send(text,fromField:true) }
                Button("Send") { send(text,fromField:true) }
                    .buttonStyle(.borderedProminent).tint(Color.rose)
                    .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || sending)
            }
            if !problem.isEmpty {
                Text(problem).font(Font.brew(12.5)).foregroundStyle(Color.rose)
            }
        }
    }

    private func bubble(_ l:Together.ChatLine) -> some View {
        // one to three emoji on their own are shown big, without a bubble
        let big = l.text.count <= 3 && l.text.unicodeScalars.allSatisfy { !$0.isASCII }
        let fill:Color = big ? Color.clear : (l.mine ? Color.rose : Color.white.opacity(0.08))
        let ink:Color = l.mine && !big ? Color.roast : Color.cream
        return HStack(alignment:.bottom,spacing:6) {
            if l.mine { Spacer(minLength:40) }
            VStack(alignment:l.mine ? .trailing : .leading,spacing:1) {
                if !l.mine && !l.username.isEmpty {
                    Text("@" + l.username).font(Font.brew(11)).foregroundStyle(Color.latte)
                }
                Text(l.text)
                    .font(big ? Font.system(size:30) : Font.brew(15))
                    .foregroundStyle(ink)
                    .padding(.horizontal,big ? 0 : 11)
                    .padding(.vertical,big ? 0 : 7)
                    .background(fill,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                    .opacity(l.pending ? 0.6 : 1)
            }
            if !l.mine { Spacer(minLength:40) }
        }
    }

    @MainActor private func send(_ raw:String,fromField:Bool) {
        let t = raw.replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        if fromField { text = "" }
        sending = true
        problem = ""
        Task { @MainActor in
            let said = await together.say(t)
            sending = false
            if let said { problem = said }
        }
    }
}
