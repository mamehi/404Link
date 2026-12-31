// SPDX-License-Identifier: GPL-3.0-or-later

import Accelerate
import CoreAudio
import Foundation

/// How the sound of this Mac moves, for the hub to move with it: a few numbers twenty times a second. macOS asks the user first. Nothing
/// is recorded, and it only listens while the hub shows the sound.
final class Sound {
    static let key = "sound", bands = 24
    static var isPossible: Bool { if #available(macOS 14.2, *) { true } else { false } }
    private static let size = 1024, every = 2048, top = 190, full: Float = 90   // samples looked at, samples between two looks, the last pitch (about 9000 Hz)

    /// How strong the deepest pitches are, and how loud each band is, 0 to 100; on the queue of the sound.
    var heard: (Float, [UInt8]) -> Void = { _, _ in }

    private let queue = DispatchQueue(label: "sound"), fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)!
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    private var samples: [Float] = [], waited = 0, loudest: Float = 0
    private var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown), proc: AudioDeviceIOProcID?
    private var speaker = "", stopping: DispatchWorkItem?

    /// Listens until this has not been called for some seconds. On the main queue.
    func want() {
        guard UserDefaults.standard.bool(forKey: Self.key), #available(macOS 14.2, *) else { return }
        stopping?.cancel()
        let stop = DispatchWorkItem { [weak self] in self?.stop() }
        stopping = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: stop)
        let now = Self.speaker()
        if proc != nil, now == speaker { return }
        self.stop()
        speaker = now
        if !start() { self.stop() }
    }

    func stop() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if #available(macOS 14.2, *), tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    @available(macOS 14.2, *)
    private func start() -> Bool {
        let all = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        all.isPrivate = true
        guard !speaker.isEmpty, AudioHardwareCreateProcessTap(all, &tap) == noErr else { return false }
        let parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: "404Link", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: speaker, kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: speaker]],
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: all.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue, { [weak self] _, input, _, _, _ in self?.take(input) }) == noErr else { return false }
        return AudioDeviceStart(device, proc) == noErr
    }

    /// The tap is the last of the inputs; a speaker with a microphone of its own comes before it.
    private func take(_ input: UnsafePointer<AudioBufferList>) {
        guard let last = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last, let data = last.mData else { return }
        let channels = max(1, Int(last.mNumberChannels)), all = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(last.mDataByteSize) / 4)
        for i in stride(from: 0, to: all.count, by: channels) { samples.append(all[i]) }
        waited += all.count / channels
        guard samples.count >= Self.size, waited >= Self.every else { return }
        waited = 0
        samples = samples.suffix(Self.size)
        let (low, levels) = look(samples)
        heard(low, levels)
    }

    /// The strength of each pitch as Android gives it to the hub: 0 to 128, made louder where the volume is low.
    private func look(_ samples: [Float]) -> (Float, [UInt8]) {
        var real = [Float](repeating: 0, count: Self.size / 2), imaginary = real, strengths = real
        let windowed = vDSP.multiply(samples, window)
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                windowed.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.size / 2)) }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &strengths)
            }
        }
        strengths[0] = 0
        loudest = max(loudest * 0.995, vDSP.maximum(strengths), 0.5) // silence stays silent
        strengths = vDSP.multiply(128 / loudest, strengths)
        return (vDSP.mean(strengths[1...4]), Self.levels(strengths))
    }

    /// Every band is as wide to the ear as the next, as in the hub.
    static func levels(_ strengths: [Float]) -> [UInt8] {
        (0..<bands).map { band in
            let from = Int(pow(Double(top), Double(band) / Double(bands))), to = max(from, Int(pow(Double(top), Double(band + 1) / Double(bands))) - 1)
            return UInt8(min(100, 100 * (strengths[from...to].max()! / full).squareRoot()))
        }
    }

    private static func speaker() -> String {
        func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ empty: T) -> T? {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var value = empty, size = UInt32(MemoryLayout<T>.size)
            return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? value : nil
        }
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) else { return "" }
        return read(device, kAudioDevicePropertyDeviceUID, "" as CFString) as String? ?? ""
    }

    /// 404Link --check
    static func check() {
        let sound = Sound(), tone = { (bin: Float) in (0..<size).map { sin(2 * .pi * bin * Float($0) / Float(size)) * 0.1 } }
        let deep = sound.look(tone(2)), high = sound.look(tone(180)), none = sound.look([Float](repeating: 0, count: size))
        precondition(deep.0 > 40 && deep.1[bands - 1] == 0 && high.0 < 1 && high.1[bands - 1] == 100 && none.0 == 0 && none.1 == [UInt8](repeating: 0, count: bands), "\(deep) \(high)")
        print("Sound OK")
    }
}
