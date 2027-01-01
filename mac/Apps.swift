// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CryptoKit

/// The apps and controls of this Mac that the hub has on its home screen, as they were chosen here. Only these can be used from there.
final class Apps: ObservableObject {
    struct One: Codable, Equatable, Identifiable {
        /// The bundle identifier, the path of an app without one, or that of a control.
        let id: String, name: String, path: String
        var control: Control? { Control(id: id) }
        var key: Int32 { control?.rawValue ?? Apps.number(Data(id.utf8)) }
    }

    static let most = 18
    private static let store = "apps", side = 96

    @Published private(set) var all: [One] = []
    private(set) var icons: [String: Data] = [:]
    var changed: () -> Void = {}
    private var lastPress: Int?

    init() {
        all = UserDefaults.standard.data(forKey: Self.store).flatMap { try? JSONDecoder().decode([One].self, from: $0) } ?? []
        all.forEach(draw)
    }

    var isFull: Bool { all.count >= Self.most }

    func add(_ urls: [URL]) {
        let new = urls.map { url in
            let name = FileManager.default.displayName(atPath: url.path)
            return One(id: Bundle(url: url)?.bundleIdentifier ?? url.path, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, path: url.path)
        }
        new.forEach(draw)
        save(Self.joined(all, new))
    }

    func add(_ control: Control) { save(Self.joined(all, [One(id: control.id, name: control.name, path: "")])) }

    func has(_ control: Control) -> Bool { all.contains { $0.id == control.id } }

    func remove(_ one: One) { save(all.filter { $0.id != one.id }) }

    /// The hub tells every press a few times, for packets get lost; the same one counts once.
    func open(_ key: Int, press: Int, choice: Int) {
        guard press != lastPress, let one = all.first(where: { Int($0.key) == key }) else { return }
        lastPress = press
        if let control = one.control { return control.press(Int32(truncatingIfNeeded: choice)) }
        guard let url = place(one) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Where it is now; an app may have been moved since it was chosen.
    private func place(_ one: One) -> URL? {
        if one.control != nil { return nil }
        return FileManager.default.fileExists(atPath: one.path) ? URL(fileURLWithPath: one.path) : NSWorkspace.shared.urlForApplication(withBundleIdentifier: one.id)
    }

    private func save(_ new: [One]) {
        all = new
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: Self.store)
        changed()
    }

    private func draw(_ one: One) { icons[one.id] = place(one).flatMap { Self.picture(NSWorkspace.shared.icon(forFile: $0.path)) } }

    static func joined(_ old: [One], _ new: [One]) -> [One] {
        new.reduce(old) { all, one in all.contains { $0.id == one.id } || all.count >= most ? all : all + [one] }
    }

    static func number(_ data: Data) -> Int32 { SHA256.hash(data: data).prefix(4).reduce(Int32(0)) { $0 << 8 | Int32($1) } | 1 }

    /// As PNG, without the empty edge that icons of macOS have.
    static func picture(_ icon: NSImage) -> Data? {
        func bitmap(_ side: Int, _ draw: (NSRect) -> Void) -> NSBitmapImageRep? {
            guard let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                             isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
            NSGraphicsContext.current?.imageInterpolation = .high
            draw(NSRect(x: 0, y: 0, width: side, height: side))
            NSGraphicsContext.restoreGraphicsState()
            return map
        }
        let big = 256
        guard let whole = bitmap(big, { icon.draw(in: $0) }), let bytes = whole.bitmapData else { return nil }
        let solid = 128 // less is its shadow
        var edge = big / 2
        for y in 0..<big { for x in 0..<big where Int(bytes[y * whole.bytesPerRow + x * 4 + 3]) > solid { edge = min(edge, x, y, big - 1 - x, big - 1 - y) } }
        guard edge < big / 2 else { return nil }
        let scale = Double(side) / Double(big - 2 * edge), full = Double(big) * scale, out = -Double(edge) * scale
        return bitmap(side) { _ in icon.draw(in: NSRect(x: out, y: out, width: full, height: full)) }?.representation(using: .png, properties: [:])
    }

    static func check() {
        let some = (0..<30).map { One(id: "app.\($0)", name: "\($0)", path: "/\($0)") }
        precondition(joined(Array(some[0..<2]), Array(some[1..<3])).map(\.name) == ["0", "1", "2"])
        precondition(joined([], some).count == most)
        precondition(Set(some.map(\.key)).count == some.count)
        let icon = picture(NSWorkspace.shared.icon(forFile: "/System/Applications/Calculator.app"))
        precondition(icon.flatMap(NSBitmapImageRep.init(data:))?.pixelsWide == side)
        print("Apps OK, icon \(icon?.count ?? 0) bytes")
    }
}
