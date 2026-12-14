import SwiftUI
import StoryDockCore

/// One rounded card per story. Section code and file names appear only in the details list.
struct SectionCard: View {
    let model: AppModel
    let section: SectionPlan
    @State private var showDetails = false

    private var summary: SectionSummary {
        SectionSummary(tracks: section.tracks, confirmed: model.confirmedSections.contains(section.directory))
    }
    private var needsConfirm: Bool {
        summary.hasChangedSection && !model.confirmedSections.contains(section.directory)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                CardIcon(title: section.title)
                Spacer()
                Menu {
                    Button("Riscarica questa sezione") {
                        Task { await model.redownloadSection(section.directory) }
                    }
                    .disabled(section.tracks.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Altre azioni")
                .help("Altre azioni")
            }
            Text(section.title)
                .font(.title2.weight(.semibold))
                .lineLimit(2)
            CardStatus(summary: summary)
                .fixedSize(horizontal: false, vertical: true)
            if needsConfirm {
                Button("Conferma: riscarica le tracce cambiate") {
                    model.confirmSectionChange(section.directory)
                }
                .buttonStyle(SecondaryButtonStyle())
                .controlSize(.small)
            }
            Button(showDetails ? LocalizedStringKey("Nascondi dettagli") : LocalizedStringKey("Mostra dettagli")) {
                showDetails.toggle()
            }
            .buttonStyle(.link)
            .tint(Theme.action)
            .font(.callout)
            if showDetails { CardDetails(section: section) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

private struct CardStatus: View {
    let summary: SectionSummary

    var body: some View {
        switch summary.kind {
        case .upToDate: Label(summary.text, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
        case .unverified: Label(summary.text, systemImage: "externaldrive.fill.badge.checkmark").foregroundStyle(Theme.muted)
        case .confirmed: Label(summary.text, systemImage: "arrow.clockwise.circle.fill").foregroundStyle(Theme.info)
        case .toDownload: Label(summary.text, systemImage: "arrow.down.circle.fill").foregroundStyle(Theme.info)
        case .changed: Label(summary.text, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.warning)
        case .empty: Label(summary.text, systemImage: "minus.circle").foregroundStyle(Theme.muted)
        }
    }
}

private struct CardDetails: View {
    let section: SectionPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(section.directory).font(.caption).lineLimit(2).truncationMode(.middle).foregroundStyle(Theme.muted)
            ForEach(section.tracks, id: \.name) { track in
                HStack {
                    Text(track.name).monospacedDigit().lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    StatusLabel(status: track.status)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
            }
        }
    }
}

struct StatusLabel: View {
    let status: TrackStatus

    var body: some View {
        switch status {
        case .upToDate: Label("presente", systemImage: "checkmark.circle").foregroundStyle(Theme.success)
        case .presentUnverified: Label("presente, non verificata", systemImage: "checkmark.circle.badge.questionmark").foregroundStyle(Theme.muted)
        case .missing: Label("mancante", systemImage: "arrow.down.circle").foregroundStyle(Theme.info)
        case .needsUpdate: Label("da aggiornare", systemImage: "arrow.clockwise.circle").foregroundStyle(Theme.warning)
        case .sectionChanged: Label("cambiata: serve riscaricarla", systemImage: "exclamationmark.circle").foregroundStyle(Theme.danger)
        }
    }
}

/// Brand-coloured book icon.
private struct CardIcon: View {
    let title: String

    var body: some View {
        Image(systemName: "book.closed.fill")
            .font(.title2)
            .foregroundStyle(Theme.onAction)
            .frame(width: 44, height: 44)
            .background(Theme.action,
                        in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}
