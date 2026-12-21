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

import os

/// A small LRU cache. Token data can be server-driven, so every cache has an
/// explicit bound instead of retaining every theme and override ever observed.
nonisolated final class BoundedCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    private struct State: Sendable {
        var entries: [Key: (value: Value, lastUse: UInt64)] = [:]
        var clock: UInt64 = 0

        mutating func lookup(_ key: Key) -> Value? {
            clock &+= 1
            entries[key]?.lastUse = clock
            return entries[key]?.value
        }

        mutating func store(_ value: Value?, for key: Key, limit: Int) {
            clock &+= 1
            entries[key] = value.map { ($0, clock) }
            if entries.count > limit,
               let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
                entries.removeValue(forKey: oldest.key)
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
        get { state.withLock { $0.lookup(key) } }
        set { state.withLock { $0.store(newValue, for: key, limit: countLimit) } }
    }

    var count: Int { state.withLock { $0.entries.count } }
}

nonisolated extension BoundedCache where Value == Bool {
    /// Atomically claims a new key. Repeated reads update recency.
    func insert(_ key: Key) -> Bool {
        state.withLock { state in
            guard state.lookup(key) == nil else { return false }
            state.store(true, for: key, limit: countLimit)
            return true
        }
    }
}
