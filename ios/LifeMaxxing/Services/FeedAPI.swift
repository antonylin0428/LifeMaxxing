import Foundation

struct UploadUrlResponse: Decodable {
    let uploadUrl: String
    let s3Key: String
}

struct FeedAPI {
    static let shared = FeedAPI()

    func getUploadUrl() async throws -> UploadUrlResponse {
        return try await APIClient.shared.request(path: "/tasks/upload-url", method: .get)
    }

    func uploadPhoto(_ data: Data, to uploadUrl: String) async throws {
        guard let url = URL(string: uploadUrl) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    /// Text-only completion activity from friends (and the caller's own
    /// completions). Never returns a photo - see GymPhoto/getMyGymPhotos
    /// for the one place the Fitness check-in photo is still visible, and
    /// only to the person who took it.
    func getFriendsActivity() async throws -> [FriendActivity] {
        return try await APIClient.shared.request(path: "/feed/friends", method: .get)
    }

    /// The caller's own past Fitness check-in photos, private by design.
    func getMyGymPhotos() async throws -> [GymPhoto] {
        return try await APIClient.shared.request(path: "/me/gym-photos", method: .get)
    }
}
