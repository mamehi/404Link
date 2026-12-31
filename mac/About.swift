// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

struct About: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112).accessibilityHidden(true)
            Image(nsImage: drawing("logo", height: 52)).accessibilityLabel("404Link").padding(.top, 8)
            Text(L("버전 ", "Version ") + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).font(.callout).foregroundStyle(.secondary).padding(.top, 2)
            Text(L("맥에서 듣는 노래의 가사를\n옆에 있는 기기에 띄워요", "The lyrics of what this Mac plays,\non the device next to it")).multilineTextAlignment(.center).padding(.top, 18)
            HStack(spacing: 14) {
                ForEach(Link.suits, id: \.self) { SuitShape(suit: $0).frame(width: 16, height: 16) }
            }.foregroundStyle(.secondary).accessibilityHidden(true).padding(.top, 16)
            VStack(spacing: 0) {
                row(L("소스 코드", "Source code"), "GitHub", URL(string: "https://github.com/mamehi/404Link"))
                Divider().padding(.horizontal, 12)
                row("404Link", "GPL 3.0", text("404Link-GPL-3.0"))
                Divider().padding(.horizontal, 12)
                row("mediaremote-adapter", "BSD 3-Clause", text("mediaremote-adapter-LICENSE"))
                Divider().padding(.horizontal, 12)
                row("Material Design Icons", "Apache 2.0", text("Material-Design-Icons-Apache-2.0"))
            }.background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12)).padding(.top, 22)
            Text(L("© 2027 mamehi. 어떤 보증도 없어요.", "© 2027 mamehi. Comes with no warranty.")).font(.caption).foregroundStyle(.secondary).padding(.top, 14)
        }.frame(width: 300).padding(EdgeInsets(top: 34, leading: 24, bottom: 0, trailing: 24))
    }

    private func text(_ name: String) -> URL? { Bundle.main.url(forResource: name, withExtension: "txt") }

    private func row(_ name: String, _ value: String, _ address: URL?) -> some View {
        Button { if let address { NSWorkspace.shared.open(address) } } label: {
            HStack {
                Text(name)
                Spacer()
                Text(value).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
