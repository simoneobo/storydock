import SwiftUI
import StoryDockCore

struct SyncView: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Sincronizzazione in corso", systemImage: "arrow.triangle.2.circlepath")
                .font(.title2.weight(.semibold))
            Text(model.currentTrack.isEmpty ? String(localized: "Preparazione…") : model.currentTrack)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(Theme.muted)
            VStack(alignment: .leading, spacing: 16) {
                ProgressView(value: model.trackFraction) { Text("Traccia") }
                ProgressView(value: model.totalFraction) {
                    Text("Totale: \(model.completedTracks) di \(model.totalTracks)")
                }
            }
            .tint(Theme.action)
            .padding(16)
            .cardStyle()
            HStack {
                Spacer()
                Button("Annulla") { model.cancel() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(32)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FinishedView: View {
    let model: AppModel
    let summary: SyncSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sincronizzazione finita", systemImage: "checkmark.circle.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.success)
            Text("Scaricate: \(summary.done)")
            Text("Saltate: \(summary.skipped)")
            Text("Fallite: \(summary.failed)")
            if !model.failures.isEmpty {
                List(model.failures) { f in
                    VStack(alignment: .leading) {
                        Text(f.title).font(.headline)
                        Text(f.error.messaggio).foregroundStyle(Theme.muted)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .frame(minHeight: 120)
            }
            if model.ejected {
                Label("Chiavetta espulsa: puoi scollegarla.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
            } else if model.ejectError != nil {
                ErrorLabel(text: String(localized: "Non è stato possibile espellere la chiavetta. Chiudi le finestre che la usano e riprova."))
            }
            HStack {
                Button("Torna alla libreria") { Task { await model.refreshPlan() } }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("Espelli chiavetta") { Task { await model.eject() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.ejected || model.selectedVolume == nil)
            }
        }
        .padding(32)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
