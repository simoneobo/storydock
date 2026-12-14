import SwiftUI
import StoryDockCore

@main
struct StoryDockApp: App {
    // STORYDOCK_DEMO=1 selects the offline demo with synthetic stories (for screenshots).
    @State private var model = DemoMode.isEnabled ? DemoMode.makeModel() : AppModel()

    var body: some Scene {
        WindowGroup("StoryDock") {
            RootView(model: model)
                .frame(minWidth: 520, minHeight: 480)
                .background(Theme.background)
                .foregroundStyle(Theme.text)
                .tint(Theme.action)
                .task { await model.start() }
        }
        .commands { AboutCommands() }
        Window("Informazioni su StoryDock", id: AboutView.windowID) {
            AboutView()
        }
        .windowResizability(.contentSize)
    }
}

struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("Informazioni su StoryDock") { openWindow(id: AboutView.windowID) }
        }
    }
}

struct RootView: View {
    let model: AppModel

    var body: some View {
        switch model.phase {
        case .loggedOut:
            LoginView(model: model, error: nil)
        case .failed(let error) where !model.isAuthenticated:
            LoginView(model: model, error: error)
        case .failed(let error):
            ErrorPane(error: error, model: model)
        case .loading:
            ProgressView("Caricamento…")
                .tint(Theme.action)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .library(let plan):
            LibraryView(model: model, plan: plan)
        case .syncing:
            SyncView(model: model)
        case .finished(let summary):
            FinishedView(model: model, summary: summary)
        }
    }
}

struct ErrorPane: View {
    let error: AppError
    let model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.largeTitle)
                .foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
            Text("Qualcosa è andato storto").font(.title2.weight(.semibold))
            Text(error.messaggio)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 400)
            HStack {
                Button("Esci") { Task { await model.signOut() } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Riprova") { Task { await model.retry() } }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
