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

import GammaSchema
import Foundation
import os

/// A bundled theme and the target that owns it.
///
/// Generated resources are static values. Copies share the first successful
/// decode, including across concurrent loads and SwiftUI installations.
nonisolated public struct ThemeResource: Hashable, Sendable {
    /// The bundle-relative resource path, including the .theme.json suffix.
    public let fileName: String
    private let bundle: Bundle
    private let cached = OSAllocatedUnfairLock<RawTheme?>(initialState: nil)

    /// Creates a resource with its own cache. Retain it across view updates
    /// when constructing a resource manually.
    ///
    /// - Parameters:
    ///   - fileName: The path relative to the bundle's resources directory.
    ///   - bundle: The bundle containing the theme.
    public init(fileName: String, bundle: Bundle = .main) {
        self.fileName = fileName
        self.bundle = bundle
    }

    /// Synchronously loads the theme on the calling thread, or returns the cached value.
    ///
    /// - Throws: ``ThemeResourceError`` if the file is missing or invalid.
    ///   Failed loads leave the resource available for another attempt.
    public func load() throws -> RawTheme {
        try cached.withLock { value in
            if let value { return value }
            let theme = try decode()
            value = theme
            return theme
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fileName == rhs.fileName
            && lhs.bundle.bundleURL.standardizedFileURL == rhs.bundle.bundleURL.standardizedFileURL
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(fileName)
        hasher.combine(bundle.bundleURL.standardizedFileURL)
    }

    private func decode() throws -> RawTheme {
        let parts = fileName.split(separator: "/")
        let name = parts.last.map(String.init)
        let directory = parts.dropLast().joined(separator: "/")
        guard !parts.contains(".."), let name,
              let url = bundle.url(forResource: name, withExtension: nil, subdirectory: directory.isEmpty ? nil : directory)
        else {
            throw ThemeResourceError.notFound(fileName: fileName, bundle: bundle.bundleURL)
        }

        do {
            return try JSONDecoder().decode(RawTheme.self, from: Data(contentsOf: url))
        } catch {
            throw ThemeResourceError.invalidTheme(fileName: fileName, underlying: error)
        }
    }
}

/// Errors produced while loading a generated theme resource.
nonisolated public enum ThemeResourceError: Error, LocalizedError {
    case notFound(fileName: String, bundle: URL)
    case invalidTheme(fileName: String, underlying: any Error)

    public var errorDescription: String? {
        switch self {
        case let .notFound(fileName, bundle):
            "Theme resource \(fileName.debugDescription) was not found in bundle at \(bundle.path)."
        case let .invalidTheme(fileName, underlying):
            "Theme resource \(fileName.debugDescription) is invalid: \(themeDecodingDescription(underlying))"
        }
    }
}
