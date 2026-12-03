//
//  FavoritesProvider.swift
//  Carnivore Diet Guide
//
//  Created by Jason Vance on 12/3/26.
//

import Foundation

struct FavoriteIds: Equatable {
    var articleIds: [String] = []
    var recipeIds: [String] = []
}

/// The articles and recipes a user has liked, newest like first.
protocol FavoritesProvider {
    func fetchFavorites(ofUser userId: String) async throws -> FavoriteIds
}

class MockFavoritesProvider: FavoritesProvider {

    var favorites = FavoriteIds(articleIds: [Article.sample2.id, Article.sample.id], recipeIds: [Recipe.sample.id])

    func fetchFavorites(ofUser userId: String) async throws -> FavoriteIds {
        favorites
    }
}
