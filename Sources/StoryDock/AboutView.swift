import SwiftUI
import AppKit

/// "Informazioni su StoryDock" window ("About StoryDock" in English).
struct AboutView: View {
    static let windowID = "about"

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (s?, b?): return String(localized: "Versione \(s) (\(b))")
        case let (s?, nil): return String(localized: "Versione \(s)")
        default: return String(localized: "Versione di sviluppo")
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("StoryDock").font(.largeTitle.weight(.semibold))
            Text("Connect. Sync. Listen.").font(.title3).foregroundStyle(Theme.action)
            Text(version).font(.callout).foregroundStyle(Theme.muted)
            Divider().padding(.vertical, 4)
            Text("StoryDock è un progetto indipendente e non ufficiale, non affiliato a FABA.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(width: 380)
        .foregroundStyle(Theme.text)
        .background(Theme.background)
    }
}
