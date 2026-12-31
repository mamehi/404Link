// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// What plays on this Mac, in any app or browser. macOS tells it only to its own programs, so its perl loads a helper that prints
/// it (mediaremote-adapter, see its ORIGIN and LICENSE).
final class Players {
    /// Things without an album too: videos, streams, podcasts.
    static let videosKey = "videos"
    /// How much later the words are to come, in tenths of a second: wireless speakers are behind.
    static let laterKey = "later"

    private let changed: (Song?, Place) -> Void
    private var stream: Process?, unread = Data(), known: [String: Any] = [:]
    private var artwork = "", cover: Data?

    init(changed: @escaping (Song?, Place) -> Void) { self.changed = changed }

    func start() {
        let pipe = Pipe()
        guard let process = Self.adapter(["stream", "--micros", "--debounce=80"], output: pipe) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.start() }
            return
        }
        stream = process
        unread = Data()
        known = [:]
        pipe.fileHandleForReading.readabilityHandler = { [weak self] file in
            let data = file.availableData
            if data.isEmpty { file.readabilityHandler = nil }
            DispatchQueue.main.async { self?.read(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.start() }
        }
    }

    func stop() {
        stream?.terminationHandler = nil
        stream?.terminate()
    }

    /// A button pressed on the hub.
    func press(_ what: String, _ position: Double) {
        let commands = ["play": "0", "pause": "1", "next": "4", "previous": "5"]
        if let command = commands[what] { Self.adapter(["send", command]) }
        if what == "seek" { Self.adapter(["seek", String(Int(max(0, position) * 1_000_000))]) }
    }

    @discardableResult
    private static func adapter(_ arguments: [String], output: Pipe? = nil) -> Process? {
        let bundle = Bundle.main.bundleURL.appending(path: "Contents"), process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [bundle.appending(path: "Resources/mediaremote-adapter.pl").path, bundle.appending(path: "Frameworks/MediaRemoteAdapter.framework").path] + arguments
        process.standardOutput = output ?? FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        return process
    }

    private func read(_ data: Data) {
        unread.append(data)
        while let end = unread.firstIndex(of: 10) {
            let line = unread[unread.startIndex..<end]
            unread = Data(unread[(end + 1)...])
            guard let told = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let payload = told["payload"] as? [String: Any] else { continue }
            known = Self.merged(known, payload, isDiff: told["diff"] as? Bool ?? false)
            tell()
        }
    }

    /// Again, after the switch for videos was changed.
    func tell() {
        guard var song = Self.song(known), !song.album.isEmpty || UserDefaults.standard.bool(forKey: Self.videosKey) else { return changed(nil, Place()) }
        let picture = known["artworkData"] as? String ?? ""
        if picture != artwork {
            artwork = picture
            cover = Data(base64Encoded: picture).flatMap(Self.small)
        }
        song.cover = cover
        var place = Self.place(known)
        place.position -= Double(UserDefaults.standard.integer(forKey: Self.laterKey)) / 10
        changed(song, place)
    }

    // MARK: What the helper prints

    /// A null takes the value away.
    private static func merged(_ known: [String: Any], _ told: [String: Any], isDiff: Bool) -> [String: Any] {
        (isDiff ? known : [:]).merging(told) { $1 }.filter { !($0.value is NSNull) }
    }

    private static func song(_ known: [String: Any]) -> Song? {
        guard let title = known["title"] as? String, !title.isEmpty else { return nil }
        let enabled = (known["supportedCommands"] as? [[String: Any]] ?? []).filter { $0["enabled"] as? Bool == true }.compactMap { $0["id"] as? Int }
        return Song(title: title, artist: known["artist"] as? String ?? "", album: known["album"] as? String ?? "", duration: seconds(known["durationMicros"]),
                    can: [(24, "seek"), (4, "next"), (5, "previous")].filter { enabled.contains($0.0) }.map(\.1))
    }

    private static func place(_ known: [String: Any]) -> Place {
        let speed = (known["playbackRate"] as? NSNumber)?.doubleValue ?? 1, told = seconds(known["timestampEpochMicros"])
        return Place(playing: known["playing"] as? Bool ?? false, speed: speed > 0 ? speed : 1, position: seconds(known["elapsedTimeMicros"]),
                     since: told > 0 ? Date(timeIntervalSince1970: told) : Date())
    }

    private static func seconds(_ micros: Any?) -> Double { ((micros as? NSNumber)?.doubleValue ?? 0) / 1_000_000 }

    /// A JPEG of at most 640 px.
    private static func small(_ picture: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary)
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    /// 404Link --check
    static func check() {
        let first = merged([:], ["title": "A", "artist": "B", "album": "C", "durationMicros": 180_000_000, "playing": true, "playbackRate": 1,
                                 "elapsedTimeMicros": 10_000_000, "timestampEpochMicros": (Date().timeIntervalSince1970 - 5) * 1_000_000,
                                 "supportedCommands": [["id": 4, "enabled": true], ["id": 5, "enabled": false], ["id": 24, "enabled": true]]], isDiff: false)
        precondition(song(first) == Song(title: "A", artist: "B", album: "C", duration: 180, can: ["seek", "next"]))
        precondition(abs(place(first).now - 15) < 1)
        let paused = merged(first, ["playing": false, "playbackRate": 0, "elapsedTimeMicros": 20_000_000, "album": NSNull()], isDiff: true)
        precondition(song(paused)?.title == "A" && song(paused)?.album == "" && place(paused).now == 20)
        precondition(song(merged(paused, [:], isDiff: false)) == nil)
        print("Players OK")
    }
}
