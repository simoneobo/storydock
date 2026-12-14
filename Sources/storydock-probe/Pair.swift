import Foundation
import StoryDockCore

/// `storydock-probe pair <codice>`: arguments and environment are validated, then the user must type "si"
/// before anything touches the network. Never prints tokens, passwords or URLs.
func runPair(_ args: [String]) async -> Int32 {
    guard args.count == 1, !args[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        printErr(usageText)
        return 2
    }
    guard let credentials = Credentials.fromEnvironment() else {
        printErr("Errore: imposta STORYDOCK_EMAIL e STORYDOCK_PASSWORD nell'ambiente.")
        return 2
    }
    let code = args[0].trimmingCharacters(in: .whitespacesAndNewlines)
    print("Collegare il codice \(code) all'account? Scrivi 'si' per confermare:", terminator: " ")
    fflush(stdout)
    guard PairConfirmation.isConfirmed(readLine()) else {
        print("Annullato")
        return 0
    }
    // From here on the network is used.
    do {
        let session = try await makeSession(credentials)
        let token = try await session.validIdToken()
        if try await ServiceAPI().pair(code: code, idToken: token) {
            print("Collegato")
            return 0
        }
        printErr("Codice non riconosciuto")
        return 1
    } catch {
        printErr("Errore: \(AppError(error).messaggio)")
        return 1
    }
}
