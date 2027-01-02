// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Korean or English, as the Mac is set.
func L(_ korean: String, _ english: String) -> String { Locale.preferredLanguages.first?.hasPrefix("ko") == true ? korean : english }

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if arguments.contains("--check") {
            Osc.check()
            Players.check()
            Usage.check()
            Load.check()
            Apps.check()
            Backups.check()
            Control.check()
            Sound.check()
            Volume.check()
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
        Settings { EmptyView() }.commands { CommandGroup(replacing: .appSettings) {} }
    }
}

/// The sign in the menu bar: a click unfolds the panel below it, a right click has a menu. The panel also unfolds whenever the app is
/// opened, for a new sign in the menu bar alone is easily missed.
final class Opener: NSObject, NSApplicationDelegate {
    private var aboutWindow: NSWindow?
    private let sign = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let menu = NSMenu()

    func applicationDidFinishLaunching(_: Notification) {
        Model.shared.start()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: Panel(model: .shared, link: Model.shared.link, apps: Model.shared.link.apps, backups: Model.shared.link.backups, choose: chooseApps).page())
        menu.addItem(withTitle: L("전체화면 가사", "Full screen lyrics"), action: #selector(showLyrics), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("404Link에 관하여", "About 404Link"), action: #selector(about), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("404Link 종료", "Quit 404Link"), action: #selector(NSApplication.terminate), keyEquivalent: "")
        sign.button?.image = drawing("mark", height: 11)
        sign.button?.setAccessibilityLabel("404Link")
        sign.button?.target = self
        sign.button?.action = #selector(clicked)
        sign.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: unfold) // the sign has its place in the menu bar only then
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        unfold()
        return false
    }

    func applicationWillTerminate(_: Notification) { Model.shared.stop() }

    /// The panel closes while the apps are chosen and is back after that.
    private func chooseApps() {
        popover.close()
        let chooser = NSOpenPanel()
        chooser.directoryURL = URL(fileURLWithPath: "/Applications")
        chooser.allowedContentTypes = [.applicationBundle]
        chooser.allowsMultipleSelection = true
        chooser.prompt = L("추가", "Add")
        NSApp.activate(ignoringOtherApps: true)
        chooser.begin { [weak self] answer in
            if answer == .OK { Model.shared.link.apps.add(chooser.urls) }
            self?.unfold()
        }
    }

    @objc private func showLyrics() { Model.shared.link.showLyrics() }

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
            unfold()
        }
    }

    private func unfold() {
        guard let button = sign.button, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func about() {
        popover.close()
        if aboutWindow == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: About()))
            new.title = L("404Link에 관하여", "About 404Link")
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
        Timer.scheduledTimer(withTimeInterval: Usage.every, repeats: true) { [weak self] _ in self?.askUsage() }
        askUsage()
    }

    /// Also after the switch for it was changed.
    func askUsage() {
        guard UserDefaults.standard.bool(forKey: Usage.key) else { return link.tell(nil as Usage.Report?) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let report = Usage.ask()
            DispatchQueue.main.async { if let report, UserDefaults.standard.bool(forKey: Usage.key) { self?.link.tell(report) } }
        }
    }

    func stop() {
        players?.stop()
        link.sound.stop()
    }

    func tellAgain() { players?.tell() }
}

struct Panel: View {
    @ObservedObject var model: Model
    @ObservedObject var link: Link
    @ObservedObject var apps: Apps
    @ObservedObject var backups: Backups
    let choose: () -> Void
    @State private var code = ""
    @AppStorage(Players.videosKey) private var videos = false
    @AppStorage(Players.laterKey) private var later = 0
    @AppStorage(Usage.key) private var claude = false
    @AppStorage(Sound.key) private var sound = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Image(nsImage: drawing("logo", height: 40)).accessibilityLabel("404Link")
            if link.pairing != .none { pairing } else if let paired = link.paired { connected(paired) } else { devices }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func connected(_ paired: Link.Paired) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            // Two lines whatever is in them, so that nothing below moves.
            VStack(alignment: .leading, spacing: 12) {
                Heading(title: playing.0, text: playing.1).lineLimit(1)
                Button(L("전체화면 가사", "Full screen lyrics"), action: link.showLyrics).disabled(!link.isConnected)
            }
            VStack(spacing: 12) {
                HStack {
                    Text(L("가사 싱크", "Lyrics timing"))
                    Spacer()
                    Button { later = 0 } label: { Text(timing).monospacedDigit() }.buttonStyle(.plain).foregroundStyle(.secondary).help(L("누르면 처음대로", "Click to reset"))
                    Stepper("", value: $later, in: -50...50).labelsHidden()
                }.onChange(of: later) { model.tellAgain() }
                HStack {
                    Text(L("동영상도 보내기", "Send videos too"))
                    Spacer()
                    Toggle(L("동영상도 보내기", "Send videos too"), isOn: $videos).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.onChange(of: videos) { model.tellAgain() }
                if Sound.isPossible {
                    HStack {
                        Text(L("박자 보내기", "Send the beat"))
                        Spacer()
                        Toggle(L("박자 보내기", "Send the beat"), isOn: $sound).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }.onChange(of: sound) { if !sound { link.sound.stop() } }
                }
                if Usage.program != nil {
                    HStack {
                        Text(L("Claude 사용량 보내기", "Send Claude usage"))
                        Spacer()
                        Toggle(L("Claude 사용량 보내기", "Send Claude usage"), isOn: $claude).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }.onChange(of: claude) { model.askUsage() }
                }
            }
            shortcuts
            if !backups.isEmpty {
                HStack {
                    Text(L("기기 백업", "Backups of the device"))
                    Spacer()
                    Button(L("Finder에서 보기", "Show in Finder"), action: backups.show)
                }
            }
            HStack {
                Text(paired.hub).lineLimit(1)
                Spacer()
                Button(L("연결 끊기", "Disconnect"), action: link.forget)
            }
        }
    }

    /// The apps and controls that the hub has on its home screen.
    private var shortcuts: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("기기 홈 화면", "Home screen of the device"))
                Spacer()
                Menu(L("추가", "Add")) {
                    Button(L("앱…", "Apps…"), action: choose)
                    Divider()
                    ForEach(Control.allCases.filter { !apps.has($0) }, id: \.self) { one in
                        Button { apps.add(one) } label: { Label(one.name, systemImage: one.symbol) }
                    }
                }.fixedSize().disabled(apps.isFull)
            }
            if !apps.all.isEmpty {
                ScrollView {
                    Rows {
                        ForEach(apps.all) { one in
                            HStack(spacing: 8) {
                                if let control = one.control { Image(systemName: control.symbol).frame(width: 20, height: 20).accessibilityHidden(true) }
                                if let icon = apps.icons[one.id].flatMap(NSImage.init(data:)) { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                                Text(one.name).lineLimit(1)
                                Spacer()
                                Button(L("빼기", "Remove")) { apps.remove(one) }.buttonStyle(.plain).foregroundStyle(.secondary)
                            }.padding(.horizontal, 10).frame(height: 34)
                        }
                    }
                }.frame(height: min(CGFloat(apps.all.count) * 34 + 8, 195)) // five and a half: there is more to scroll to
            }
        }
    }

    /// What is playing, or what keeps it from being shown.
    private var playing: (String, String) {
        if link.isStranger { return (L("다시 연결해야 해요", "Pair again"), L("기기에서 이 맥이 지워졌어요", "The device no longer knows this Mac")) }
        if !link.isConnected { return (L("기기를 찾고 있어요", "Looking for the device"), L("같은 네트워크에 있어야 해요", "It has to be on the same network")) }
        if let song = model.song { return (song.title, song.artist) }
        return (L("재생 중인 노래 없음", "Nothing is playing"), L("맥에서 노래를 틀면 가사가 나와요", "Play a song on this Mac to see its lyrics"))
    }

    private var timing: String {
        if later == 0 { return L("그대로", "As is") }
        let seconds = String(format: "%.1f", Double(abs(later)) / 10)
        return later > 0 ? L("\(seconds)초 늦게", "\(seconds) s later") : L("\(seconds)초 빠르게", "\(seconds) s earlier")
    }

    private var devices: some View {
        VStack(alignment: .leading, spacing: 12) {
            if link.hubs.isEmpty {
                Heading(title: L("기기를 찾고 있어요", "Looking for a device"), text: L("기기에서 컴퓨터 연결을 켜 주세요. 켰는데도 안 보이면 시스템 설정의 개인정보 보호 및 보안에서 로컬 네트워크를 허용해 주세요.", "Turn on the computer link on the device. Still nothing? Allow 404Link in System Settings, Privacy & Security, Local Network."))
            } else {
                Heading(title: L("연결할 기기를 고르세요", "Choose a device"))
                Rows { ForEach(link.hubs) { hub in Row(name: hub.name) { code = ""; link.pair(hub) } } }
            }
        }
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch link.pairing {
            case .asking, .checking: ProgressView().frame(maxWidth: .infinity)
            case .closed, .failed:
                Heading(title: link.pairing == .closed ? L("기기에 기호가 없어요", "The device shows no symbols") : L("기기가 답하지 않아요", "The device does not answer"),
                        text: link.pairing == .closed ? L("기기에서 기호를 새로 띄운 뒤 다시 해 주세요", "Show new ones there, then try again") : L("같은 네트워크에 있어야 해요", "It has to be on the same network"))
            default:
                if case .wrong(let left) = link.pairing {
                    Heading(title: L("기기에 보이는 기호를 누르세요", "Enter the symbols you see"), text: L("맞지 않아요. \(left)번 더 할 수 있어요.", "Not right. \(left) tries left."), isWrong: true)
                } else {
                    Heading(title: L("기기에 보이는 기호를 누르세요", "Enter the symbols you see"), text: L("순서대로 4개", "All four, in order"))
                }
                symbols
            }
            HStack {
                Button(L("취소", "Cancel"), action: link.endPairing)
                Spacer()
                if link.pairing == .closed || link.pairing == .failed { Button(L("다시 하기", "Try again")) { code = ""; link.pairAgain() }.keyboardShortcut(.defaultAction) }
            }.padding(.top, 12)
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
