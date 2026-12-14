import Foundation

public enum APIError: Error, Equatable {
    case timeout
    case http(Int)
    case badResponse
    case unsafeDirectory(String)
}

/// Ephemeral configuration: no on-disk URL cache, no cookie storage.
extension URLSessionConfiguration {
    public static func storyDock(timeout: TimeInterval? = nil) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        if let timeout { configuration.timeoutIntervalForRequest = timeout }
        return configuration
    }
}

/// Client of the third-party service API (`cms.myfaba.com`).
public struct ServiceAPI: Sendable {
    private let session: URLSession
    private let baseURL: URL
    private let timeout: TimeInterval

    public init(
        session: URLSession = URLSession(configuration: .storyDock(timeout: 30)),
        baseURL: URL = URL(string: "https://cms.myfaba.com")!,
        timeout: TimeInterval = 30
    ) {
        self.session = session
        self.baseURL = baseURL
        self.timeout = timeout
    }

    public func audio(idToken: String) async throws -> [Section] {
        let request = makeRequest(path: "api/v1/user/audio", method: "GET", idToken: idToken)
        let data = try await perform(request)
        let response: AudioResponse
        do {
            response = try JSONDecoder().decode(AudioResponse.self, from: data)
        } catch {
            throw APIError.badResponse
        }
        for section in response.data {
            for chapter in section.chapters {
                if let url = chapter.audioUrl, url.scheme?.lowercased() != "https" {
                    throw APIError.badResponse
                }
                do {
                    _ = try safeDirectory(chapter.characterDir)
                } catch DirectoryError.unsafe(let offending) {
                    throw APIError.unsafeDirectory(offending)
                }
            }
        }
        return response.data
    }

    /// Returns true when the server accepts the code (`result != 0`).
    public func pair(code: String, idToken: String) async throws -> Bool {
        var request = makeRequest(path: "api/v1/miniature/pair", method: "POST", idToken: idToken)
        let boundary = "StoryDock-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"code\"\r\n\r\n".utf8))
        body.append(Data(code.utf8))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body

        let data = try await perform(request)
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let result = object["result"], !(result is NSNull)
        else { throw APIError.badResponse }
        // 0, false, "0" and "" mean invalid code; anything else is success.
        switch result {
        case let number as NSNumber: return number.doubleValue != 0
        case let text as String: return text != "0" && !text.isEmpty
        default: throw APIError.badResponse
        }
    }

    private func makeRequest(path: String, method: String, idToken: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        // Header name required by the third-party service: must stay as is.
        request.setValue(idToken, forHTTPHeaderField: "X-Faba-Auth")
        return request
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw APIError.timeout
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw APIError.http(http.statusCode) }
        return data
    }
}
