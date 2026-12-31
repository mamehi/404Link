import AppKit
import SwiftUI

/// Korean or English, as the Mac is set.
func L(_ korean: String, _ english: String) -> String { Locale.preferredLanguages.first?.hasPrefix("ko") == true ? korean : english }

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--check") {
            Osc.check()
            Players.check()
        } else if arguments.count > 2, arguments[1] == "--demo" {
            Demo.run(store: URL(fileURLWithPath: arguments[2]), code: arguments.count > 3 ? arguments[3] : nil)
        } else {
            LinkApp.main()
        }
    }
}

struct LinkApp: App {
    @StateObject private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            Panel(model: model, link: model.link).frame(width: 300).padding(16)
        } label: {
            Image(systemName: model.link.isConnected ? "music.note.tv.fill" : "music.note.tv").accessibilityLabel("404Link")
        }.menuBarExtraStyle(.window)
    }
}

final class Model: ObservableObject {
    let link: Link
    @Published private(set) var song: Song?
    private var players: Players?, watch: Any?

    init() {
        link = Link(store: URL.applicationSupportDirectory.appending(path: "404Link/paired.json"))
        watch = link.objectWillChange.sink { [weak self] in self?.objectWillChange.send() } // for the picture in the menu bar
        players = Players { [weak self] song, place in
            self?.song = song
            self?.link.tell(song, place)
        }
        link.start()
    }
}

struct Panel: View {
    @ObservedObject var model: Model
    @ObservedObject var link: Link
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if link.pairing != .none { pairing } else if let paired = link.paired { connected(paired) } else { choose }
            Divider()
            HStack {
                if link.paired != nil, link.pairing == .none { Button(L("연결 끊기", "Disconnect"), action: link.forget) }
                if link.pairing != .none { Button(L("취소", "Cancel"), action: link.endPairing) }
                Spacer()
                Button(L("종료", "Quit")) { NSApp.terminate(nil) }
            }.buttonStyle(.borderless)
        }
    }

    private func connected(_ paired: Link.Paired) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(paired.hub, systemImage: link.isConnected ? "checkmark.circle.fill" : "circle.dotted").font(.headline)
            Text(link.isStranger ? L("기기에서 연결이 지워졌어요. 연결을 끊고 다시 연결해 주세요.", "The device no longer knows this Mac. Disconnect and pair again.")
                : link.isConnected ? L("연결됨", "Connected") : L("찾는 중… 같은 네트워크에 있는지 확인해 주세요.", "Looking… Is it on the same network?")).font(.callout).foregroundStyle(.secondary)
            if let song = model.song {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).fontWeight(.semibold)
                    Text(song.artist).foregroundStyle(.secondary)
                }.lineLimit(1)
            } else {
                Text(L("Apple Music이나 Spotify에서 노래를 틀면 기기에 가사가 나와요.", "Play a song in Apple Music or Spotify to see its lyrics there.")).font(.callout)
            }
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("연결할 기기", "Choose a device")).font(.headline)
            if link.hubs.isEmpty { Text(L("기기에서 설정 > 컴퓨터 연결을 켜 주세요.", "On the device, turn on Settings > Computer.")).font(.callout).foregroundStyle(.secondary) }
            ForEach(link.hubs) { hub in
                Button { code = ""; link.pair(hub) } label: { Label(hub.name, systemImage: "display").frame(maxWidth: .infinity, alignment: .leading) }.controlSize(.large)
            }
        }
    }

    @State private var length = 6

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch link.pairing {
            case .asking, .checking: ProgressView().frame(maxWidth: .infinity)
            case .failed:
                Text(L("연결하지 못했어요. 기기에서 새 코드를 띄운 뒤 다시 해 주세요.", "Not connected. Show a new code on the device and try again."))
            default:
                Text(length == 4 ? L("기기에 보이는 순서대로 눌러 주세요", "Press them in the order the device shows") : L("기기에 보이는 숫자 6개", "The 6 digits on the device")).font(.headline)
                if case .wrong(let left) = link.pairing { Text(L("맞지 않아요. \(left)번 더 할 수 있어요.", "Not right. \(left) tries left.")).foregroundStyle(.red) }
                if length == 4 { suits } else { digits }
            }
        }
        .onChange(of: link.pairing, initial: true) { _, now in
            if case .code(let asked) = now { length = asked }
            if case .wrong = now { code = "" }
        }
    }

    private var digits: some View {
        TextField("000000", text: $code).font(.system(size: 30, weight: .semibold).monospacedDigit()).multilineTextAlignment(.center)
            .onChange(of: code) { _, typed in
                let clean = String(typed.filter { $0.isASCII && $0.isNumber }.prefix(length))
                if clean != typed { code = clean } else if clean.count == length { link.enter(clean) }
            }
    }

    private var suits: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ForEach(0..<length, id: \.self) { index in
                    let shown = index < code.count ? String(Array(code)[index]) : "·"
                    Text(shown + "\u{fe0e}").font(.system(size: 30)).foregroundStyle(color(shown)).frame(width: 34)
                }
            }.frame(maxWidth: .infinity)
            HStack(spacing: 8) {
                ForEach(Link.suits, id: \.self) { suit in
                    Button {
                        guard code.count < length else { return }
                        code += suit
                        if code.count == length { link.enter(code) }
                    } label: { Text(suit + "\u{fe0e}").font(.system(size: 26)).foregroundStyle(color(suit)).frame(maxWidth: .infinity, minHeight: 40) }
                        .accessibilityLabel(["♠": L("스페이드", "Spade"), "♥": L("하트", "Heart"), "♦": L("다이아몬드", "Diamond"), "♣": L("클로버", "Club")][suit]!)
                }
            }
        }
    }

    private func color(_ suit: String) -> Color { suit == "♥" || suit == "♦" ? .red : .primary }
}

/// 404Link --demo FILE [CODE]: pairs when there is a code, then tells of a made-up song for 40 s and prints the buttons pressed on the hub.
enum Demo {
    static func run(store: URL, code: String?) {
        let link = Link(store: store)
        var place = Place(playing: true, position: 30), song = Song(title: "404Link Demo", artist: "Nobody", album: "Test", duration: 200, can: ["seek", "next", "previous"])
        song.cover = picture()
        link.pressed = { what, position in
            print("pressed", what, position)
            place.position = what == "seek" ? position : place.now
            place.since = Date()
            if what == "play" || what == "pause" { place.playing = what == "play" }
            link.tell(song, place)
        }
        link.start()
        link.tell(song, place)
        var last = ""
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            if let code, link.paired == nil {
                if link.pairing == .none, let hub = link.hubs.first { link.pair(hub) }
                if case .code = link.pairing { link.enter(code) }
                if case .wrong = link.pairing { print("wrong"); exit(1) }
                if link.pairing == .failed { print("failed"); exit(1) }
            }
            let now = "hubs \(link.hubs.count) paired \(link.paired != nil) connected \(link.isConnected) stranger \(link.isStranger)"
            if now != last { print(now) }
            last = now
        }
        setvbuf(stdout, nil, _IOLBF, 0)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 40))
    }

    private static func picture() -> Data? {
        let size = 640
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGradient(starting: .systemIndigo, ending: .systemTeal)?.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 60)
        ("404" as NSString).draw(at: NSPoint(x: 130, y: 230), withAttributes: [.font: NSFont.systemFont(ofSize: 200, weight: .bold), .foregroundColor: NSColor.white])
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
    }
}
