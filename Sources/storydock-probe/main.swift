import Foundation
import StoryDockCore

func audioRequest(idToken: String) -> URLRequest {
    var request = URLRequest(url: URL(string: "https://cms.myfaba.com/api/v1/user/audio")!, timeoutInterval: 30)
    request.httpMethod = "GET"
    request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
    request.setValue(idToken, forHTTPHeaderField: "X-Faba-Auth")
    return request
}

func runLogin() async -> Int32 {
    guard let credentials = Credentials.fromEnvironment() else {
        printErr("Errore: imposta STORYDOCK_EMAIL e STORYDOCK_PASSWORD nell'ambiente.")
        return 2
    }
    let tokens: AuthTokens
    do {
        tokens = try await CognitoClient().signIn(email: credentials.email, password: credentials.password)
    } catch AuthError.badCredentials {
        printErr("Errore: email o password non corrette.")
        return 1
    } catch AuthError.challengeNotSupported {
        printErr("Errore: l'account richiede un passaggio di accesso non supportato.")
        return 1
    } catch AuthError.network {
        printErr("Errore: rete non raggiungibile durante il login.")
        return 1
    } catch {
        printErr("Errore: login non riuscito.")
        return 1
    }
    do {
        let (data, response) = try await URLSession.shared.data(for: audioRequest(idToken: tokens.idToken))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            printErr("Errore: l'API ha risposto con HTTP \(code).")
            return 1
        }
        let audio = try JSONDecoder().decode(AudioResponse.self, from: data)
        print("login ok")
        print("sezioni: \(audio.data.count)")
        return 0
    } catch is DecodingError {
        printErr("Errore: risposta dell'API non valida.")
        return 1
    } catch {
        printErr("Errore: chiamata all'API non riuscita.")
        return 1
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "login" where arguments.count == 1:
    exit(await runLogin())
case "compare":
    exit(await runCompare(Array(arguments.dropFirst())))
case "sync":
    exit(await runSync(Array(arguments.dropFirst())))
case "pair":
    exit(await runPair(Array(arguments.dropFirst())))
default:
    printErr(usageText)
    exit(2)
}
