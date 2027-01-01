// SPDX-License-Identifier: GPL-3.0-or-later

import AudioToolbox
import CoreAudio

/// How loud this Mac is, as its own keys change it: that of the speakers or headphones that are chosen now, 0 to 100.
enum Volume {
    /// -1 where it can't be changed here, as with many screens.
    static var now: Int32 {
        guard let speaker, isSettable(speaker, level), let loud: Float32 = read(speaker, level, 0) else { return -1 }
        return read(speaker, kAudioDevicePropertyMute, UInt32(0)) == 1 ? 0 : Int32((max(0, min(1, loud)) * 100).rounded())
    }

    static func set(_ percent: Int) {
        guard let speaker, isSettable(speaker, level) else { return }
        write(speaker, level, Float32(max(0, min(100, percent))) / 100)
        if percent > 0, isSettable(speaker, kAudioDevicePropertyMute) { write(speaker, kAudioDevicePropertyMute, UInt32(0)) }
    }

    private static let level = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    private static var speaker: AudioObjectID? {
        let found = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0), kAudioObjectPropertyScopeGlobal)
        return found == AudioObjectID(kAudioObjectUnknown) ? nil : found
    }

    private static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ object: AudioObjectID, _ what: AudioObjectPropertySelector) -> Bool {
        var at = address(what), can = DarwinBoolean(false)
        return AudioObjectHasProperty(object, &at) && AudioObjectIsPropertySettable(object, &at, &can) == noErr && can.boolValue
    }

    private static func read<T: Numeric>(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ empty: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> T? {
        var at = address(what, scope), value = empty, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &at, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<T: Numeric>(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ value: T) {
        var at = address(what), value = value
        AudioObjectSetPropertyData(object, &at, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    /// 404Link --check; the volume stays as it is.
    static func check() {
        let before = now
        precondition((-1...100).contains(before), "\(before)")
        if before > 0 { set(Int(before)) }
        precondition(abs(now - before) <= 1, "\(before) became \(now)")
        print("Volume OK, \(before)")
    }
}
