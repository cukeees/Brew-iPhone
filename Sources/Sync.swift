import Foundation

struct LibraryDelta:Decodable {
    struct Revision:Decodable {
        let id:String
        let updated:Double?
    }
    let ids:[String]
    let tracks:[Revision]
    let now:Double
    func requiresRefresh(_ catalog:Catalog) -> Bool {
        if ids.count != catalog.lookup.count || ids.contains(where: { catalog.lookup[$0] == nil }) { return true }
        return tracks.contains { catalog.lookup[$0.id]?.updated != $0.updated }
    }
}

extension Player {
    // The worker's clock is authoritative. Leave a small overlap for writes during a read.
    func syncUploads() async {
        guard signedIn, !preview, !busy else { return }
        if own { if await MyMusic.shared.sync() { applyOwn() }; return }   // 6.0: own files sync text only
        let originalSession = syncID
        do {
            let since = max(0,changeCursor-5000)
            let data = try await API.call("/api/changes?since=\(Int64(since))")
            try Task.checkCancellation()
            let delta = try JSONDecoder().decode(LibraryDelta.self,from:data)
            guard syncID == originalSession, signedIn, !busy else { return }
            if delta.requiresRefresh(catalog) {
                let data = try await API.library()
                try Task.checkCancellation()
                guard syncID == originalSession, signedIn, !busy else { return }
                mobileVideos = Set(data.vm ?? [])
                installTracks(data.tracks)
            }
            changeCursor = max(changeCursor,delta.now)
        } catch {
            guard syncID == originalSession, !Task.isCancelled else { return }
            if (error as NSError).code == 401 { reset() }
            // A dropped connection must not interrupt playback. Retry on the next check.
        }
    }
    func installTracks(_ tracks:[Song]) {
        songs = tracks.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }
        if !queue.isEmpty { queue = queue.map { catalog.lookup[$0.id] ?? $0 } }
        if let playing = current, let fresh = catalog.lookup[playing.id] {
            current = fresh
            publish()
        }
    }
}
