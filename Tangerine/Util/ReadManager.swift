//
//  ReadManager.swift
//  Tangerine
//
//  Created by Forest Katsch on 7/13/25.
//

import Foundation
import Observation

@MainActor
@Observable
final class ReadManager {
    static let shared = ReadManager()

    private static let storageKey = "visitedPostIDs"
    private static let maxStoredCount = 500

    private let defaults: UserDefaults?
    private var visitedOrder: [String]
    private var visitedIds: Set<String>

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        let stored = defaults?.stringArray(forKey: Self.storageKey) ?? []
        self.visitedOrder = stored
        self.visitedIds = Set(stored)
    }

    func hasVisited(_ post: Post) -> Bool {
        visitedIds.contains(post.id)
    }

    func markVisited(_ post: Post) {
        guard visitedIds.insert(post.id).inserted else {
            return
        }

        visitedOrder.append(post.id)
        if visitedOrder.count > Self.maxStoredCount {
            let overflow = visitedOrder.count - Self.maxStoredCount
            let removed = visitedOrder.prefix(overflow)
            visitedOrder.removeFirst(overflow)
            visitedIds.subtract(removed)
        }

        defaults?.set(visitedOrder, forKey: Self.storageKey)
    }
}
