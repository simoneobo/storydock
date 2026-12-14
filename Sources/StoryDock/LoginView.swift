import SwiftUI
import AppKit
import StoryDockCore

struct LoginView: View {
    let model: AppModel
    let error: AppError?

    @State private var email = ""
    @State private var password = ""
    @State private var remember = true

    var body: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text("StoryDock").font(.largeTitle.weight(.semibold))
            Text("Accedi con il tuo account FABA")
                .foregroundStyle(Theme.muted)
            VStack(spacing: 12) {
                TextField("Email", text: $email)
                    .textContentType(.username)
                    .fieldStyle()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .fieldStyle()
                Toggle("Ricordami", isOn: $remember)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .cardStyle()
            .frame(maxWidth: 360)
            if let error {
                ErrorLabel(text: error.messaggio)
                    .frame(maxWidth: 360, alignment: .leading)
            }
            Button("Accedi") { submit() }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(email.isEmpty || password.isEmpty)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submit() {
        let email = email, password = password, remember = remember
        // The password is never kept after the attempt.
        self.password = ""
        Task { await model.signIn(email: email, password: password, remember: remember) }
    }
}
