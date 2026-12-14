import SwiftUI
import StoryDockCore

struct LibraryView: View {
    let model: AppModel
    let plan: [SectionPlan]
    @State private var choosingFolder = false
    @State private var pairing = false

    var body: some View {
        VStack(spacing: 0) {
            volumeBar
            Divider()
            content
            Divider()
            HStack {
                Button("Esci") { Task { await model.signOut() } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Aggiungi nuova storia…") { pairing = true }
                    .buttonStyle(SecondaryButtonStyle())
                Spacer()
                Button("Sincronizza") { Task { await model.startSync() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSync)
            }
            .padding()
            .background(Theme.surface)
        }
        .sheet(isPresented: $pairing) { PairView(model: model) }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await model.chooseFolder(url) } }
        }
    }

    private var volumeBar: some View {
        HStack {
            if model.volumes.count > 1 {
                Picker("Chiavetta", selection: Binding(
                    get: { model.selectedVolume?.mountPoint },
                    set: { url in
                        if let v = model.volumes.first(where: { $0.mountPoint == url }) {
                            Task { await model.selectVolume(v) }
                        }
                    })) {
                    ForEach(model.volumes, id: \.mountPoint) { v in
                        Text(v.mountPoint.lastPathComponent).tag(Optional(v.mountPoint))
                    }
                }
                .frame(maxWidth: 280)
            } else if let v = model.selectedVolume {
                Label(v.mountPoint.lastPathComponent, systemImage: "externaldrive")
            }
            Spacer()
            Button("Scegli cartella…") { choosingFolder = true }
                .buttonStyle(SecondaryButtonStyle())
        }
        .padding()
        .background(Theme.surface)
    }

    @ViewBuilder private var content: some View {
        if model.volumeMissing {
            VStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.questionmark").font(.largeTitle)
                    .foregroundStyle(Theme.action)
                    .accessibilityHidden(true)
                Text("Collega la chiavetta FABA-BOX").font(.title2.weight(.semibold))
                Text("Collega la chiavetta al Mac, poi premi \"Cerca di nuovo\". Oppure scegli a mano la cartella della chiavetta.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: 380)
                if model.manualFolderRejected {
                    ErrorLabel(text: String(localized: "La cartella scelta non contiene MKI01."))
                }
                Button("Cerca di nuovo") { Task { await model.refreshPlan() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if plan.noContentMessage {
            VStack(spacing: 12) {
                Image(systemName: "music.note.list").font(.largeTitle)
                    .foregroundStyle(Theme.action)
                    .accessibilityHidden(true)
                Text("Nessun contenuto da scaricare per questo account.")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Aggiorna") { Task { await model.refreshPlan() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 16, alignment: .top)],
                          alignment: .leading, spacing: 16) {
                    ForEach(plan, id: \.directory) { section in
                        SectionCard(model: model, section: section)
                    }
                }
                .padding(16)
            }
        }
    }
}

