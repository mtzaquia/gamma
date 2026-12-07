//
//  Copyright (c) 2026 @mtzaquia
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import SwiftUI
import os

/// Identifies one installed theme and resolver context without coupling cache
/// entries to the mode names returned by that resolver.
nonisolated struct ThemeCacheScope: Hashable, Sendable {
    let themeInstanceID: UUID
    let overrideHash: Int
    let resolverID: UUID?
    let context: ThemeModeContext
}

nonisolated struct ThemeTokenCacheKey: Hashable, Sendable {
    let scope: ThemeCacheScope
    let alias: String
}

/// Includes the text style because each style has its own Dynamic Type curve.
nonisolated struct ThemeFontCacheKey: Hashable, Sendable {
    let fontName: String
    let cascadeFontNames: [String]
    let size: CGFloat
    let dynamicTypeSize: DynamicTypeSize
    let registrationRevision: Int
    let textStyle: ThemeFontTextStyle

    init(
        fontName: String,
        cascadeFontNames: [String],
        size: CGFloat,
        dynamicTypeSize: DynamicTypeSize,
        registrationRevision: Int = 0,
        textStyle: ThemeFontTextStyle = .body
    ) {
        self.fontName = fontName
        self.cascadeFontNames = cascadeFontNames
        self.size = size
        self.dynamicTypeSize = dynamicTypeSize
        self.registrationRevision = registrationRevision
        self.textStyle = textStyle
    }
}

/// A small LRU cache. Token data can be server-driven, so every cache has an
/// explicit bound instead of retaining every theme and override ever observed.
nonisolated final class BoundedCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct State: Sendable {
        var storage: [Key: Value] = [:]
        var recency: [Key] = []

        mutating func markRecentlyUsed(_ key: Key) {
            recency.removeAll { $0 == key }
            recency.append(key)
        }

        mutating func insert(_ value: Value, for key: Key, limit: Int) {
            storage[key] = value
            markRecentlyUsed(key)
            if storage.count > limit {
                storage.removeValue(forKey: recency.removeFirst())
            }
        }
    }

    private let countLimit: Int
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(countLimit: Int) {
        precondition(countLimit > 0)
        self.countLimit = countLimit
    }

    // Work around swiftlang/swift#90385.
    @_optimize(none)
    deinit {}

    subscript(key: Key) -> Value? {
        get {
            state.withLock { state in
                guard let value = state.storage[key] else { return nil }
                state.markRecentlyUsed(key)
                return value
            }
        }
        set {
            state.withLock { state in
                if let newValue {
                    state.insert(newValue, for: key, limit: countLimit)
                } else {
                    state.storage.removeValue(forKey: key)
                    state.recency.removeAll { $0 == key }
                }
            }
        }
    }

    /// Makes lookup and creation atomic with respect to cache invalidation.
    func value(for key: Key, create: @Sendable () -> Value) -> Value {
        state.withLock { state in
            if let value = state.storage[key] {
                state.markRecentlyUsed(key)
                return value
            }

            let value = create()
            state.insert(value, for: key, limit: countLimit)
            return value
        }
    }

    var count: Int { state.withLock { $0.storage.count } }

    func removeAll(where shouldRemove: @Sendable (Key) -> Bool) {
        state.withLock { state in
            state.recency.removeAll { key in
                guard shouldRemove(key) else { return false }
                state.storage.removeValue(forKey: key)
                return true
            }
        }
    }
}

nonisolated enum ThemeProxyCache {
    static let colorCache = BoundedCache<ThemeTokenCacheKey, Color>(countLimit: 256)
    static let fontCache = BoundedCache<ThemeTokenCacheKey, ThemeFont>(countLimit: 256)
    static let unitCache = BoundedCache<ThemeTokenCacheKey, CGFloat>(countLimit: 512)
#if canImport(UIKit)
    static let uiFontCache = BoundedCache<ThemeFontCacheKey, UIFont>(countLimit: 256)
#endif
    static let swiftUIFontCache = BoundedCache<ThemeFontCacheKey, Font>(countLimit: 256)

    static func invalidateFonts(named postScriptNames: Set<String>) {
        guard !postScriptNames.isEmpty else { return }

        let usesInvalidatedFont: @Sendable (ThemeFontCacheKey) -> Bool = { key in
            postScriptNames.contains(key.fontName)
                || !postScriptNames.isDisjoint(with: key.cascadeFontNames)
        }

#if canImport(UIKit)
        uiFontCache.removeAll(where: usesInvalidatedFont)
#endif
        swiftUIFontCache.removeAll(where: usesInvalidatedFont)
    }
}
