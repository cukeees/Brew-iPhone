import CarPlay
import Combine
import MediaPlayer
import UIKit

// (1.2) Brew in the car: Home, Playlists, Albums and Artists on the car's own screen, the queue, and a heart in the player.
// Apple has to allow CarPlay for the app first (com.apple.developer.carplay-audio); until then the car shows Brew's normal player.
@objc(CarScene) final class CarScene:UIResponder,CPTemplateApplicationSceneDelegate {
    private var menu:CarMenu?
    func templateApplicationScene(_ scene:CPTemplateApplicationScene,didConnect c:CPInterfaceController) { menu = CarMenu(c,Player.main); menu?.show() }
    func templateApplicationScene(_ scene:CPTemplateApplicationScene,didDisconnectInterfaceController c:CPInterfaceController) { menu?.end(); menu = nil }
}

@MainActor final class CarMenu:NSObject,CPNowPlayingTemplateObserver {
    private let screen:CPInterfaceController?, p:Player
    private var watch:AnyCancellable?, pictures = [Task<Void,Never>](), key = 0, library = 0
    let home = CPListTemplate(title:"Brew",sections:[]), lists = CPListTemplate(title:L("Playlists"),sections:[]), albums = CPListTemplate(title:L("Albums"),sections:[]), artists = CPListTemplate(title:L("Artists"),sections:[])
    init(_ c:CPInterfaceController?,_ p:Player) {
        screen = c; self.p = p; super.init()
        home.tabTitle = L("Home"); home.tabImage = UIImage(systemName:"house.fill")
        lists.tabTitle = L("Playlists"); lists.tabImage = UIImage(systemName:"music.note.list")
        albums.tabTitle = L("Albums"); albums.tabImage = UIImage(systemName:"square.stack.fill")
        artists.tabTitle = L("Artists"); artists.tabImage = UIImage(systemName:"music.mic")
        for t in [home,lists,albums,artists] { t.emptyViewTitleVariants = [L("Nothing brewing yet")]; t.emptyViewSubtitleVariants = [L("Open Brew on your iPhone, sign in and add songs.")] }
    }
    func show() {
        fill()
        screen?.setRootTemplate(CPTabBarTemplate(templates:[home,lists,albums,artists]),animated:false,completion:nil)
        let now = CPNowPlayingTemplate.shared
        now.add(self); now.isUpNextButtonEnabled = true; now.upNextTitle = L("Queue"); buttons()
        watch = p.objectWillChange.debounce(for:.milliseconds(700),scheduler:RunLoop.main).sink { [weak self] _ in Task { @MainActor in self?.fill(); self?.buttons() } }
        Task { if !p.signedIn { await p.refresh() }; fill() }   // started by the car, with the iPhone in a pocket
    }
    func end() { watch = nil; pictures.forEach { $0.cancel() }; pictures = []; CPNowPlayingTemplate.shared.remove(self) }

    // ---------------- the four pages ----------------
    func fill() {
        SmartLists.shared.open(p.accountID)
        var h = Hasher(); h.combine(p.songs.count); h.combine(p.likes.count); h.combine(p.recent.count); for m in p.mixes { h.combine(m.id); h.combine(m.name); h.combine(m.ids.count) }; h.combine(SmartLists.shared.lists.count); h.combine(p.recent.values.max())
        let k = h.finalize(); if k == key { return }; key = k
        let recent = p.recent.keys.sorted { p.recent[$0,default:0] > p.recent[$1,default:0] }.prefix(12).compactMap { p.catalog.lookup[$0] }
        var top = [CPListItem]()
        if !p.songs.isEmpty {
            top.append(item(L("Shuffle all"),CollectionCard.count(p.songs.count),"shuffle") { [weak self] in guard let self else { return }; self.play(self.p.songs,0,"Brew",shuffle:true) })
            let liked = Self.liked(p)
            if !liked.isEmpty { top.append(item(L("Liked Songs"),CollectionCard.count(liked.count),"heart.fill") { [weak self] in self?.open(L("Liked Songs"),liked) }) }
        }
        let last = recent.enumerated().map { i,s in song(s) { [weak self] in self?.play(recent,i,"Recently played") } }
        home.updateSections([CPListSection(items:top),CPListSection(items:last,header:last.isEmpty ? nil : L("Recently played"),sectionIndexTitle:nil),
                             CPListSection(items:p.autoMixes.map(card),header:p.autoMixes.isEmpty ? nil : L("Made for you"),sectionIndexTitle:nil)].filter { !$0.items.isEmpty })
        let mixes = p.mixes.map { m -> CollectionCard in let t = m.ids.compactMap { p.catalog.lookup[$0] }; return CollectionCard(id:"mix:" + m.id,name:m.name,subtitle:CollectionCard.count(t.count),tracks:t) }
        lists.updateSections([CPListSection(items:(mixes + p.smartCards).prefix(CPListTemplate.maximumItemCount).map(card))].filter { !$0.items.isEmpty })
        // the long lists only when the library itself changed: they would jump to the top while somebody looks through them
        var l = Hasher(); l.combine(p.songs.count); l.combine(p.catalog.albums.count); l.combine(p.catalog.artists.count); let lib = l.finalize()
        if lib == library { return }; library = lib
        albums.updateSections(letters(p.catalog.albums)); artists.updateSections(letters(p.catalog.artists))
    }
    static func liked(_ p:Player) -> [Song] { p.songs.filter { p.likes.contains($0.id) }.sorted { p.likedAt[$0.id,default:0] > p.likedAt[$1.id,default:0] } }
    /// A to Z, with the letters at the side
    private func letters(_ cards:[CollectionCard]) -> [CPListSection] {
        let sorted = cards.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.prefix(CPListTemplate.maximumItemCount)
        var order = [String](), groups = [String:[CPListItem]]()
        for c in sorted {
            let f = c.name.folding(options:.diacriticInsensitive,locale:nil).uppercased().first.map(String.init) ?? "#", l = f >= "A" && f <= "Z" ? f : "#"
            if groups[l] == nil { order.append(l) }; groups[l,default:[]].append(card(c))
        }
        if order.count > CPListTemplate.maximumSectionCount { return [CPListSection(items:order.flatMap { groups[$0] ?? [] })] }
        return order.map { CPListSection(items:groups[$0] ?? [],header:$0,sectionIndexTitle:$0) }
    }
    private func card(_ c:CollectionCard) -> CPListItem { let i = item(c.name,c.subtitle,c.round ? "music.mic" : "music.note.list",c.faceSong) { [weak self] in self?.open(c.name,c.tracks) }; i.accessoryType = .disclosureIndicator; return i }
    private func song(_ s:Song,_ go:@escaping () -> Void) -> CPListItem { let i = item(s.title,s.artist,"music.note",s,go); i.isPlaying = p.current?.id == s.id; return i }
    private func item(_ a:String,_ b:String,_ symbol:String,_ face:Song? = nil,_ go:@escaping () -> Void) -> CPListItem {
        let i = CPListItem(text:a,detailText:b,image:UIImage(systemName:symbol)?.withTintColor(UIColor(red:1,green:0.56,blue:0.73,alpha:1),renderingMode:.alwaysOriginal))
        i.handler = { _,done in go(); done() }
        if let face, let url = Cover.url(face,large:false) {
            pictures.append(Task { [weak i] in
                let edge = Int(CPListItem.maximumImageSize.width * 3)
                if let img = await CoverStore.shared.load(url,edge), !Task.isCancelled { i?.setImage(img) }
            })
        }
        return i
    }
    // ---------------- a list of songs, playing, the queue ----------------
    private func open(_ name:String,_ songs:[Song]) {
        let list = Array(p.mains(songs).prefix(max(1,CPListTemplate.maximumItemCount - 1)))
        let shuffle = item(L("Shuffle"),CollectionCard.count(list.count),"shuffle") { [weak self] in self?.play(list,0,name,shuffle:true) }
        let rows = list.enumerated().map { i,s in song(s) { [weak self] in self?.play(list,i,name) } }
        screen?.pushTemplate(CPListTemplate(title:name,sections:list.isEmpty ? [] : [CPListSection(items:[shuffle]),CPListSection(items:rows)]),animated:true,completion:nil)
    }
    func play(_ songs:[Song],_ i:Int,_ from:String,shuffle:Bool = false) {
        p.begin(songs,at:i,from:from,shuffle:shuffle)
        guard let screen, screen.topTemplate !== CPNowPlayingTemplate.shared else { return }
        if screen.templates.contains(CPNowPlayingTemplate.shared) { screen.pop(to:CPNowPlayingTemplate.shared,animated:true,completion:nil) } else { screen.pushTemplate(CPNowPlayingTemplate.shared,animated:true,completion:nil) }
    }
    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ t:CPNowPlayingTemplate) {
        Task { @MainActor in
            let ahead = p.index + 1, next = Array(p.queue.dropFirst(ahead).prefix(CPListTemplate.maximumItemCount))
            let rows = next.enumerated().map { i,s in song(s) { [weak self] in guard let self, self.p.queue.indices.contains(ahead + i) else { return }; self.p.start(self.p.queue,at:ahead + i); self.screen?.popTemplate(animated:true,completion:nil) } }
            let l = CPListTemplate(title:L("Queue"),sections:rows.isEmpty ? [] : [CPListSection(items:rows)]); l.emptyViewTitleVariants = [L("Nothing after this song")]
            screen?.pushTemplate(l,animated:true,completion:nil)
        }
    }
    private var shown = ""
    private func buttons() {
        let liked = p.current.map { p.likes.contains($0.id) } ?? false, now = "\(liked)\(p.shuffled)\(p.repeatMode)"
        if now == shown { return }; shown = now
        let rc = MPRemoteCommandCenter.shared()
        rc.changeShuffleModeCommand.currentShuffleType = p.shuffled ? .items : .off
        rc.changeRepeatModeCommand.currentRepeatType = p.repeatMode == 1 ? .one : p.repeatMode == 2 ? .all : .off
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([
            CPNowPlayingShuffleButton { [weak self] _ in Task { @MainActor in self?.p.changeShuffle(); self?.buttons() } },
            CPNowPlayingImageButton(image:UIImage(systemName:liked ? "heart.fill" : "heart") ?? UIImage()) { [weak self] _ in Task { @MainActor in if let s = self?.p.current { await self?.p.like(s); self?.buttons() } } },
            CPNowPlayingRepeatButton { [weak self] _ in Task { @MainActor in self?.p.cycleRepeat(); self?.buttons() } }])
    }
}
