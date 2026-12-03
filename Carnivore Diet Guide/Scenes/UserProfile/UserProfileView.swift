//
//  UserProfileView.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 2/1/24.
//

import Combine
import SwiftUI
import SwinjectAutoregistration
import Kingfisher

struct UserProfileView: View {
    
    private enum Field: Hashable {
        case bio
        case whyCarnivore
    }
    
    private enum Destination: Hashable {
        case favorites
    }
    
    let userId: String
    
    @StateObject private var model = UserProfileViewModel(
        currentUserIdProvider: iocContainer~>CurrentUserIdProvider.self,
        userDataProvider: iocContainer~>UserDataProvider.self,
        userDataSaver: iocContainer~>UserDataSaver.self,
        isAdminChecker: iocContainer~>IsAdminChecker.self,
        isPublisherChecker: iocContainer~>IsPublisherChecker.self
    )
    
    @State private var navigationPath = NavigationPath()
    
    @State private var userBio: String = ""
    @State private var whyCarnivore: String = ""
    @State private var carnivoreSince: Date = .now
    
    @State private var showBioDoneButton: Bool = false
    @State private var showWhyCarnivoreDoneButton: Bool = false
    @State private var showCarnivoreSinceDatePicker: Bool = false
    
    @FocusState private var focusedField: Field?
    
    @State private var showCreateContent: Bool = false
    @State private var showEditProfile: Bool = false
    @State private var showSettings: Bool = false
    @State private var showAdmin: Bool = false
    
    @State private var showError: Bool = false
    @State private var errorMessage: String = ""
    
    private func show(errorMessage: String) {
        showError = true
        self.errorMessage = errorMessage
    }
    
    private func saveEditedUserData() {
        if whyCarnivore != model.userData.whyCarnivore?.value {
            model.save(whyCarnivore: whyCarnivore)
        }
        if userBio != model.userData.bio?.value {
            model.save(userBio: userBio)
        }
    }
    
    var body: some View {
        NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                TopBar()
                ScrollView {
                    VStack {
                        if model.isMe == true {
                            PremiumCTARow(placement: .profile, size: .small)
                                .padding(.horizontal)
                                .padding(.top, 16)
                        }
                        ProfileHeader()
                            .padding(.top, 16)
                        ProfileControls()
                            .padding(.bottom)
                        if model.isMe == true {
                            FavoritesRow()
                                .padding(.horizontal)
                                .padding(.bottom)
                        }
                        BioField()
                        WhyCarnivoreField()
                        CarnivoreSinceField()
                    }
                    .padding(.bottom)
                }
            }
            .background(Color.background)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .favorites:
                    FavoritesView(userId: userId)
                }
            }
            .navigationDestination(for: Article.self) { article in
                ArticleDetailView(article: article)
            }
            .navigationDestination(for: Recipe.self) { recipe in
                RecipeDetailView(recipe: recipe)
            }
        }
        .background(Color.background)
        .alert(errorMessage, isPresented: $showError) {}
        .onChange(of: userId, initial: true) { _, newUserId in
            model.listenForUserData(userId: newUserId)
        }
        .onChange(of: model.userData.bio?.value, initial: true) { _, newBio in
            userBio = newBio ?? ""
        }
        .onChange(of: model.userData.whyCarnivore?.value, initial: true) { _, newWhy in
            whyCarnivore = newWhy ?? ""
        }
        .onChange(of: model.userData.carnivoreSince?.date, initial: true) { _, newDate in
            carnivoreSince = newDate ?? .now
        }
        .onChange(of: focusedField) { _, newFocus in
            withAnimation(.snappy) {
                showBioDoneButton = newFocus == .bio
                showWhyCarnivoreDoneButton = newFocus == .whyCarnivore
            }
        }
    }
    
    @ViewBuilder func TopBar() -> some View {
        ScreenTitleBar(
            model.screenTitle,
            trailingContent: SettingsButton
        )
    }
    
    @ViewBuilder func SettingsButton() -> some View {
        Button {
            showSettings = true
        } label: {
            ResourceMenuButtonLabel(sfSymbol: "gearshape.fill")
        }
        .fullScreenCover(isPresented: $showSettings) {
            SettingsView()
        }
    }
    
    @ViewBuilder func ProfileHeader() -> some View {
        VStack {
            HStack {
                ProfileImage()
                Spacer()
            }
            if let fullName = model.userData.fullName {
                HStack {
                    UserFullName(fullName)
                    Spacer()
                }
            }
        }
        .padding(.horizontal)
    }
    
    @ViewBuilder func ProfileControls() -> some View {
        if let isMe = model.isMe {
            if isMe {
                ControlsForMyProfile()
            } else {
                ControlsForOthersProfile()
            }
        }
    }
    
    @ViewBuilder func ControlsForMyProfile() -> some View {
        HStack {
            EditProfileButton()
            if model.canCreateContent {
                CreateContentButton()
            }
            if model.isAdmin {
                AdminButton()
            }
            Spacer()
        }
        .padding(.horizontal)
    }

    @ViewBuilder func CreateContentButton() -> some View {
        Button {
            showCreateContent = true
        } label: {
            UserProfileButtonLabel(
                text: String(localized: "Create"),
                imageName: "plus.circle.fill"
            )
        }
        .fullScreenCover(isPresented: $showCreateContent) {
            CreateContentView()
        }
    }
    
    @ViewBuilder func FavoritesRow() -> some View {
        Button {
            navigationPath.append(Destination.favorites)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("My Favorites")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.text)
                    Text("Articles and recipes you've liked")
                        .font(.caption)
                        .foregroundStyle(Color.text.opacity(0.6))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.text.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .foregroundStyle(Color.accent.opacity(0.1))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
    
    @ViewBuilder func ControlsForOthersProfile() -> some View {
        HStack {
            Spacer()
        }
        .padding(.horizontal)
    }
    
    @ViewBuilder func UserFullName(_ name: PersonName) -> some View {
        Text(name.value)
            .foregroundStyle(Color.text)
            .font(.callout.bold())
    }
    
    @ViewBuilder func ProfileImage() -> some View {
        ProfileImageView(
            model.profileImageUrl,
            size: nil,
            padding: .borderWidthMedium
        )
        .containerRelativeFrame(.horizontal, count: 4, spacing: 0)
    }
    
    @ViewBuilder func UserProfileButtonLabel(text: String, imageName: String) -> some View {
        HStack {
            Image(systemName: imageName)
            Text(text)
        }
        .font(.footnote.bold())
        .foregroundStyle(Color.accent)
        .padding(.horizontal, .paddingHorizontalButtonMedium)
        .padding(.vertical, .paddingVerticalButtonSmall)
        .background {
            RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                .foregroundStyle(Color.accent.opacity(0.1))
        }
    }
    
    @ViewBuilder func EditProfileButton() -> some View {
        Button {
            showEditProfile = true
        } label: {
            UserProfileButtonLabel(
                text: String(localized: "Edit Name & Pic"),
                imageName: "person.text.rectangle.fill"
            )
        }
        .sheet(isPresented: $showEditProfile) {
            EditUserProfileView(userId: userId, mode: .editProfile)
        }
    }
    
    @ViewBuilder func AdminButton() -> some View {
        Button {
            showAdmin = true
        } label: {
            UserProfileButtonLabel(
                text: String(localized: "Admin"),
                imageName: "lock.shield.fill"
            )
        }
        .fullScreenCover(isPresented: $showAdmin) {
            AdminView()
        }
    }
    
    @ViewBuilder func BioField() -> some View {
        if let isMe = model.isMe, isMe {
            BioFieldForMe()
        } else if let bio = model.userData.bio {
            BioFieldForOthers(bio)
        }
    }
    
    @ViewBuilder func BioFieldForMe() -> some View {
        PropertyField(name: String(localized: "Bio")) {
            VStack(spacing: 0) {
                TextField(
                    "Tell us about yourself",
                    text: $userBio,
                    prompt: Text("Tell us about yourself").foregroundStyle(Color.text.opacity(0.3)),
                    axis: .vertical
                )
                .textInputAutocapitalization(.sentences)
                .focused($focusedField, equals: Field.bio)
                HStack {
                    Spacer()
                    Text("\(userBio.count)/\(UserBio.maxLength)")
                        .font(.caption2)
                        .foregroundStyle(userBio.count > UserBio.maxLength ? Color.accentColor : Color.text)
                        .opacity(userBio.count > UserBio.maxLength ? 1 : focusedField == .bio ? 0.5 : 0)
                }
                if showBioDoneButton {
                    HStack {
                        Spacer()
                        Button {
                            focusedField = nil
                            saveEditedUserData()
                        } label: {
                            Text("Done")
                                .foregroundStyle(Color.background)
                                .font(.caption)
                                .bold()
                                .padding(.horizontal, .paddingHorizontalButtonSmall)
                                .padding(.vertical, .paddingVerticalButtonSmall)
                                .background {
                                    RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                                        .foregroundStyle(Color.accent)
                                }
                        }
                    }
                    .transition(.asymmetric(insertion: .push(from: .trailing), removal: .push(from: .leading)))
                }
            }
        }
    }
    
    @ViewBuilder func BioFieldForOthers(_ bio: UserBio) -> some View {
        PropertyField(name: String(localized: "Bio")) {
            HStack {
                Text(bio.value)
                Spacer()
            }
            .padding(.bottom)
        }
    }
    
    @ViewBuilder func WhyCarnivoreField() -> some View {
        if let isMe = model.isMe, isMe {
            CarnivoreFieldForMe()
        } else if let whyCarnivore = model.userData.whyCarnivore {
            CarnivoreFieldForOthers(whyCarnivore)
        }
    }
    
    @ViewBuilder func CarnivoreFieldForMe() -> some View {
        PropertyField(name: String(localized: "Why I'm Carnivore")) {
            VStack(spacing: 0) {
                TextField(
                    "Allergies, Skin Conditions, Weight Loss, etc...",
                    text: $whyCarnivore,
                    prompt: Text("Allergies, Skin Conditions, Weight Loss, etc...").foregroundStyle(Color.text.opacity(0.3)),
                    axis: .vertical
                )
                .textInputAutocapitalization(.sentences)
                .focused($focusedField, equals: Field.whyCarnivore)
                HStack {
                    Spacer()
                    Text("\(whyCarnivore.count)/\(WhyCarnivore.maxLength)")
                        .font(.caption2)
                        .foregroundStyle(whyCarnivore.count > WhyCarnivore.maxLength ? Color.accentColor : Color.text)
                        .opacity(whyCarnivore.count > WhyCarnivore.maxLength ? 1 : focusedField == .whyCarnivore ? 0.5 : 0)
                }
                if showWhyCarnivoreDoneButton {
                    HStack {
                        Spacer()
                        Button {
                            focusedField = nil
                            saveEditedUserData()
                        } label: {
                            Text("Done")
                                .foregroundStyle(Color.background)
                                .font(.caption)
                                .bold()
                                .padding(.horizontal, .paddingHorizontalButtonSmall)
                                .padding(.vertical, .paddingVerticalButtonSmall)
                                .background {
                                    RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                                        .foregroundStyle(Color.accent)
                                }
                        }
                    }
                    .transition(.asymmetric(insertion: .push(from: .trailing), removal: .push(from: .leading)))
                }
            }
        }
    }
    
    @ViewBuilder func CarnivoreFieldForOthers(_ whyCarnivore: WhyCarnivore) -> some View {
        PropertyField(name: String(localized: "Why I'm Carnivore")) {
            HStack {
                Text(whyCarnivore.value)
                Spacer()
            }
            .padding(.bottom)
        }
    }
    
    @ViewBuilder func CarnivoreSinceField() -> some View {
        if let isMe = model.isMe, isMe {
            CarnivoreSinceFieldForMe()
        } else if let carnivoreSince = model.userData.carnivoreSince {
            CarnivoreSinceFieldForOthers(carnivoreSince)
        }
    }
    
    @ViewBuilder func CarnivoreSinceFieldForMe() -> some View {
        PropertyField(name: String(localized: "When did you start The Carnivore Diet?")) {
            VStack(spacing: 0) {
                HStack {
                    Button {
                        withAnimation(.snappy) { showCarnivoreSinceDatePicker.toggle() }
                    } label: {
                        Text(model.userData.carnivoreSince?.value ?? "N/A")
                            .font(.footnote.bold())
                            .foregroundStyle(Color.accent)
                            .padding(.horizontal, .paddingHorizontalButtonMedium)
                            .padding(.vertical, .paddingVerticalButtonSmall)
                            .background {
                                RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                                    .foregroundStyle(Color.accent.opacity(0.1))
                            }
                    }
                    Spacer()
                    Button {
                        model.save(carnivoreSince: nil)
                        withAnimation(.snappy) { showCarnivoreSinceDatePicker = false }
                    } label: {
                        Text("Clear")
                            .font(.footnote.bold())
                            .foregroundStyle(Color.accent)
                            .padding(.horizontal, .paddingHorizontalButtonMedium)
                            .padding(.vertical, .paddingVerticalButtonSmall)
                    }
                    .opacity(showCarnivoreSinceDatePicker ? 1 : 0)
                }
                if showCarnivoreSinceDatePicker {
                    DatePicker(
                        "Carnivore Since",
                        selection: $carnivoreSince,
                        in: Date.distantPast...Date.now,
                        displayedComponents: [.date]
                    )
                    .datePickerStyle(.graphical)
                    .onChange(of: carnivoreSince, initial: true) { _, newDate in
                        model.save(carnivoreSince: newDate)
                    }
                    .preferredColorScheme(.light)
                }
            }
        }
    }
    
    @ViewBuilder func CarnivoreSinceFieldForOthers(_ carnivoreSince: CarnivoreSince) -> some View {
        PropertyField(name: String(localized: "I Started The Carnivore Diet")) {
            HStack {
                Text(carnivoreSince.value)
                Spacer()
            }
            .padding(.bottom)
        }
    }
    
    @ViewBuilder func PropertyField<Content:View>(name: String, content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(name)
                    .font(.footnote.bold())
                Spacer()
            }
            content()
        }
        .foregroundStyle(Color.text)
        .font(.body)
        .padding(.horizontal)
    }
}

#Preview {
    PreviewContainerWithSetup {
        setupMockIocContainer(iocContainer)
    } content: {
        UserProfileView(userId: "userId")
    }
}
