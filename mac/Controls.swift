// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreAudio
import IOKit.pwr_mgt

/// What the hub can do with this Mac besides opening apps. The number is its key in `/hub/apps`; the hub has a sign for each.
enum Control: Int32, CaseIterable {
    case mute = 1, microphone, lock, sleep, desktop, output

    private static let prefix = "control."
    var id: String { Self.prefix + String(rawValue) }

    init?(id: String) {
        guard id.hasPrefix(Self.prefix), let number = Int32(id.dropFirst(Self.prefix.count)) else { return nil }
        self.init(rawValue: number)
    }

    var name: String {
        switch self {
        case .mute: L("음소거", "Mute")
        case .microphone: L("마이크 음소거", "Mute microphone")
        case .lock: L("화면 잠금", "Lock screen")
        case .sleep: L("잠자기", "Sleep")
        case .desktop: L("바탕화면 보기", "Show desktop")
        case .output: L("소리 출력", "Sound output")
        }
    }

    var symbol: String {
        switch self {
        case .mute: "speaker.slash.fill"
        case .microphone: "mic.slash.fill"
        case .lock: "lock.fill"
        case .sleep: "moon.fill"
        case .desktop: "menubar.dock.rectangle"
        case .output: "hifispeaker.fill"
        }
    }

    /// `choice`: which output.
    func press(_ choice: Int32) {
        switch self {
        case .mute: Volume.toggle(Volume.speaker, kAudioObjectPropertyScopeOutput)
        case .microphone: Volume.toggle(Volume.microphone, kAudioObjectPropertyScopeInput)
        case .lock: Self.lockScreen()
        case .sleep:
            let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
            IOPMSleepSystem(port)
            IOServiceClose(port)
        case .desktop:
            let how = NSWorkspace.OpenConfiguration()
            how.arguments = ["1"]
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: how)
        case .output: if let output = Volume.outputs.first(where: { $0.key == choice }) { Volume.choose(output.device) }
        }
    }

    /// As its keys ^⌘Q do; there is no public way.
    private static let lockNow: (@convention(c) () -> Int32)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let found = dlsym(library, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(found, to: (@convention(c) () -> Int32).self)
    }()

    private static func lockScreen() { _ = lockNow?() }

    /// The values of `/hub/controls`.
    static var state: [Osc.Value] {
        let outputs = Volume.outputs.prefix(10)
        return [.int(Volume.isMuted(Volume.speaker, kAudioObjectPropertyScopeOutput)), .int(Volume.isMuted(Volume.microphone, kAudioObjectPropertyScopeInput)),
                .int(outputs.first { $0.device == Volume.speaker }?.key ?? 0), .int(Int32(outputs.count))]
            + outputs.flatMap { [.int($0.key), .text(String($0.name.prefix(40)))] }
    }

    static func check() {
        precondition(allCases.allSatisfy { Control(id: $0.id) == $0 } && Control(id: "com.apple.Music") == nil && Control(id: "control.9") == nil)
        precondition(lockNow != nil)
        print("Controls OK, \(Volume.outputs.count) outputs")
    }
}
