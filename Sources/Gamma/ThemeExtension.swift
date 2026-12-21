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
import CoreGraphics
import GammaSchema

nonisolated protocol ThemeToken {
    associatedtype Mode
    var group: String { get }
    var modes: [String: Mode] { get }
}

/// Identifies the family and optional group constraint carried by a token alias.
nonisolated public protocol ThemeAliasScope<Family>: Sendable {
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
}

/// An app-defined family whose tokens each supply a value for one selected mode.
///
/// Use the family type as a subscript on ``ThemeModes`` to select and validate it.
nonisolated public protocol ThemeExtension: ThemeTokenFamily {
    /// One mode's payload. Treat decoded values as immutable across readers.
    associatedtype Value: Decodable & Sendable
}

public extension ThemeTokenFamily {
    /// Family-scoped aliases accept tokens from any group.
    nonisolated static var groupName: String? { nil }
}

nonisolated extension RawToken: ThemeToken {}

public extension Theme {
    /// The built-in color token family.
    nonisolated enum Colors: ThemeTokenFamily {
        /// The value of one color mode in a theme or override.
        public typealias Value = ThemeColorValue

        /// The top-level JSON key for color tokens.
        nonisolated public static let key = "colors"
    }

    /// The built-in font token family.
    nonisolated enum Fonts: ThemeTokenFamily {
        /// The value of one font mode in a theme or override.
        public typealias Value = ThemeFontValue

        /// The top-level JSON key for font tokens.
        nonisolated public static let key = "fonts"
    }

    /// The built-in numeric unit token family.
    nonisolated enum Units: ThemeTokenFamily {
        /// The value of one unit mode in a theme or override.
        public typealias Value = CGFloat

        /// The top-level JSON key for numeric unit tokens.
        nonisolated public static let key = "units"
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

nonisolated struct CustomToken<Value: Decodable & Sendable>: ThemeToken, Decodable, Sendable {
    let name: String
    let group: String
    let modes: [String: Value]
}

/// Decode entries independently so a broken sibling cannot hide a valid token.
/// Full theme validation still rejects the entire document on any failure.
nonisolated struct CustomFamily<Family: ThemeExtension>: Decodable, Sendable {
    typealias Token = CustomToken<Family.Value>
    let tokens: [String: Token]
    let issues: [ThemeValidationIssue]

    init(from decoder: any Decoder) throws {
        let root = try decoder.container(keyedBy: ThemeCodingKey.self)
        var tokens = [String: Token]()
        var issues = [ThemeValidationIssue]()
        for key in root.allKeys {
            do {
                tokens[key.stringValue] = try root.decode(Token.self, forKey: key)
            } catch {
                issues.append(.init(
                    path: Family.key,
                    message: "does not match \(Family.Value.self): " + themeDecodingDescription(error)
                ))
            }
        }
        self.tokens = tokens
        self.issues = issues
    }
}

nonisolated extension RawTheme {
    func family<F: ThemeExtension>(_ type: F.Type) throws -> CustomFamily<F>? {
        try extensionPayloads[type.key]?.decoded(CustomFamily<F>.self, contract: contract)
    }

    func extensionValidationIssues<F: ThemeExtension>(
        for type: F.Type, selections: [ThemeModes] = []
    ) -> [ThemeValidationIssue] {
        let structuralIssues = extensionStructureValidationIssues(forKey: type.key)
        guard structuralIssues.isEmpty else { return structuralIssues }
        do {
            guard let family = try family(type) else { return [] }
            var names = Set<String>()
            for modes in selections {
                guard let name = modes[type], !name.isEmpty else {
                    return family.issues + [.init(
                        path: "resolver.\(type.key)",
                        message: "a named mode is required for the selected family"
                    )]
                }
                names.insert(name)
            }
            return family.issues + modeIssues(family.tokens, family: type.key, names: names)
        } catch {
            return [.init(path: type.key, message: themeDecodingDescription(error))]
        }
    }
}
