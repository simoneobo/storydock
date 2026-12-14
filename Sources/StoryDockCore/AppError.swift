import Foundation

/// User-facing error: one case per cause, with a simple message that says what to do,
/// in the app's language (Italian or English, see `L10n`).
/// Messages never contain tokens, passwords, URLs or raw error descriptions.
///
/// `CancellationError` is not a user error: callers must check `error is CancellationError`
/// before building an `AppError` (the initializer would fall back to `.sconosciuto`).
public enum AppError: Error, Equatable, Sendable, CaseIterable {
    case chiavettaNonMontata
    case passwordErrata
    case accessoNonSupportato
    case reteAssente
    case serverNonRisponde
    case spazioEsaurito
    case fileNonScrivibile
    case chiavettaRimossa
    case statoIlleggibile
    case codiceNonRiconosciuto
    case codiceVuoto
    case linkScaduto
    case sconosciuto

    /// Message in the app's language (main bundle). Without translations (`storydock-probe`) it is Italian.
    public var messaggio: String { message(in: .main) }

    public func message(in l10n: L10n) -> String {
        let entry = localization
        return l10n.tr(entry.key, italian: entry.italian)
    }

    /// Localization key and Italian source text (also the fallback when no translation is found).
    var localization: (key: String, italian: String) {
        switch self {
        case .chiavettaNonMontata:
            ("error.chiavettaNonMontata",
             "La chiavetta FABA non è collegata. Collegala al Mac e riprova.")
        case .passwordErrata:
            ("error.passwordErrata",
             "Email o password non corrette, oppure l'accesso è scaduto. Inserisci di nuovo email e password.")
        case .accessoNonSupportato:
            ("error.accessoNonSupportato",
             "Questo tipo di accesso (per esempio con codice di verifica) non è supportato. Accedi con email e password dall'app FABA, poi riprova qui.")
        case .reteAssente:
            ("error.reteAssente",
             "Manca la connessione a Internet. Controlla il Wi-Fi e riprova.")
        case .serverNonRisponde:
            ("error.serverNonRisponde",
             "Il server FABA non risponde. Riprova tra qualche minuto.")
        case .spazioEsaurito:
            ("error.spazioEsaurito",
             "Non c'è abbastanza spazio sulla chiavetta per questa traccia. Libera spazio e riprova.")
        case .fileNonScrivibile:
            ("error.fileNonScrivibile",
             "Non è stato possibile scrivere il file sulla chiavetta. Controlla che non sia protetta da scrittura e riprova.")
        case .chiavettaRimossa:
            ("error.chiavettaRimossa",
             "La chiavetta è stata rimossa durante la copia. Ricollegala e avvia di nuovo la sincronizzazione.")
        case .statoIlleggibile:
            ("error.statoIlleggibile",
             "Il file con lo stato delle sincronizzazioni è danneggiato e non è stato modificato. Contatta chi ti ha installato l'app.")
        case .codiceNonRiconosciuto:
            ("error.codiceNonRiconosciuto", "Codice non riconosciuto")
        case .codiceVuoto:
            ("error.codiceVuoto", "Scrivi il codice da collegare.")
        case .linkScaduto:
            ("error.linkScaduto",
             "Il link di download è scaduto o lo scaricamento è incompleto. Torna alla libreria e riprova.")
        case .sconosciuto:
            ("error.sconosciuto", "Qualcosa è andato storto. Riprova più tardi.")
        }
    }

    public init(_ error: Error) {
        switch error {
        case let e as AppError:
            self = e
        case let e as AuthError:
            switch e {
            case .badCredentials: self = .passwordErrata
            case .challengeNotSupported: self = .accessoNonSupportato
            case .network: self = .reteAssente
            case .unexpected: self = .sconosciuto
            }
        case let e as APIError:
            switch e {
            case .timeout: self = .serverNonRisponde
            case .http(401), .http(403): self = .passwordErrata
            case .http(let code) where code >= 500: self = .serverNonRisponde
            case .http, .badResponse, .unsafeDirectory: self = .sconosciuto
            }
        case let e as DownloadError:
            switch e {
            case .stalled: self = .reteAssente
            case .http(let code) where code >= 500: self = .serverNonRisponde
            case .http(401), .http(403), .sizeMismatch, .empty: self = .linkScaduto
            case .http, .cancelled, .insecureURL: self = .sconosciuto
            }
        case let e as VolumeError:
            switch e {
            case .notMounted: self = .chiavettaNonMontata
            case .notEnoughSpace: self = .spazioEsaurito
            case .writeFailed: self = .fileNonScrivibile
            case .gone: self = .chiavettaRimossa
            }
        case is SyncStateError:
            self = .statoIlleggibile
        case let e as URLError:
            switch e.code {
            case .timedOut:
                self = .serverNonRisponde
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .internationalRoamingOff, .dataNotAllowed, .callIsActive:
                self = .reteAssente
            case .badServerResponse, .cannotParseResponse, .zeroByteResource:
                self = .serverNonRisponde
            default:
                self = .sconosciuto
            }
        default:
            self = .sconosciuto
        }
    }
}
