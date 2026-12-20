import Foundation

struct CategoriesResponse: Decodable {
    let categories: [CategoryStat]
}

struct UpdateCategoryConfigRequest: Encodable {
    let enabled: Bool
}

struct SetMockCommunityAccessRequest: Encodable {
    let hasCommunityAccess: Bool
}

struct UpdateProfileRequest: Encodable {
    let username: String?
    let avatarKey: String?
    let timezone: String?
    /// Onboarding starting-focus preference. Absent = leave unchanged.
    let primaryFocus: String?
    /// Boolean intent only - the server stamps the actual completion
    /// timestamp, so the client can never forge or backdate it.
    let onboardingComplete: Bool?
    /// Friends Activity Feed opt-out. Absent = leave unchanged.
    let shareActivityWithFriends: Bool?
}

struct AvatarUploadUrlResponse: Decodable {
    let uploadUrl: String
    let s3Key: String
}

struct ProfileAPI {
    static let shared = ProfileAPI()

    func getMe() async throws -> User {
        try await APIClient.shared.request(path: "/me")
    }

    func getCategories() async throws -> [CategoryStat] {
        let response: CategoriesResponse = try await APIClient.shared.request(path: "/me/categories")
        return response.categories
    }

    func setCategoryEnabled(_ categoryId: CategoryId, enabled: Bool) async throws {
        let body = UpdateCategoryConfigRequest(enabled: enabled)
        let _: EmptyResponse = try await APIClient.shared.request(
            path: "/me/categories/\(categoryId.rawValue)",
            method: .put,
            body: body
        )
    }

    /// nil for any field means "leave unchanged" - Codable omits nil optionals,
    /// so an absent key never clears server state.
    func updateProfile(
        username: String? = nil,
        avatarKey: String? = nil,
        timezone: String? = nil,
        primaryFocus: CategoryId? = nil,
        onboardingComplete: Bool? = nil,
        shareActivityWithFriends: Bool? = nil
    ) async throws {
        let body = UpdateProfileRequest(
            username: username,
            avatarKey: avatarKey,
            timezone: timezone,
            primaryFocus: primaryFocus?.rawValue,
            onboardingComplete: onboardingComplete,
            shareActivityWithFriends: shareActivityWithFriends
        )
        let _: EmptyResponse = try await APIClient.shared.request(path: "/me/profile", method: .put, body: body)
    }

    func getAvatarUploadUrl() async throws -> AvatarUploadUrlResponse {
        try await APIClient.shared.request(path: "/me/avatar-upload-url")
    }

    func uploadAvatar(_ data: Data, to uploadUrl: String) async throws {
        // Deliberately APIError, not a raw URLError(.badURL/.badServerResponse) -
        // those two cases aren't ones Foundation has a friendly canned
        // string for, so they'd otherwise bridge to generic
        // "NSURLErrorDomain error -1011"-style text.
        guard let url = URL(string: uploadUrl) else {
            throw APIError.server(statusCode: -1, message: "Couldn't upload your photo. Please try again.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await URLSession.shared.upload(for: request, from: data)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.server(statusCode: -1, message: "Couldn't upload your photo. Please check your connection and try again.")
        }
    }

    func getUserProfile(sub: String) async throws -> PublicUserProfile {
        try await APIClient.shared.request(path: "/users/\(sub)")
    }

    #if DEBUG
    /// TESTING-ONLY: grants one mock community-creation credit with no
    /// payment behind it, via the dev-only /me/premium backdoor. See the
    /// warning in backend/lambdas/setMockPremium/index.js.
    @discardableResult
    func setMockCommunityAccess(_ hasCommunityAccess: Bool) async throws -> Int {
        struct Response: Decodable { let hasCommunityAccess: Bool; let communityCreateCredits: Int }
        let body = SetMockCommunityAccessRequest(hasCommunityAccess: hasCommunityAccess)
        let response: Response = try await APIClient.shared.request(path: "/me/premium", method: .put, body: body)
        return response.communityCreateCredits
    }
    #endif
}
