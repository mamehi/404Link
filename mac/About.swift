// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

struct About: View {
    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Image(nsImage: drawing("logo", height: 96)).accessibilityLabel("404Link")
                Text(L("버전 ", "Version ") + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).foregroundStyle(.secondary)
            }
            Rows {
                Row(name: L("소스 코드", "Source code"), value: "GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/mamehi/404Link")!) }
                license("404Link", "GPL 3.0", "404Link-GPL-3.0")
                license("mediaremote-adapter", "BSD 3-Clause", "mediaremote-adapter-LICENSE")
                license("Material Design Icons", "Apache 2.0", "Material-Design-Icons-Apache-2.0")
                license("SUITE", "OFL 1.1", "SUITE-OFL-1.1")
            }
            Text(L("© 2027 mamehi. 보증은 없어요.", "© 2027 mamehi. No warranty.")).foregroundStyle(.secondary)
        }.page()
    }

    private func license(_ name: String, _ value: String, _ file: String) -> some View {
        Row(name: name, value: value) { if let text = Bundle.main.url(forResource: file, withExtension: "txt") { NSWorkspace.shared.open(text) } }
    }
}

struct Heading: View {
    let title: String
    var text = "", isWrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.suite(20)).fontWeight(.bold)
            if !text.isEmpty { Text(text).foregroundStyle(isWrong ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)) }
        }
    }
}

/// Rows on one ground; the corners of a marked row follow those around it.
struct Rows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }.padding(4).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Row: View {
    let name: String
    var value = ""
    let action: () -> Void
    @State private var isPointedAt = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(name)
                Spacer()
                Text(value).foregroundStyle(.secondary)
            }.lineLimit(1).padding(.horizontal, 10).frame(height: 34).contentShape(Rectangle())
                .background(isPointedAt ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).onHover { isPointedAt = $0 }
    }
}

extension View {
    /// The same width, margin and letters for everything the app shows.
    func page() -> some View { font(.suite(13)).frame(width: 300).padding(24) }
}

extension Font {
    static func suite(_ size: Double) -> Font { .custom("SUITE Variable", fixedSize: size) }
}
