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
// API Gateway's own native responses (throttling, unhandled Lambda errors)
// use this shape instead - never lifemaxxing-shared/http.js's {"error": ...}.
private struct GatewayErrorBody: Decodable { let message: String }

enum APIError: Error, LocalizedError {
    case unauthorized
    case server(statusCode: Int, message: String?)
    case decoding(Error)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Session expired — please sign in again."
        case .server(let code, let message):
            // Every Lambda's own error messages are already written as full
            // sentences meant for the user ("This category was already
            // completed today", "No user with that username") - show those
            // directly, with no "Server error (409):" wrapper exposing a
            // raw status code. Only fall back to a generic line when there's
            // no usable message, which happens for infra-level failures
            // (API Gateway throttling, an unhandled exception) that never
            // reach our own error-formatting code at all.
            if let message, Self.looksLikeHumanMessage(message) {
                return message
            }
            return Self.genericMessage(for: code)
        case .decoding:
            // DecodingError's own LocalizedError conformance is an empty
            // override (confirmed against Foundation's interface) - it
            // falls back to generic engineering-speak like "the data isn't
            // in the correct format," so there's nothing worth forwarding.
            return "Something went wrong loading that. Please try again."
        }
    }

    private static func looksLikeHumanMessage(_ message: String) -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && !trimmed.hasPrefix("{") && !trimmed.hasPrefix("[")
    }

    private static func genericMessage(for code: Int) -> String {
        switch code {
        case 429:
            return "Too many requests right now. Please wait a moment and try again."
        case 401, 403:
            return "You don't have permission to do that."
        case 404:
            return "That couldn't be found."
        case 500...599:
            return "Something went wrong on our end. Please try again in a moment."
        default:
            return "Something went wrong. Please try again."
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
            // Effectively unreachable with any route the app actually
            // calls - no raw path string in the message regardless.
            throw APIError.server(statusCode: -1, message: nil)
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method.rawValue
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let accessToken: String
        do {
            accessToken = try await AuthService.shared.currentAccessToken()
        } catch {
            // No usable local session (expired/revoked refresh token, mid
            // sign-out/in transition) is just as much "you're not signed in
            // anymore" as a server-side 401 - route through the same
            // recovery path instead of leaving the screen stuck on a dead
            // error with no way back to Welcome short of force-quitting.
            await MainActor.run {
                NotificationCenter.default.post(name: .sessionExpired, object: nil)
            }
            throw APIError.unauthorized
        }
        urlRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        if let body {
            urlRequest.httpBody = try encoder.encode(body)
        }

        let (data, response) = try await URLSession.shared.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.server(statusCode: -1, message: nil)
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
            // Try our own Lambdas' shape first, then API Gateway's native
            // shape (throttling/unhandled-error responses) - deliberately
            // no raw-bytes fallback below that, so a shape neither of these
            // match (HTML, an empty body) falls through to errorDescription's
            // own clean generic-per-code message instead of showing raw text.
            let message = (try? decoder.decode(ServerErrorBody.self, from: data).error)
                ?? (try? decoder.decode(GatewayErrorBody.self, from: data).message)
            throw APIError.server(statusCode: httpResponse.statusCode, message: message)
        }
    }
}
