import Foundation

/// What Apple Music and Spotify announce to every program on the Mac when a song starts, pauses or ends. Needs no permission.
/// ponytail: Apple Music does not say where in the song it is, so a jump inside a song is not noticed; no covers, no buttons, no browsers.
final class Players {
    private let changed: (Song?, Place) -> Void
    private var song: Song?, place = Place(), from = ""

    init(changed: @escaping (Song?, Place) -> Void) {
        self.changed = changed
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] in self?.take(name, $0.userInfo ?? [:]) }
        }
    }

    func take(_ player: String, _ info: [AnyHashable: Any]) {
        let state = info["Player State"] as? String ?? "", playing = state == "Playing"
        guard playing || player == from else { return } // one that is paused says nothing about the one that plays
        guard let title = info["Name"] as? String, !title.isEmpty, state != "Stopped" else {
            song = nil
            from = ""
            return changed(nil, Place())
        }
        let millis = (info["Total Time"] ?? info["Duration"]) as? NSNumber
        let new = Song(title: title, artist: info["Artist"] as? String ?? "", album: info["Album"] as? String ?? "", duration: (millis?.doubleValue ?? 0) / 1000)
        let told = (info["Playback Position"] as? NSNumber)?.doubleValue
        place = Place(playing: playing, position: told ?? (new == song && player == from ? place.now : 0))
        song = new
        from = player
        changed(new, place)
    }

    /// 404Link --check
    static func check() {
        var last: (Song?, Place) = (nil, Place())
        let players = Players { last = ($0, $1) }, music = "com.apple.Music.playerInfo", spotify = "com.spotify.client.PlaybackStateChanged"
        players.take(music, ["Player State": "Playing", "Name": "A", "Artist": "B", "Total Time": 180_000])
        precondition(last.0?.title == "A" && last.0?.duration == 180 && last.1.playing && last.1.now < 1)
        players.take(spotify, ["Player State": "Paused", "Name": "C"])
        precondition(last.0?.title == "A")
        players.take(spotify, ["Player State": "Playing", "Name": "C", "Duration": 60_000, "Playback Position": 12.5])
        precondition(last.0?.title == "C" && last.1.now >= 12.5)
        players.take(spotify, ["Player State": "Stopped"])
        precondition(last.0 == nil)
        print("Players OK")
    }
}
