// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How much of a Claude subscription is used, for the hub to show. Claude Code itself is asked (`/usage`), which costs nothing of it; its
/// sign-in is neither read nor sent.
enum Usage {
    static let key = "claude"
    static let every = 300.0

    struct Meter: Equatable { var kind: String, name: String, percent: Int32, resets: Int32 }
    struct Report: Equatable { var requests: Int32, meters: [Meter] }

    /// Where Claude Code installs itself, then where Homebrew and npm put it.
    static let program: URL? = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }

    /// Takes some seconds; not on the main queue. Nil when there is no answer.
    static func ask() -> Report? {
        guard let program else { return nil }
        let empty = FileManager.default.temporaryDirectory.appending(path: "404Link-usage"), pipe = Pipe(), process = Process()
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        process.executableURL = program
        process.arguments = ["--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "-p", "/usage"]
        process.currentDirectoryURL = empty
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 90) { if process.isRunning { process.terminate() } }
        let answer = try? JSONSerialization.jsonObject(with: pipe.fileHandleForReading.readDataToEndOfFile()) as? [String: Any]
        return (answer?["result"] as? String).flatMap { report($0, now: Date()) }
    }

    static func report(_ text: String, now: Date) -> Report? {
        let meters = text.matches(of: #/(?m)^Current (session|week)(?: \((.+?)\))?: (\d+)% used(.*)$/#).prefix(6).map { found in
            let name = String(found.2 ?? "")
            return Meter(kind: String(found.1), name: found.1 == "session" || name == "all models" ? "" : name, percent: Int32(found.3) ?? 0, resets: reset(String(found.4), now))
        }
        let requests = text.firstMatch(of: #/(?m)^Last 24h · ([\d,]+) requests/#).flatMap { Int32($0.1.replacing(",", with: "")) }
        return meters.isEmpty ? nil : Report(requests: requests ?? 0, meters: meters)
    }

    /// In seconds since 1970, 0 when it has not begun. Without a year it is the next such day.
    private static func reset(_ text: String, _ now: Date) -> Int32 {
        guard let found = text.firstMatch(of: #/resets (?:([A-Z][a-z]{2}) (\d+)(?:, (\d{4}))?(?:,| at) )?(\d+)(?::(\d+))?(am|pm) \((.+?)\)/#), let zone = TimeZone(identifier: String(found.7)) else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        parts.hour = Int(found.4)! % 12 + (found.6 == "pm" ? 12 : 0)
        parts.minute = found.5.flatMap { Int($0) } ?? 0
        guard let month = found.1, let day = found.2 else {
            guard let today = calendar.date(from: parts), let next = calendar.date(byAdding: .day, value: 1, to: today) else { return 0 }
            return Int32((today > now ? today : next).timeIntervalSince1970)
        }
        parts.month = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(separator: " ").firstIndex(of: month).map { $0 + 1 }
        parts.day = Int(day)
        if let year = found.3 { parts.year = Int(year) }
        guard let at = calendar.date(from: parts) else { return 0 }
        guard found.3 == nil, at < now.addingTimeInterval(-86_400) else { return Int32(at.timeIntervalSince1970) }
        return Int32((calendar.date(byAdding: .year, value: 1, to: at) ?? at).timeIntervalSince1970)
    }

    /// 404Link --check
    static func check() {
        func at(_ text: String) -> Int32 { Int32(ISO8601DateFormatter().date(from: text + ":00+09:00")!.timeIntervalSince1970) }
        let now = Date(timeIntervalSince1970: Double(at("2027-01-01T01:00")))
        let told = report("""
            Current session: 38% used · 2h 26m of 5h · resets Jan 1 at 3:50am (Asia/Seoul)
            Current week (all models): 22% used · day 1 of 7 · resets Jan 7 at 11am (Asia/Seoul)
            Current week (Fable): 0% used · resets Oct 18, 10pm (Asia/Seoul)
            Last 24h · 1,234 requests
            """, now: now)
        precondition(told == Report(requests: 1234, meters: [Meter(kind: "session", name: "", percent: 38, resets: at("2027-01-01T03:50")),
                                                             Meter(kind: "week", name: "", percent: 22, resets: at("2027-01-07T11:00")),
                                                             Meter(kind: "week", name: "Fable", percent: 0, resets: at("2027-10-18T22:00"))]), "\(String(describing: told))")
        precondition(reset("resets 12:30pm (Asia/Seoul)", now) == at("2027-01-01T12:30") && reset("resets 12:30am (Asia/Seoul)", now) == at("2027-01-02T00:30"))
        precondition(reset("resets Jan 5 at 12am (Asia/Seoul)", Date(timeIntervalSince1970: Double(at("2026-12-30T12:00")))) == at("2027-01-05T00:00"))
        precondition(report("Spend limit: 21% used", now: now) == nil && report("Current session: 0% used", now: now)?.meters[0].resets == 0)
        print("Usage OK")
    }
}
