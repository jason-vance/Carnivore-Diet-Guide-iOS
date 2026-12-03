//
//  FavoritesView.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 12/3/26.
//

import SwiftUI
import SwinjectAutoregistration

/// The articles and recipes the current user has liked. Pushed from the profile, whose NavigationStack declares the
/// Article and Recipe destinations.
struct FavoritesView: View {

    enum Tab: Hashable {
        case articles
        case recipes
    }

    let userId: String

    @Environment(\.dismiss) private var dismiss: DismissAction

    @State private var selectedTab: Tab = .articles
    @State private var articles: [Article] = []
    @State private var recipes: [Recipe] = []
    @State private var hasLoaded: Bool = false
    @State private var loadFailed: Bool = false

    private let favoritesProvider = iocContainer~>FavoritesProvider.self
    private let articleLibrary = iocContainer~>ArticleLibrary.self
    private let recipeLibrary = iocContainer~>RecipeLibrary.self

    private let columns = [
        GridItem.init(.adaptive(minimum: 100, maximum: 300)),
        GridItem.init(.adaptive(minimum: 100, maximum: 300))
    ]

    /// Runs on every appear, so anything unliked on a detail screen is gone when the user comes back.
    private func load() async {
        do {
            let ids = try await favoritesProvider.fetchFavorites(ofUser: userId)
            async let articles = Self.resolve(ids.articleIds) { await articleLibrary.getArticle(byId: $0) }
            async let recipes = Self.resolve(ids.recipeIds) { await recipeLibrary.getRecipe(byId: $0) }

            self.articles = await articles
            self.recipes = await recipes
            loadFailed = false
        } catch {
            print("FavoritesView: Error fetching favorites. \(error.localizedDescription)")
            loadFailed = !hasLoaded
        }
        hasLoaded = true
    }

    /// Looks the ids up in parallel and keeps their order. Ids that no longer resolve (deleted since they were liked)
    /// are dropped, as are repeats.
    private static func resolve<Item: Identifiable>(
        _ ids: [String],
        lookup: @escaping (String) async -> Item?
    ) async -> [Item] where Item.ID == String {
        let found = await withTaskGroup(of: (Int, Item?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, await lookup(id)) }
            }
            var found: [Int: Item] = [:]
            for await (index, item) in group {
                found[index] = item
            }
            return found
        }

        var seenIds = Set<String>()
        return ids.indices
            .compactMap { found[$0] }
            .filter { seenIds.insert($0.id).inserted }
    }

    private func logScreenView() {
        iocContainer.resolve(Analytics.self)?.logScreenView(screenName: "FavoritesView", screenClass: FavoritesView.self)
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            FavoritesTabPicker(selectedTab: $selectedTab)
                .padding([.horizontal, .top])
            ScrollView {
                Content()
                    .padding()
            }
            .scrollIndicators(.hidden)
            .refreshable { await load() }
        }
        .background(Color.background)
        .navigationBarBackButtonHidden()
        .onAppear {
            logScreenView()
            Task { await load() }
        }
    }

    @ViewBuilder func TopBar() -> some View {
        ScreenTitleBar(String(localized: "My Favorites"), leadingContent: BackButton)
    }

    @ViewBuilder func BackButton() -> some View {
        Button {
            dismiss()
        } label: {
            ResourceMenuButtonLabel(sfSymbol: "chevron.backward")
        }
    }

    @ViewBuilder func Content() -> some View {
        if !hasLoaded {
            ProgressView()
                .tint(Color.accent)
                .padding(.top, 48)
        } else if loadFailed {
            ContentUnavailableView {
                Label(String(localized: "Couldn't load your favorites"), systemImage: "exclamationmark.triangle")
            } description: {
                Text("Pull down to try again.")
            }
            .foregroundStyle(Color.text)
        } else {
            switch selectedTab {
            case .articles:
                ArticleGrid()
            case .recipes:
                RecipeGrid()
            }
        }
    }

    @ViewBuilder func ArticleGrid() -> some View {
        if articles.isEmpty {
            NoFavoritesView(
                title: String(localized: "No favorite articles yet"),
                message: String(localized: "Tap the heart on any article to save it here.")
            )
        } else {
            LazyVGrid(columns: columns) {
                ForEach(articles) { article in
                    NavigationLink(value: article) {
                        ArticleItemView(article)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }

    @ViewBuilder func RecipeGrid() -> some View {
        if recipes.isEmpty {
            NoFavoritesView(
                title: String(localized: "No favorite recipes yet"),
                message: String(localized: "Tap the heart on any recipe to save it here.")
            )
        } else {
            LazyVGrid(columns: columns) {
                ForEach(recipes) { recipe in
                    NavigationLink(value: recipe) {
                        RecipeItemView(recipe)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }

    @ViewBuilder func NoFavoritesView(title: String, message: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "heart")
        } description: {
            Text(message)
        }
        .foregroundStyle(Color.text)
    }
}

/// Same look as TimeFramePicker.
private struct FavoritesTabPicker: View {

    @Binding var selectedTab: FavoritesView.Tab

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            PickerButton(String(localized: "Articles"), tab: .articles)
            PickerButton(String(localized: "Recipes"), tab: .recipes)
        }
        .background {
            RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                .foregroundStyle(Color.accent)
                .matchedGeometryEffect(id: "SELECTED", in: namespace, isSource: false)
        }
    }

    @ViewBuilder func PickerButton(_ text: String, tab: FavoritesView.Tab) -> some View {
        let isSelected = selectedTab == tab

        Button {
            withAnimation(.snappy) {
                selectedTab = tab
            }
        } label: {
            Text(text)
                .foregroundStyle(isSelected ? Color.background : Color.accent)
                .font(.caption.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, .paddingVerticalButtonSmall)
                .padding(.horizontal, .paddingHorizontalButtonSmall)
                .background {
                    RoundedRectangle(cornerRadius: .cornerRadiusSmall, style: .continuous)
                        .foregroundStyle(Color.accent.opacity(0.1))
                        .matchedGeometryEffect(id: isSelected ? "SELECTED" : text, in: namespace, isSource: true)
                }
        }
        .disabled(isSelected)
    }
}

#Preview {
    PreviewContainerWithSetup {
        setupMockIocContainer(iocContainer)
    } content: {
        NavigationStack {
            FavoritesView(userId: "userId")
        }
    }
}
