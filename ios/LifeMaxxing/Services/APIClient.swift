import Foundation

extension Notification.Name {
    static let sessionExpired = Notification.Name("LifeMaxxing.sessionExpired")
}

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
}

private struct ServerErrorBody: Decodable { let error: String }

enum APIError: Error, LocalizedError {
    case unauthorized
    case server(statusCode: Int, message: String?)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Session expired — please sign in again."
        case .server(let code, let message):
            if let message, !message.isEmpty {
                return "Server error (\(code)): \(message)"
            }
            return "Server error (HTTP \(code))."
        case .decoding(let error):
            return "Response format error: \(error.localizedDescription)"
        }
    }
}

/// Thin authenticated networking layer. Every backend call in the app goes
/// through here so token attachment happens in exactly one place.
struct APIClient {
    static let shared = APIClient()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .useDefaultKeys
        return decoder
    }()

    private let encoder = JSONEncoder()

    func request<Response: Decodable>(
        path: String,
        method: HTTPMethod = .get,
        body: Encodable? = nil
    ) async throws -> Response {
        guard let url = URL(string: path, relativeTo: Constants.apiBaseURL) else {
            throw APIError.server(statusCode: -1, message: "Invalid path: \(path)")
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let accessToken = try await AuthService.shared.currentAccessToken()
        urlRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        if let body {
            urlRequest.httpBody = try encoder.encode(body)
        }

        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.server(statusCode: -1, message: "No HTTP response")
        }

        switch httpResponse.statusCode {
        case 200...299:
            do {
                return try decoder.decode(Response.self, from: data)
            } catch {
                throw APIError.decoding(error)
            }
        case 401:
            // Post a notification so any active AppState observer can sign out
            // and route back to WelcomeView. The throw still propagates so the
            // calling ViewModel can show an error if the observer hasn't fired yet.
            await MainActor.run {
                NotificationCenter.default.post(name: .sessionExpired, object: nil)
            }
            throw APIError.unauthorized
        default:
            let message = (try? decoder.decode(ServerErrorBody.self, from: data).error)
                ?? String(data: data, encoding: .utf8)
            throw APIError.server(statusCode: httpResponse.statusCode, message: message)
        }
    }
}
