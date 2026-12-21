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

import Foundation
import GammaSchema

/// The shared structure of a token in a mode-resolved theme family.
///
/// Conforming types define the metadata shared by every family token and
/// the concrete value stored under each mode name. In a target whose default
/// isolation is `MainActor`, declare the token and mode types `nonisolated` so
/// their synthesized `Decodable` conformances can run during theme decoding.
nonisolated public protocol ThemeExtensionToken: Decodable {
    /// The concrete value decoded for one mode.
    associatedtype Mode: Decodable

    /// The display name supplied by the theme producer.
    var name: String { get }

    /// The group used to organize related tokens.
    var group: String { get }

    /// The token values keyed by mode name.
    var modes: [String: Mode] { get }
}

/// Identifies the family and optional group constraint carried by a token alias.
nonisolated public protocol ThemeAliasScope: Sendable {
    /// The family that resolves aliases in this scope.
    associatedtype Family: ThemeTokenFamily

    /// The exact token group required by the scope, or `nil` for any group in
    /// the family.
    static var groupName: String? { get }
}

/// The common contract for built-in and custom token families.
///
/// Conform app-defined families to ``ThemeExtension`` to select and resolve
/// a named mode for each custom token.
nonisolated public protocol ThemeTokenFamily: ThemeAliasScope where Family == Self {
    /// The top-level JSON key whose value is the family's token dictionary.
    static var key: String { get }

    /// The concrete token decoded for this family.
    associatedtype Token: ThemeExtensionToken
}

/// An app-defined family whose tokens each supply a value for one selected mode.
///
/// Use the family type as a subscript on ``ThemeModes`` and register it with
/// the theme modifier to validate the payload during installation.
nonisolated public protocol ThemeExtension: ThemeTokenFamily {}

public extension ThemeTokenFamily {
    /// Family-scoped aliases accept tokens from any group.
    nonisolated static var groupName: String? { nil }
}

nonisolated extension RawColor: ThemeExtensionToken {}
nonisolated extension RawFont: ThemeExtensionToken {}
nonisolated extension RawUnit: ThemeExtensionToken {}

public extension Theme {
    /// The built-in color token family.
    nonisolated enum Colors: ThemeTokenFamily {
        /// The top-level JSON key for color tokens.
        nonisolated public static let key = "colors"
        /// The decoded token type for this family.
        public typealias Token = RawColor
    }

    /// The built-in font token family.
    nonisolated enum Fonts: ThemeTokenFamily {
        /// The top-level JSON key for font tokens.
        nonisolated public static let key = "fonts"
        /// The decoded token type for this family.
        public typealias Token = RawFont
    }

    /// The built-in numeric unit token family.
    nonisolated enum Units: ThemeTokenFamily {
        /// The top-level JSON key for numeric unit tokens.
        nonisolated public static let key = "units"
        /// The decoded token type for this family.
        public typealias Token = RawUnit
    }
}

/// Associates a generated token group with the family that resolves its aliases.
///
/// Gamma generates one marker conforming to this protocol for every distinct
/// non-empty `group` value in each built-in or consumer-defined family. Tokens
/// with an empty group use their family as the alias scope instead.
nonisolated public protocol ThemeTokenGroup: ThemeAliasScope {
    /// The exact non-empty `group` value stored in the theme.
    static var name: String { get }
}

public extension ThemeTokenGroup {
    /// Group-scoped aliases require the marker's exact group name.
    nonisolated static var groupName: String? { name }
}

nonisolated struct ThemeExtensionRegistrations: Equatable, Sendable {
    static let empty = Self([])

    let values: [any ThemeExtension.Type]
    private let identifiers: [ObjectIdentifier]

    var count: Int { values.count }

    init(_ values: [any ThemeExtension.Type]) {
        self.values = values
        identifiers = values.map(ObjectIdentifier.init)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.identifiers == rhs.identifiers
    }
}

nonisolated extension RawTheme {
    func extensionValidationIssues<Extension: ThemeExtension>(
        for _: Extension.Type,
        modes: ThemeModes?
    ) -> [ThemeValidationIssue] {
        let structuralIssues = extensionStructureValidationIssues(forKey: Extension.key)
        guard structuralIssues.isEmpty else { return structuralIssues }

        do {
            let tokens = try ThemeExtensionTokenCache.tokens(for: Extension.self, in: self) ?? [:]
            guard let modes else { return [] }
            guard let selectedMode = modes[Extension.self] else {
                return [ThemeValidationIssue(
                    path: "resolver.\(Extension.key)",
                    message: "mode selection is required for the registered extension"
                )]
            }
            guard !selectedMode.isEmpty else {
                return [ThemeValidationIssue(
                    path: "resolver.\(Extension.key)",
                    message: "mode name must not be empty"
                )]
            }

            return tokens.compactMap { alias, token in
                guard token.modes[selectedMode] == nil else { return nil }
                return ThemeValidationIssue(
                    path: "\(Extension.key).\(alias).modes.\(selectedMode)",
                    message: "mode selected by the resolver is missing"
                )
            }
        } catch {
            return [ThemeValidationIssue(
                path: Extension.key,
                message: "does not match \(String(describing: Extension.Token.self)): "
                    + themeDecodingDescription(error)
            )]
        }
    }

    private func extensionStructureValidationIssues(forKey key: String) -> [ThemeValidationIssue] {
        guard !key.isEmpty else {
            return [.init(path: "extensions", message: "extension key must not be empty")]
        }
        guard let payload = extensionPayloads[key] else {
            return [.init(path: key, message: "registered extension payload is missing")]
        }
        guard case let .object(tokens) = payload else {
            return [.init(path: key, message: "expected a keyed token dictionary")]
        }

        var issues: [ThemeValidationIssue] = []
        for (alias, payload) in tokens {
            let path = "\(key).\(alias)"
            if alias.isEmpty {
                issues.append(.init(path: key, message: "token key must not be empty"))
            }
            guard case let .object(token) = payload else {
                issues.append(.init(path: path, message: "expected a token object"))
                continue
            }

            switch token["name"] {
            case let .string(name) where !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                break
            case .string:
                issues.append(.init(path: "\(path).name", message: "token name must not be empty"))
            case nil:
                issues.append(.init(path: "\(path).name", message: "field is required"))
            default:
                issues.append(.init(path: "\(path).name", message: "expected a string"))
            }

            switch token["group"] {
            case let .string(group):
                if let issue = extensionTokenIdentityIssue(alias: alias, group: group, path: path) {
                    issues.append(issue)
                }
            case nil:
                issues.append(.init(path: "\(path).group", message: "field is required"))
            default:
                issues.append(.init(path: "\(path).group", message: "expected a string"))
            }

            switch token["modes"] {
            case let .object(modes) where modes.isEmpty:
                issues.append(.init(path: "\(path).modes", message: "token must define at least one mode"))
            case let .object(modes):
                for mode in modes.keys where mode.isEmpty {
                    issues.append(.init(path: "\(path).modes", message: "mode name must not be empty"))
                }
            case nil:
                issues.append(.init(path: "\(path).modes", message: "field is required"))
            default:
                issues.append(.init(path: "\(path).modes", message: "expected a keyed mode dictionary"))
            }
        }
        return issues
    }

    private func extensionTokenIdentityIssue(
        alias: String,
        group: String,
        path: String
    ) -> ThemeValidationIssue? {
        if group.isEmpty {
            return alias.contains("/")
                ? .init(
                    path: "\(path).group",
                    message: "an empty group requires a single-component token key"
                )
                : nil
        }

        let components = alias.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2,
              components[0] == group,
              !components[1].isEmpty
        else {
            return .init(
                path: "\(path).group",
                message: "expected token key \(group.debugDescription)/<name>"
            )
        }
        return nil
    }
}

nonisolated private struct ThemeExtensionTokenCacheKey: Hashable, Sendable {
    let themeInstanceID: UUID
    let overrideHash: Int
    let extensionType: ObjectIdentifier
    let alias: String?
}

nonisolated enum ThemeExtensionTokenCache {
    // Extension tokens only promise Decodable. Share their encoded data and
    // give each caller its own decoded values, including reference payloads.
    private static let cache = BoundedCache<ThemeExtensionTokenCacheKey, Data>(countLimit: 128)

    static func tokens<Extension: ThemeExtension>(
        for _: Extension.Type,
        in theme: RawTheme
    ) throws -> [String: Extension.Token]? {
        try decodeTokens(for: Extension.self, in: theme, alias: nil)
    }

    static func token<Extension: ThemeExtension>(
        _ alias: String,
        for _: Extension.Type,
        in theme: RawTheme
    ) throws -> Extension.Token? {
        try decodeTokens(for: Extension.self, in: theme, alias: alias)?[alias]
    }

    private static func decodeTokens<Extension: ThemeExtension>(
        for _: Extension.Type,
        in theme: RawTheme,
        alias: String?
    ) throws -> [String: Extension.Token]? {
        let key = ThemeExtensionTokenCacheKey(
            themeInstanceID: theme.instanceID,
            overrideHash: theme.overrideHash,
            extensionType: ObjectIdentifier(Extension.self),
            alias: alias
        )
        let data: Data
        if let cached = cache[key] {
            data = cached
        } else {
            guard var payload = theme.extensionPayloads[Extension.key] else { return nil }
            if let alias, case let .object(tokens) = payload {
                guard let token = tokens[alias] else { return nil }
                payload = .object([alias: token])
            }

            data = try JSONEncoder().encode(payload)
            cache[key] = data
        }
        return try JSONDecoder().decode([String: Extension.Token].self, from: data)
    }
}
