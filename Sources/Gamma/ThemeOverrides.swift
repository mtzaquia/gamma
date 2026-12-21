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
import SwiftUI

/// A batch of complete token replacements for one view subtree.
///
/// Setting an alias twice keeps the last set of modes. Gamma checks the batch
/// against the inherited theme when applying it. A failure rejects the entire batch.
nonisolated public struct ThemeOverrides: Decodable, Hashable, Sendable {
    private(set) var colors: [String: [String: RawColor.Mode]] = [:]
    private(set) var fonts: [String: [String: RawFont.Mode]] = [:]
    private(set) var units: [String: [String: RawUnit.Mode]] = [:]
    private(set) var custom: [String: [String: [String: ThemeJSONValue]]] = [:]

    /// Starts with no changes.
    public init() {}

    /// Decodes dictionaries keyed by family, alias and mode name.
    ///
    /// - Throws: A decoding error for an invalid dictionary or built-in mode shape.
    public init(from decoder: any Decoder) throws {
        let root = try decoder.container(keyedBy: ThemeCodingKey.self)
        for key in root.allKeys {
            switch key.stringValue {
            case Theme.Colors.key: colors = try root.decode(type(of: colors), forKey: key)
            case Theme.Fonts.key: fonts = try root.decode(type(of: fonts), forKey: key)
            case Theme.Units.key: units = try root.decode(type(of: units), forKey: key)
            default: custom[key.stringValue] = try root.decode([String: [String: ThemeJSONValue]].self, forKey: key)
            }
        }
    }

    /// Replaces the color modes for an alias.
    ///
    /// - Throws: ``ThemeValidationError`` if the alias belongs to a different group.
    public mutating func set<S: ThemeAliasScope>(_ alias: Theme.Alias<S>, modes: [String: RawColor.Mode]) throws
    where S.Family == Theme.Colors {
        colors[try key(alias)] = modes
    }

    /// Replaces the font modes for an alias.
    ///
    /// - Throws: ``ThemeValidationError`` if the alias belongs to a different group.
    public mutating func set<S: ThemeAliasScope>(_ alias: Theme.Alias<S>, modes: [String: RawFont.Mode]) throws
    where S.Family == Theme.Fonts {
        fonts[try key(alias)] = modes
    }

    /// Replaces the numeric modes for an alias.
    ///
    /// - Throws: ``ThemeValidationError`` if the alias belongs to a different group.
    public mutating func set<S: ThemeAliasScope>(_ alias: Theme.Alias<S>, modes: [String: RawUnit.Mode]) throws
    where S.Family == Theme.Units {
        units[try key(alias)] = modes
    }

    /// Snapshots app-defined modes as JSON, including reference-type payloads.
    ///
    /// - Throws: ``ThemeValidationError`` for a group mismatch or a coding error
    ///   when the supplied modes cannot be represented as JSON.
    public mutating func set<S: ThemeAliasScope>(_ alias: Theme.Alias<S>, modes: [String: S.Family.Token.Mode]) throws
    where S.Family: ThemeExtension, S.Family.Token.Mode: Encodable {
        let name = try key(alias)
        let data = try JSONEncoder().encode(modes)
        custom[S.Family.key, default: [:]][name] = try JSONDecoder().decode([String: ThemeJSONValue].self, from: data)
    }

    private func key<S: ThemeAliasScope>(_ alias: Theme.Alias<S>) throws -> String {
        if let group = S.groupName, alias.tokenGroup != group {
            throw ThemeValidationError(["\(alias.rawValue) must belong to group \(group)"])
        }
        return alias.rawValue
    }
}

public extension View {
    /// Applies token replacements to readers in this subtree.
    ///
    /// A rejected batch logs a warning and leaves the inherited theme intact.
    /// Use the throwing `RawTheme.applying(_:extensions:)` to handle errors directly.
    func themeOverrides(_ overrides: ThemeOverrides) -> some View {
        modifier(OverrideModifier(overrides: overrides))
    }
}

private struct OverrideModifier: ViewModifier {
    @Environment(\.themeExtensions) private var extensions
    let overrides: ThemeOverrides

    func body(content: Content) -> some View {
        content.transformEnvironment(\.theme) { @Sendable [overrides, families = extensions.values] theme in
            do {
                theme = try theme.applying(overrides, extensions: families)
                ThemeDiagnostics.overridesApplied(theme, overrides: overrides)
            } catch {
                ThemeDiagnostics.warn("[override] rejected", [String(describing: error)])
            }
        }
    }
}

nonisolated public extension RawTheme {
    /// Returns a derived theme without altering the original.
    ///
    /// - Parameters:
    ///   - changes: Complete replacements covering every inherited mode of each changed token.
    ///   - extensions: Custom families needed to decode and validate the changes.
    /// - Throws: ``ThemeValidationError`` for unknown tokens, unregistered custom
    ///   families, missing inherited modes or invalid mode values.
    func applying(_ changes: ThemeOverrides, extensions: [any ThemeExtension.Type] = []) throws -> Self {
        guard changes != ThemeOverrides() else { return self }
        var issues: [ThemeValidationIssue] = []
        for (alias, modes) in changes.colors { Self.validateModes(modes, token: alias, issues: &issues) }
        for (alias, modes) in changes.fonts { Self.validateModes(modes, token: alias, issues: &issues) }
        for (alias, modes) in changes.units { Self.validateModes(modes, token: alias, issues: &issues) }
        guard issues.isEmpty else { throw ThemeValidationError(issues.sortedForDiagnostics().map(\.description)) }

        var result = self
        try replace(&result.colors, changes.colors, \.modes, "colors")
        try replace(&result.fonts, changes.fonts, \.modes, "fonts")
        try replace(&result.units, changes.units, \.modes, "units")

        let updated = extensions.filter { changes.custom[$0.key] != nil }
        for (family, entries) in changes.custom {
            guard updated.contains(where: { $0.key == family }),
                  case var .object(tokens)? = result.extensionPayloads[family] else {
                throw ThemeValidationError(["Unknown or unregistered family \(family)"])
            }
            for (name, modes) in entries {
                guard case var .object(token)? = tokens[name], case let .object(old)? = token["modes"] else {
                    throw ThemeValidationError(["Unknown token \(family).\(name)"])
                }
                try requireModes(old, in: modes, path: "\(family).\(name)")
                token["modes"] = .object(modes)
                tokens[name] = .object(token)
            }
            result.extensionPayloads[family] = .object(tokens)
        }

        var hash = Hasher()
        hash.combine(overrideHash)
        hash.combine(changes)
        result.overrideHash = hash.finalize()
        issues = updated.flatMap { result.extensionValidationIssues(for: $0) }
        guard issues.isEmpty else { throw ThemeValidationError(issues.sortedForDiagnostics().map(\.description)) }
        return result
    }

    private func replace<Token, Mode>(
        _ tokens: inout [String: Token], _ entries: [String: [String: Mode]],
        _ path: WritableKeyPath<Token, [String: Mode]>, _ family: String
    ) throws {
        for (name, modes) in entries {
            guard var token = tokens[name] else { throw ThemeValidationError(["Unknown token \(family).\(name)"]) }
            try requireModes(token[keyPath: path], in: modes, path: "\(family).\(name)")
            token[keyPath: path] = modes
            tokens[name] = token
        }
    }

    private func requireModes<T>(_ old: [String: T], in modes: [String: T], path: String) throws {
        let missing = Set(old.keys).subtracting(modes.keys)
        guard missing.isEmpty else { throw ThemeValidationError(["\(path) is missing modes \(missing.sorted())"]) }
    }
}
