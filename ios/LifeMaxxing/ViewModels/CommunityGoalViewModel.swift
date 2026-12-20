import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class CommunityGoalViewModel {
    var goal: CommunityGoal
    var feedPosts: [CommunityGoalCompletion] = []
    var isLoadingFeed = false
    var isSubmitting = false
    var submitError: String?
    var submitSuccess = false

    private let communityId: String

    init(communityId: String, goal: CommunityGoal) {
        self.communityId = communityId
        self.goal = goal
    }

    var hasCompletedToday: Bool { goal.myCompletion != nil }

    func loadFeed() async {
        isLoadingFeed = true
        defer { isLoadingFeed = false }
        if let posts = try? await CommunitiesAPI.shared.getCommunityGoalFeed(
            communityId: communityId, goalId: goal.goalId) {
            feedPosts = posts
        }
    }

    var lastResult: CompleteCommunityGoalResponse?

    func submit(text: String?, imageData: Data?, numericValue: Double? = nil) async {
        isSubmitting = true
        submitError = nil
        submitSuccess = false
        defer { isSubmitting = false }
        do {
            var s3Key: String? = nil
            if goal.trackingType.needsPhoto, let data = imageData {
                let compressed = UIImage(data: data)?.jpegData(compressionQuality: 0.8) ?? data
                let urlResponse = try await CommunitiesAPI.shared.getCommunityGoalUploadUrl(
                    communityId: communityId, goalId: goal.goalId)
                try await CommunitiesAPI.shared.uploadCommunityPhoto(compressed, to: urlResponse.uploadUrl)
                s3Key = urlResponse.s3Key
            }
            let trimmedText = text?.isEmpty == false ? text : nil
            lastResult = try await CommunitiesAPI.shared.completeCommunityGoal(
                communityId: communityId, goalId: goal.goalId,
                photoS3Key: s3Key, text: trimmedText, numericValue: numericValue)
            submitSuccess = true
            // Flips the screen from the submit form to the "Completed Today"
            // state right away - goal.myCompletion is what both this screen's
            // isCompletedToday/showingForm and the server itself use to tell
            // "already done" apart, so this must be set the instant the
            // server confirms success, not left for the next full reload.
            goal = goal.completingToday(
                text: trimmedText, hasPhoto: s3Key != nil,
                numericValue: numericValue, metTarget: lastResult?.metTarget)
            await loadFeed()
        } catch {
            guard !error.isCancellation else { return }
            submitError = error.localizedDescription
        }
    }
}
