// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation

/// One message of Open Sound Control 1.0, without bundles. A signed one ends with a number that only goes up (h) and a blob that
/// signs all before it: any OSC program can read it, but only the paired one can have written it. See PROTOCOL.md.
struct Osc {
    enum Value: Equatable { case int(Int32), long(Int64), float(Float), text(String), blob(Data) }
    enum Broken: Error { case message }

    static let macSize = 16, macField = 4 + macSize

    let address: String
    let values: [Value]

    static func pack(_ address: String, _ values: [Value] = []) -> Data {
        var types = ",", body = Data()
        for value in values {
            switch value {
            case .int(let number): types += "i"; body.append(bigEndian: number)
            case .long(let number): types += "h"; body.append(bigEndian: number)
            case .float(let number): types += "f"; body.append(bigEndian: number.bitPattern)
            case .text(let text): types += "s"; body.append(padded(text))
            case .blob(let data):
                types += "b"
                body.append(bigEndian: Int32(data.count))
                body.append(data)
                body.append(Data(count: (4 - data.count % 4) % 4))
            }
        }
        return padded(address) + padded(types) + body
    }

    /// Ends with a zero and is filled up with them to a multiple of four.
    private static func padded(_ text: String) -> Data {
        let bytes = Data(text.utf8)
        return bytes + Data(count: 4 - bytes.count % 4)
    }

    init(_ data: Data) throws {
        var rest = [UInt8](data)[...]
        func take(_ count: Int) throws -> [UInt8] {
            guard count >= 0, count <= rest.count else { throw Broken.message }
            defer { rest = rest.dropFirst(count) }
            return Array(rest.prefix(count))
        }
        func text() throws -> String {
            guard let end = rest.firstIndex(of: 0) else { throw Broken.message }
            let length = end - rest.startIndex
            let bytes = try take(length)
            rest = rest.dropFirst(4 - length % 4)
            return String(decoding: bytes, as: UTF8.self)
        }
        func number<T: FixedWidthInteger>(_: T.Type) throws -> T { try take(MemoryLayout<T>.size).reduce(0) { $0 << 8 | T($1) } }
        address = try text()
        let types = try text()
        guard address.hasPrefix("/"), types.hasPrefix(","), types.count <= 16 else { throw Broken.message }
        values = try types.dropFirst().map { type in
            switch type {
            case "i": return .int(Int32(bitPattern: try number(UInt32.self)))
            case "h": return .long(Int64(bitPattern: try number(UInt64.self)))
            case "f": return .float(Float(bitPattern: try number(UInt32.self)))
            case "s": return .text(try text())
            case "b":
                let length = Int(try number(UInt32.self)), data = Data(try take(length))
                rest = rest.dropFirst((4 - length % 4) % 4)
                return .blob(data)
            default: throw Broken.message
            }
        }
    }

    func text(_ index: Int) -> String? { if values.indices.contains(index), case .text(let text) = values[index] { return text }; return nil }
    func int(_ index: Int) -> Int? { if values.indices.contains(index), case .int(let number) = values[index] { return Int(number) }; return nil }
    func blob(_ index: Int) -> Data? { if values.indices.contains(index), case .blob(let data) = values[index] { return data }; return nil }
    var count: Int64? { if values.count > 1, case .long(let number) = values[values.count - 2] { return number }; return nil }

    // MARK: Signed

    static func mac(_ key: Data, _ parts: Data...) -> Data {
        var mac = HMAC<SHA256>(key: SymmetricKey(data: key))
        parts.forEach { mac.update(data: $0) }
        return Data(mac.finalize())
    }

    static func sign(_ key: Data, _ count: Int64, _ address: String, _ values: [Value] = []) -> Data {
        let data = pack(address, values + [.long(count), .blob(Data(count: macSize))])
        return data.dropLast(macSize) + mac(key, data.dropLast(macField)).prefix(macSize)
    }

    static func isSigned(_ key: Data, _ data: Data) -> Bool {
        guard data.count > macField else { return false }
        let known = mac(key, data.dropLast(macField)).prefix(macSize)
        return zip(known, data.suffix(macSize)).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0 // looks at all of it, always
    }

    /// 404Link --check
    static func check() {
        let known = pack("/oscillator/4/frequency", [.float(440)]) // the example of the specification
        precondition(known.count == 32 && known[28] == 0x43 && known[29] == 0xdc)
        let key = Data([1, 2, 3]), values: [Value] = [.text("노래"), .int(-3), .float(1.5), .blob(Data([9, 8, 7, 6, 5]))]
        let data = sign(key, 7, "/a", values), back = try! Osc(data)
        precondition(back.address == "/a" && Array(back.values.prefix(4)) == values && back.count == 7)
        precondition(isSigned(key, data) && !isSigned(Data([1, 2, 4]), data))
        for length in 0..<data.count { _ = try? Osc(data.prefix(length)) } // must not crash
        let vector = sign(Data("key".utf8), 5, "/hub/place", [.text("playing"), .float(1), .int(61000)])
        precondition(vector.map { String(format: "%02x", $0) }.joined() // as the hub writes it
            == "2f6875622f706c61636500002c73666968620000706c6179696e67003f8000000000ee48000000000000000500000010ffb924b010823260dece380acaa72cc2")
        print("Osc OK")
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(bigEndian number: T) { Swift.withUnsafeBytes(of: number.bigEndian) { append(contentsOf: $0) } }
}
