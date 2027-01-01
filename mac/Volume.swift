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

    /// How loud it was before, for what can only be muted by turning it down.
    private static var before: [AudioObjectID: Float32] = [:]

    /// 1 or 0; -1 where it can't be muted.
    static func isMuted(_ device: AudioObjectID?, _ scope: AudioObjectPropertyScope) -> Int32 {
        guard let device else { return -1 }
        if isSettable(device, kAudioDevicePropertyMute, scope) { return read(device, kAudioDevicePropertyMute, UInt32(0), scope) == 1 ? 1 : 0 }
        guard isSettable(device, level, scope), let loud: Float32 = read(device, level, 0, scope) else { return -1 }
        return loud == 0 ? 1 : 0
    }

    static func toggle(_ device: AudioObjectID?, _ scope: AudioObjectPropertyScope) {
        let muted = isMuted(device, scope)
        guard let device, muted >= 0 else { return }
        if isSettable(device, kAudioDevicePropertyMute, scope) { return write(device, kAudioDevicePropertyMute, UInt32(1 - muted), scope) }
        if muted == 0 { before[device] = read(device, level, 0, scope) }
        write(device, level, muted == 1 ? before[device] ?? 0.5 : 0, scope)
    }

    /// All that can be chosen in the menu for the sound, by name.
    static var outputs: [(key: Int32, name: String, device: AudioObjectID)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var at = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &at, 0, nil, &size) == noErr else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &at, 0, nil, &size, &all) == noErr else { return [] }
        return all.filter { read($0, kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(0)) == 1 }.compactMap { device in
            guard let id = text(device, kAudioDevicePropertyDeviceUID), let name = text(device, kAudioObjectPropertyName) else { return nil }
            return (Apps.number(Data(id.utf8)), name, device)
        }.sorted { $0.name < $1.name }
    }

    static func choose(_ device: AudioObjectID) {
        write(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, device, kAudioObjectPropertyScopeGlobal)
    }

    private static func text(_ object: AudioObjectID, _ what: AudioObjectPropertySelector) -> String? {
        var at = address(what, kAudioObjectPropertyScopeGlobal), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        return AudioObjectGetPropertyData(object, &at, 0, nil, &size, &value) == noErr ? value?.takeRetainedValue() as String? : nil
    }

    static var speaker: AudioObjectID? { chosen(kAudioHardwarePropertyDefaultOutputDevice) }
    static var microphone: AudioObjectID? { chosen(kAudioHardwarePropertyDefaultInputDevice) }

    private static func chosen(_ what: AudioObjectPropertySelector) -> AudioObjectID? {
        let found = read(AudioObjectID(kAudioObjectSystemObject), what, AudioObjectID(0), kAudioObjectPropertyScopeGlobal)
        return found == AudioObjectID(kAudioObjectUnknown) ? nil : found
    }

    private static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> Bool {
        var at = address(what, scope), can = DarwinBoolean(false)
        return AudioObjectHasProperty(object, &at) && AudioObjectIsPropertySettable(object, &at, &can) == noErr && can.boolValue
    }

    private static func read<T: Numeric>(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ empty: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> T? {
        var at = address(what, scope), value = empty, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &at, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<T: Numeric>(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ value: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) {
        var at = address(what, scope), value = value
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
