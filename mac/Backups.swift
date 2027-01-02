// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CryptoKit
import Foundation

/// Backups of the hub, as it sends them every night. They are locked with a password that only its owner knows; this Mac just keeps the last few.
final class Backups: ObservableObject {
    static let kept = 7, most = 14, largest = 64 << 20
    @Published private(set) var isEmpty = true
    let root: URL
    private var fetching: Set<String> = []
    private let session: URLSession = {
        let plain = URLSessionConfiguration.ephemeral
        plain.timeoutIntervalForRequest = 30
        plain.connectionProxyDictionary = [:] // it is in this network
        return URLSession(configuration: plain)
    }()

    init(root: URL) {
        self.root = root
        isEmpty = all().isEmpty
    }

    /// No folder, nothing hidden, nothing that leads elsewhere.
    static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 120 && !name.hasPrefix(".") && !name.contains("/") && !name.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }

    /// Of every hub, the newest first.
    func all() -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return Self.newest(folders.flatMap(Self.files))
    }

    private static func files(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
    }

    private static func newest(_ files: [URL]) -> [URL] {
        func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return files.map { ($0, date($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private func folder(_ hub: String) -> URL { root.appending(path: Self.isName(hub) ? hub : "Hub") }

    /// Gets it from the hub unless it is here already; `done` once it is kept.
    func fetch(_ name: String, size: Int, sum: Data, hub: String, from: URL, done: @escaping () -> Void) {
        guard Self.isName(name), size > 0, size <= Self.largest else { return }
        let file = folder(hub).appending(path: name)
        if let known = try? Data(contentsOf: file), Data(SHA256.hash(data: known)) == sum { return done() }
        guard fetching.insert(name).inserted else { return }
        session.dataTask(with: from) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching.remove(name)
                guard let data, data.count == size, self.keep(data, sum: sum, file) else { return } // the hub asks again
                done()
            }
        }.resume()
    }

    private func keep(_ data: Data, sum: Data, _ file: URL) -> Bool {
        guard Data(SHA256.hash(data: data)) == sum else { return false }
        let folder = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch { return false }
        for old in Self.newest(Self.files(folder)).dropFirst(Self.kept) { try? FileManager.default.removeItem(at: old) }
        isEmpty = false
        return true
    }

    /// Brings one back to the hub that asks for it.
    func give(_ name: String, to: URL, origin: String) {
        guard let file = all().first(where: { $0.lastPathComponent == name }), fetching.insert("give " + name).inserted else { return }
        var request = URLRequest(url: to)
        request.httpMethod = "POST"
        request.setValue(origin, forHTTPHeaderField: "Origin")
        session.uploadTask(with: request, fromFile: file) { [weak self] _, _, _ in
            DispatchQueue.main.async { self?.fetching.remove("give " + name) }
        }.resume()
    }

    func show() { NSWorkspace.shared.open(root) }

    static func check() {
        precondition(isName("Hub 2027-01-03 0400.backup") && !isName("") && !isName("../x") && !isName(".x") && !isName("a/b") && !isName("a\nb"))
        let root = FileManager.default.temporaryDirectory.appending(path: "backups-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let backups = Backups(root: root), folder = root.appending(path: "Hub")
        let data = Data("locked".utf8), sum = Data(SHA256.hash(data: data))
        precondition(backups.isEmpty && !backups.keep(data, sum: Data(), folder.appending(path: "bad")) && backups.all().isEmpty)
        for day in 1...9 {
            let file = folder.appending(path: "\(day)")
            precondition(backups.keep(data, sum: sum, file))
            try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(day))], ofItemAtPath: file.path)
        }
        // Written now, so the ninth was the newest when the last was pruned.
        precondition(backups.all().map(\.lastPathComponent) == ["9", "8", "7", "6", "5", "4", "3"])
        print("Backups OK")
    }
}
