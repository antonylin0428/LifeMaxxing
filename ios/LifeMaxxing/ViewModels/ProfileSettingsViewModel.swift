import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class ProfileSettingsViewModel {
    private var originalUsername = ""
    private var originalSharesActivity = true

    var username: String = "" {
        didSet { validateUsername() }
    }
    var selectedImageData: Data?
    var previewImage: UIImage?
    var isSaving = false
    var saveError: String?
    var saveSuccess = false
    var usernameError: String?
    /// "Share my completions with friends" - see User.sharesActivity.
    var sharesActivity = true

    var hasChanges: Bool {
        username != originalUsername || selectedImageData != nil || sharesActivity != originalSharesActivity
    }

    var canSave: Bool {
        hasChanges && usernameError == nil && !username.isEmpty
    }

    var charCount: Int { username.count }

    func load(from user: User) {
        originalUsername = user.username
        username = user.username
        usernameError = nil
        originalSharesActivity = user.sharesActivity
        sharesActivity = user.sharesActivity
    }

    func applyPhoto(_ data: Data) {
        selectedImageData = data
        previewImage = UIImage(data: data)
    }

    private func validateUsername() {
        usernameError = UsernameValidator.errorMessage(for: username)
    }

    func save() async {
        validateUsername()
        guard canSave else { return }

        isSaving = true
        saveError = nil
        saveSuccess = false
        defer { isSaving = false }

        do {
            var newAvatarKey: String?
            if let imageData = selectedImageData {
                let compressed = UIImage(data: imageData)?.jpegData(compressionQuality: 0.8) ?? imageData
                let urlResponse = try await ProfileAPI.shared.getAvatarUploadUrl()
                try await ProfileAPI.shared.uploadAvatar(compressed, to: urlResponse.uploadUrl)
                newAvatarKey = urlResponse.s3Key
            }

            let updatedUsername = username != originalUsername ? username : nil
            let updatedSharing = sharesActivity != originalSharesActivity ? sharesActivity : nil
            try await ProfileAPI.shared.updateProfile(
                username: updatedUsername,
                avatarKey: newAvatarKey,
                shareActivityWithFriends: updatedSharing
            )
            saveSuccess = true
        } catch {
            if case APIError.server(409, _) = error {
                usernameError = "That username is already taken"
            } else if !error.isCancellation {
                saveError = error.localizedDescription
            }
        }
    }
}
