// SPDX-License-Identifier: GPL-3.0-or-later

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
        } else if arguments.count > 2, arguments[1] == "--headless" {
            Headless.run(store: URL(fileURLWithPath: arguments[2]), code: arguments.count > 3 ? arguments[3] : nil)
        } else {
            LinkApp.main()
        }
    }
}

struct LinkApp: App {
    @NSApplicationDelegateAdaptor private var opener: Opener

    /// The sign in the menu bar is the opener's, for MenuBarExtra knows no right click; an app of SwiftUI needs a scene all the same.
    var body: some Scene {
        Settings { EmptyView() }.commands {
            CommandGroup(replacing: .appSettings) {}
            CommandGroup(replacing: .appInfo) { Button(L("404Link 정보", "About 404Link"), action: opener.about) }
        }
    }
}

/// The sign in the menu bar: a click unfolds the panel below it, a right click has a menu to open it as a window. The window also comes
/// whenever the app is opened, for a new sign in the menu bar alone is easily missed. The app is in the Dock as long as the window is open
/// and goes on in the menu bar after that.
final class Opener: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?, aboutWindow: NSWindow?
    private let sign = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let menu = NSMenu()

    func applicationDidFinishLaunching(_: Notification) {
        Model.shared.start()
        popover.behavior = .transient
        popover.contentViewController = panel(padding: 16)
        menu.addItem(withTitle: L("창으로 열기", "Open as window"), action: #selector(show), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("404Link 정보", "About 404Link"), action: #selector(about), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("404Link 종료", "Quit 404Link"), action: #selector(NSApplication.terminate), keyEquivalent: "")
        sign.button?.image = drawing("mark", height: 11)
        sign.button?.setAccessibilityLabel("404Link")
        sign.button?.target = self
        sign.button?.action = #selector(clicked)
        sign.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        show()
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        show()
        return false
    }

    func applicationWillTerminate(_: Notification) { Model.shared.stop() }

    func windowWillClose(_: Notification) { NSApp.setActivationPolicy(.accessory) }

    @objc private func clicked(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.close()
            sign.menu = menu // only for now: with a menu of its own a plain click would open it too
            button.performClick(nil)
            sign.menu = nil
        } else if popover.isShown {
            popover.close()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func panel(padding: Double) -> NSViewController {
        NSHostingController(rootView: Panel(model: .shared, link: Model.shared.link).frame(width: 300).padding(padding))
    }

    @objc func about() {
        popover.close()
        if aboutWindow == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: About().ignoresSafeArea()))
            new.title = L("404Link 정보", "About 404Link")
            new.styleMask = [.titled, .closable, .fullSizeContentView]
            new.titleVisibility = .hidden
            new.titlebarAppearsTransparent = true
            new.isMovableByWindowBackground = true
            new.isReleasedWhenClosed = false
            new.center()
            aboutWindow = new
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func show() {
        popover.close()
        if window == nil {
            let new = NSWindow(contentViewController: panel(padding: 24))
            new.title = "404Link"
            new.styleMask = [.titled, .closable, .miniaturizable]
            new.isReleasedWhenClosed = false
            new.center()
            new.delegate = self
            window = new
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// From images/, in the colour of the text around it.
func drawing(_ name: String, height: Double) -> NSImage {
    guard let image = Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:)) else { return NSImage() }
    image.size = NSSize(width: height * image.size.width / image.size.height, height: height)
    image.isTemplate = true
    return image
}

final class Model: ObservableObject {
    static let shared = Model()

    let link = Link(store: URL.applicationSupportDirectory.appending(path: "404Link/paired.json"))
    @Published private(set) var song: Song?
    private var players: Players?

    func start() {
        let players = Players { [weak self] song, place in
            self?.song = song
            self?.link.tell(song, place)
        }
        self.players = players
        link.pressed = players.press
        players.start()
        link.start()
    }

    func stop() { players?.stop() }

    func tellAgain() { players?.tell() }
}

struct Panel: View {
    @ObservedObject var model: Model
    @ObservedObject var link: Link
    @State private var code = ""
    @AppStorage(Players.videosKey) private var videos = false
    @AppStorage(Players.laterKey) private var later = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(nsImage: drawing("logo", height: 40)).accessibilityLabel("404Link")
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
                Text(L("맥에서 노래를 틀면 기기에 가사가 나와요.", "Play a song on this Mac to see its lyrics there.")).font(.callout)
            }
            HStack {
                Text(L("가사 싱크", "Lyrics timing"))
                Spacer()
                Button { later = 0 } label: {
                    Text(later == 0 ? L("그대로", "As is") : String(format: "%@ %.1f", later > 0 ? L("늦게", "Later") : L("빠르게", "Earlier"), Double(abs(later)) / 10) + L("초", " s")).monospacedDigit()
                }.buttonStyle(.plain).help(L("누르면 처음대로", "Click to reset"))
                Stepper("", value: $later, in: -50...50).labelsHidden()
            }.onChange(of: later) { model.tellAgain() }
            Toggle(L("동영상도 보내기", "Send videos too"), isOn: $videos).onChange(of: videos) { model.tellAgain() }
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("연결할 기기", "Choose a device")).font(.headline)
            if link.hubs.isEmpty { Text(L("기기에서 설정 > 컴퓨터 연결을 켜 주세요. 그래도 안 보이면 맥의 시스템 설정 > 개인정보 보호 및 보안 > 로컬 네트워크에서 404Link를 허용해 주세요.", "On the device, turn on Settings > Computer. Still nothing? Allow 404Link in System Settings > Privacy & Security > Local Network.")).font(.callout).foregroundStyle(.secondary) }
            ForEach(link.hubs) { hub in
                Button { code = ""; link.pair(hub) } label: { Label(hub.name, systemImage: "display").frame(maxWidth: .infinity, alignment: .leading) }.controlSize(.large)
            }
        }
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch link.pairing {
            case .asking, .checking: ProgressView().frame(maxWidth: .infinity)
            case .closed, .failed:
                Text(link.pairing == .closed ? L("기기에 기호가 떠 있지 않아요. 기기에서 기호를 새로 띄운 뒤 다시 해 주세요.", "The device shows no symbols. Show new ones there and try again.")
                    : L("기기가 답하지 않아요. 같은 네트워크에 있는지 확인해 주세요.", "The device does not answer. Is it on the same network?"))
                Button(L("다시 하기", "Try again")) { code = ""; link.pairAgain() }
            default:
                Text(L("기기에 보이는 기호 4개를 순서대로 눌러 주세요", "Enter the four symbols shown on the device")).font(.headline)
                if case .wrong(let left) = link.pairing { Text(L("맞지 않아요. \(left)번 더 할 수 있어요.", "Not right. \(left) tries left.")).foregroundStyle(.red) }
                symbols
            }
        }
        .onChange(of: link.pairing) { if case .wrong = link.pairing { code = "" } }
    }

    private var symbols: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 12) {
                    ForEach(Array(code.enumerated()), id: \.offset) { SuitShape(suit: String($1)).fill(.white).frame(width: 28, height: 28) }
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(L("입력한 기호 \(code.count)개", "\(code.count) entered"))
                Key(label: L("지우기", "Delete")) { code = String(code.dropLast()) } picture: { Image(systemName: "arrow.left").font(.system(size: 22, weight: .heavy)) }
                    .frame(width: 60).disabled(code.isEmpty)
            }
            HStack(spacing: 10) {
                ForEach(Link.suits, id: \.self) { suit in
                    Key(label: ["♠": L("스페이드", "Spade"), "♥": L("하트", "Heart"), "♦": L("다이아몬드", "Diamond"), "♣": L("클로버", "Club")][suit]!) {
                        guard code.count < Link.codeLength else { return }
                        code += suit
                        if code.count == Link.codeLength { link.enter(code) }
                    } picture: { SuitShape(suit: suit).frame(width: 30, height: 30) }
                }
            }
        }
    }
}

/// A white key with a dark sign, in light and dark alike.
struct Key<Picture: View>: View {
    let label: String, action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            picture.foregroundStyle(Color(white: 0.16)).frame(maxWidth: .infinity, minHeight: 56)
                .background(.white, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(.black.opacity(0.12)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

/// Drawn, for some fonts have the suits only as emoji.
struct SuitShape: Shape {
    let suit: String

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x / 24 * rect.width, y: rect.minY + y / 24 * rect.height) }
        func curve(_ c: [Double]) { path.addCurve(to: point(c[4], c[5]), control1: point(c[0], c[1]), control2: point(c[2], c[3])) }
        func line(_ x: Double, _ y: Double) { path.addLine(to: point(x, y)) }
        switch suit {
        case "♠":
            path.move(to: point(12, 2))
            curve([9, 7, 4, 9, 4, 14])
            curve([4, 16, 6, 18, 8, 18])
            curve([9, 18, 10, 18, 11, 17])
            curve([11, 17, 11.32, 19, 9, 22])
            line(15, 22)
            curve([13, 19, 13, 17, 13, 17])
            curve([14, 18, 15, 18, 16, 18])
            curve([18, 18, 20, 16, 20, 14])
            curve([20, 9, 15, 7, 12, 2])
        case "♥":
            path.move(to: point(12, 21.35))
            line(10.55, 20.03)
            curve([5.4, 15.36, 2, 12.27, 2, 8.5])
            curve([2, 5.41, 4.42, 3, 7.5, 3])
            curve([9.24, 3, 10.91, 3.81, 12, 5.08])
            curve([13.09, 3.81, 14.76, 3, 16.5, 3])
            curve([19.58, 3, 22, 5.41, 22, 8.5])
            curve([22, 12.27, 18.6, 15.36, 13.45, 20.03])
            line(12, 21.35)
        case "♦":
            path.move(to: point(19, 12))
            line(12, 22)
            line(5, 12)
            line(12, 2)
        default:
            path.move(to: point(12, 2))
            curve([14.3, 2, 16.3, 4, 16.3, 6.2])
            curve([16.21, 8.77, 14.34, 9.83, 14.04, 10])
            curve([15.04, 9.5, 16.5, 9.5, 16.5, 9.5])
            curve([19, 9.5, 21, 11.3, 21, 13.8])
            curve([21, 16.3, 19, 18, 16.5, 18])
            curve([16.5, 18, 15, 18, 13, 17])
            curve([13, 17, 12.7, 19, 15, 22])
            line(9, 22)
            curve([11.3, 19, 11, 17, 11, 17])
            curve([9, 18, 7.5, 18, 7.5, 18])
            curve([5, 18, 3, 16.3, 3, 13.8])
            curve([3, 11.3, 5, 9.5, 7.5, 9.5])
            curve([7.5, 9.5, 8.96, 9.5, 9.96, 10])
            curve([9.66, 9.83, 7.79, 8.77, 7.7, 6.2])
            curve([7.7, 4, 9.7, 2, 12, 2])
        }
        path.closeSubpath()
        return path
    }
}

/// 404Link --headless FILE [CODE]: without a window; pairs with the first hub when there is a code and keeps the pairing in FILE.
enum Headless {
    static func run(store: URL, code: String?) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let link = Link(store: store)
        var song: Song?
        let players = Players { song = $0; link.tell($0, $1) }
        link.pressed = { print("pressed", $0, $1); players.press($0, $1) }
        players.start()
        link.start()
        var last = ""
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            if let code, link.paired == nil {
                if link.pairing == .none, let hub = link.hubs.first { link.pair(hub) }
                if link.pairing == .code { link.enter(code) }
                if case .wrong = link.pairing { print("wrong"); exit(1) }
                if link.pairing == .failed || link.pairing == .closed { print(link.pairing); exit(1) }
            }
            let now = "hubs \(link.hubs.count) paired \(link.paired != nil) connected \(link.isConnected) stranger \(link.isStranger) "
                + "song \(song != nil) cover \(song?.cover?.count ?? 0) can \(song?.can ?? [])"
            if now != last { print(now) }
            last = now
        }
        RunLoop.main.run()
    }
}
