import SwiftUI
import PhotosUI

struct ProfileSettingsView: View {
    let user: User
    @State private var viewModel = ProfileSettingsViewModel()
    @State private var selectedPhotoItem: PhotosPickerItem?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    avatarSection
                    usernameSection
                    privacySection
                    Spacer().frame(height: 4)
                    saveButton
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 40 + Theme.tabBarClearance)
            }

            // Full-screen error toast
            if let error = viewModel.saveError {
                VStack {
                    Spacer()
                    ErrorBanner(message: error)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 32)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .zIndex(1)
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: viewModel.saveError)
            }
        }
        .navigationTitle("Edit Profile")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.load(from: user) }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    viewModel.applyPhoto(data)
                } else {
                    viewModel.saveError = "Couldn't load that photo. Please try another one."
                }
            }
        }
        .onChange(of: viewModel.saveSuccess) { _, success in
            if success { dismiss() }
        }
    }

    // MARK: - Avatar

    private var avatarSection: some View {
        VStack(spacing: 20) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    avatarImage
                    cameraBadge
                }
            }
            .buttonStyle(.plain)

            VStack(spacing: 6) {
                Text(user.username)
                    .font(Theme.font(19))
                    .foregroundStyle(Theme.textPrimary)
                Text("Tap photo to change")
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 16, x: 0, y: 6)
    }

    @ViewBuilder
    private var avatarImage: some View {
        let size: CGFloat = 100
        if let preview = viewModel.previewImage {
            Image(uiImage: preview)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
        } else if let urlString = user.avatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img):
                    img.resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
                default:
                    initialsCircle(size: size)
                }
            }
        } else {
            initialsCircle(size: size)
        }
    }

    private func initialsCircle(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(hex: "E2E0DB"))
                .frame(width: size, height: size)
            Text(String(user.username.prefix(1)).uppercased())
                .font(.system(size: size * 0.38, weight: .black))
                .foregroundStyle(Theme.ink)
        }
    }

    private var cameraBadge: some View {
        ZStack {
            Circle()
                .fill(Theme.ink)
                .frame(width: 32, height: 32)
                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
            Image(systemName: "camera.fill")
                .font(Theme.font(14, .regular))
                .foregroundStyle(.white)
        }
        .offset(x: 4, y: 4)
    }

    // MARK: - Username

    private var usernameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("USERNAME")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)

            HStack(spacing: 12) {
                Image(systemName: "at")
                    .font(Theme.font(16, .regular))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 18)

                TextField("username", text: $viewModel.username)
                    .font(Theme.font(17))
                    .foregroundStyle(Theme.textPrimary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                Spacer()

                // Character count
                Text("\(viewModel.charCount)/20")
                    .font(Theme.font(13, .regular))
                    .foregroundStyle(viewModel.charCount > 20
                                     ? Color(hex: "FF4444")
                                     : Theme.textSecondary)
                    .monospacedDigit()

                // Validation icon
                if !viewModel.username.isEmpty {
                    Image(systemName: viewModel.usernameError == nil
                          ? "checkmark.circle.fill"
                          : "xmark.circle.fill")
                        .font(Theme.font(17, .regular))
                        .foregroundStyle(viewModel.usernameError == nil
                                         ? Color(hex: "4CAF50")
                                         : Color(hex: "FF4444"))
                        .transition(.scale.combined(with: .opacity))
                        .animation(.spring(response: 0.2), value: viewModel.usernameError)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        viewModel.usernameError != nil ? Color(hex: "FF4444").opacity(0.4) :
                        (viewModel.username != "" && viewModel.usernameError == nil ? Color(hex: "4CAF50").opacity(0.4) : Color.clear),
                        lineWidth: 1.5
                    )
            )
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 3)

            // Validation message
            if let error = viewModel.usernameError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle")
                        .font(Theme.font(12))
                    Text(error)
                        .font(Theme.font(13))
                }
                .foregroundStyle(Color(hex: "FF4444"))
                .transition(.move(edge: .top).combined(with: .opacity))
                .animation(.spring(response: 0.25), value: viewModel.usernameError)
            } else {
                Text("Letters, numbers, and underscores · 3–20 characters")
                    .font(Theme.font(13))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Privacy

    private var privacySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PRIVACY")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textSecondary)
                .tracking(0.8)

            Toggle(isOn: $viewModel.sharesActivity) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Share completions with friends")
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Turning this off removes you from friends' Activity Feed.")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .tint(Theme.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Save Button

    private var saveButton: some View {
        Button {
            Task { await viewModel.save() }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(viewModel.canSave ? Theme.ink : Theme.surfaceSecondary)

                if viewModel.isSaving {
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle()
                                .fill((viewModel.canSave ? Color.white : Theme.textSecondary).opacity(0.8))
                                .frame(width: 6, height: 6)
                        }
                    }
                } else {
                    Text(viewModel.hasChanges ? "Save Changes" : "No Changes")
                        .font(Theme.font(17, .regular))
                        .foregroundStyle(viewModel.canSave ? .white : Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
        }
        .disabled(!viewModel.canSave || viewModel.isSaving)
        .animation(.easeInOut(duration: 0.2), value: viewModel.canSave)
    }
}
