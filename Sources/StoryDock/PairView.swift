import SwiftUI
import StoryDockCore

/// Pairing sheet with an inline two-step confirmation: "Aggiungi" only shows a confirmation box.
/// In the box, "Annulla" is the default action and "Aggiungi" has no default, so Return never confirms.
/// The sheet stays open until pairing succeeds; errors show inline.
struct PairView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var confirming = false

    private var trimmed: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Aggiungi una nuova storia").font(.title2.weight(.semibold))
            Text("Scrivi il codice che ti hanno dato con la nuova storia: verrà collegata al tuo account e potrai scaricarla sulla chiavetta.")
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Codice", text: $code)
                .fieldStyle()
                .disabled(model.isPairing || confirming)
                .onChange(of: code) { model.clearPairError() }
            if let error = model.pairError {
                ErrorLabel(text: error.messaggio)
            }
            if confirming { confirmationBox }
            HStack {
                Button("Chiudi") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.isPairing)
                Spacer()
                if model.isPairing { ProgressView().controlSize(.small) }
                Button("Aggiungi") { confirming = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(trimmed.isEmpty || model.isPairing || confirming)
            }
        }
        .padding(24)
        .frame(width: 420)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .tint(Theme.action)
        .interactiveDismissDisabled(model.isPairing)
        .onAppear { model.clearPairError() }
    }

    private var confirmationBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Vuoi aggiungere la storia con il codice \(trimmed) al tuo account?")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Annulla") { confirming = false }
                    .buttonStyle(SecondaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isPairing)
                Button("Aggiungi") {
                    let value = trimmed
                    Task {
                        let ok = await model.pair(code: value)
                        if ok { dismiss() } else { confirming = false }
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(model.isPairing)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}
