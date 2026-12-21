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

package typealias ThemeValidationIssue = GammaSchema.ThemeValidationIssue

/// Recoverable failures reported before publishing a theme or override.
public typealias ThemeValidationError = GammaSchema.ThemeValidationError

nonisolated extension RawTheme {
    /// Decodes a full replacement against this reference theme before publication.
    ///
    /// - Parameters:
    ///   - data: The full JSON document from the server.
    ///   - modes: Every selection the app can use. Defaults to the standard selection.
    ///   - extensions: The concrete types of all nonempty custom families.
    ///   - validatesFontAvailability: Pass false only while new faces await registration.
    /// - Returns: The validated theme, with a fresh identity even for a repeated ID.
    /// - Throws: ``ThemeValidationError`` for invalid JSON, an empty selection list,
    ///   or any schema, alias, mode, extension or font failure.
    public func decodeVariant(
        from data: Data,
        modes: [ThemeModes] = [.init()],
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) throws(ThemeValidationError) -> Self {
        let candidate: Self
        do {
            candidate = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            if case let DecodingError.dataCorrupted(context) = error,
               let validation = context.underlyingError as? ThemeValidationError {
                throw validation
            }
            throw ThemeValidationError([themeDecodingDescription(error)])
        }
        try candidate.check(
            against: self, selections: modes, extensions: extensions,
            validatesFontAvailability: validatesFontAvailability
        )
        return candidate
    }

    /// Checks a complete downloaded theme against an app-owned reference before installation.
    ///
    /// - Parameters:
    ///   - reference: A bundled theme with the exact aliases compiled into the app.
    ///   - modes: One resolver selection. Repeat for each selection the app uses.
    ///   - extensions: The concrete types of all nonempty custom families.
    ///   - validatesFontAvailability: Check selected faces in the current process.
    ///     Pass `false` while font registration is pending.
    /// - Throws: ``ThemeValidationError`` for alias differences, missing modes,
    ///   invalid custom payloads, or unavailable faces when checked.
    public func validate(
        against reference: RawTheme,
        modes: ThemeModes = .init(),
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) throws(ThemeValidationError) {
        try check(
            against: reference, selections: [modes], extensions: extensions,
            validatesFontAvailability: validatesFontAvailability
        )
    }

    private func check(
        against reference: RawTheme, selections: [ThemeModes],
        extensions: [any ThemeExtension.Type], validatesFontAvailability: Bool
    ) throws(ThemeValidationError) {
        guard !selections.isEmpty else { throw ThemeValidationError(["Provide at least one mode selection"]) }
        let expected = reference.aliasContract
        let actual = aliasContract
        var errors = themeContractDifferences(expected: expected, actual: actual)
        let registered = Set(extensions.map { $0.key })
        for key in Set(actual.keys).subtracting(["colors", "fonts", "units"]).subtracting(registered).sorted() {
            errors.append("Unregistered family \(key)")
        }
        let issues = validationIssues(
            selections: selections, extensions: extensions, validatesFontAvailability: validatesFontAvailability
        )
        errors += Array(Set(issues)).sortedForDiagnostics().map(\.description)
        if !errors.isEmpty { throw ThemeValidationError(errors) }
    }

    private var aliasContract: [String: Set<String>] {
        var aliases = ["colors": Set(colors.keys), "fonts": Set(fonts.keys), "units": Set(units.keys)]
        for (key, payload) in extensionPayloads where key != "assets" && key != "illustrations" {
            guard case let .object(tokens) = payload else {
                aliases[key] = []
                continue
            }
            if !tokens.isEmpty { aliases[key] = Set(tokens.keys) }
        }
        return aliases
    }

    func validationIssues(
        selections: [ThemeModes] = [],
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) -> [ThemeValidationIssue] {
        // Built-in values were checked when decoded or overridden. Each family
        // only needs the union of the mode names used by all requested layouts.
        var issues = extensions.flatMap { extensionValidationIssues(for: $0, selections: selections) }
        var colorsNeeded = Set<String>()
        var fontsNeeded = Set<String>()
        var unitsNeeded = Set<String>()
        func require(_ name: String, at path: String, in names: inout Set<String>) {
            if name.isEmpty {
                issues.append(.init(path: "resolver.\(path)", message: "mode name must not be empty"))
            } else {
                names.insert(name)
            }
        }
        for modes in selections {
            require(modes.colors.light, at: "colors.light", in: &colorsNeeded)
            require(modes.colors.dark, at: "colors.dark", in: &colorsNeeded)
            require(modes.fonts.primary, at: "fonts.primary", in: &fontsNeeded)
            for (index, name) in modes.fonts.cascades.enumerated() {
                require(name, at: "fonts.cascades[\(index)]", in: &fontsNeeded)
            }
            require(modes.units, at: "units", in: &unitsNeeded)
        }
        issues += modeIssues(colors, family: "colors", names: colorsNeeded)
        issues += modeIssues(units, family: "units", names: unitsNeeded)
        issues += modeIssues(fonts, family: "fonts", names: fontsNeeded) { value, path in
            guard validatesFontAvailability, ThemeFont.face(named: value.fontName, size: value.fontSize) == nil
            else { return nil }
            return .init(
                path: "\(path).fontName",
                message: "PostScript name \(value.fontName.debugDescription) is not available to this process"
            )
        }
        return issues
    }

    func modeIssues<Token: ThemeExtensionToken>(
        _ tokens: [String: Token], family: String, names: Set<String>,
        check: (Token.Mode, String) -> ThemeValidationIssue? = { _, _ in nil }
    ) -> [ThemeValidationIssue] {
        var issues = [ThemeValidationIssue]()
        for (alias, token) in tokens {
            for name in names {
                let path = "\(family).\(alias).modes.\(name)"
                guard let value = token.modes[name] else {
                    issues.append(.init(path: path, message: "mode selected by the resolver is missing"))
                    continue
                }
                if let issue = check(value, path) { issues.append(issue) }
            }
        }
        return issues
    }
}

nonisolated enum ThemeDiagnostics {
    private struct Selection: Hashable, Sendable {
        let id: UUID
        let overrides: Int
        let modes: ThemeModes
        let families: Set<ObjectIdentifier>
        let checkFonts: Bool
    }

    private static let checked = BoundedCache<Selection, Bool>(countLimit: 128)
    private static let warnings = BoundedCache<Int, Bool>(countLimit: 128)

    static var recordCounts: (checks: Int, warnings: Int) { (checked.count, warnings.count) }

    static func validate(
        _ theme: RawTheme,
        modes: ThemeModes,
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) {
        guard theme != .empty else { return }
        let key = Selection(
            id: theme.instanceID, overrides: theme.overrideHash, modes: modes,
            families: Set(extensions.map(ObjectIdentifier.init)), checkFonts: validatesFontAvailability
        )
        guard checked.insert(key) else { return }
        let issues = theme.validationIssues(
            selections: [modes], extensions: extensions, validatesFontAvailability: validatesFontAvailability
        )
        if !issues.isEmpty {
            warn("[theme] validation failed", issues.map(\.description), themeID: theme.id)
        } else {
            gammaLog.gammaDebug(.validated(
                themeID: theme.id, isOverride: theme.overrideHash != 0,
                colors: theme.colors.count, fonts: theme.fonts.count, units: theme.units.count
            ))
        }
    }

#if DEBUG
    private static let applied = BoundedCache<Int, Bool>(countLimit: 128)
#endif

    static func overridesApplied(_ theme: RawTheme, overrides: ThemeOverrides) {
#if DEBUG
        guard Gamma.debug != .off, applied.insert(theme.hashValue) else { return }
        gammaLog.gammaDebug(.overridesApplied(
            themeID: theme.id, colors: overrides.colors.count, fonts: overrides.fonts.count,
            units: overrides.units.count, extensions: overrides.custom.values.reduce(0) { $0 + $1.count }
        ))
#endif
    }

    static func warn(_ heading: String, _ details: [String], themeID: String? = nil) {
        guard !details.isEmpty else { return }
        let lines = Set(details).sorted()
        // Fingerprints only suppress duplicate logs. They never decide validity
        // and avoid retaining arbitrary strings from downloaded payloads.
        var fingerprint = Hasher()
        fingerprint.combine(heading)
        fingerprint.combine(themeID)
        fingerprint.combine(lines)
        guard warnings.insert(fingerprint.finalize()) else { return }
        let context = themeID.map { "theme=\($0)\n" } ?? ""
        gammaLog.gammaWarning(heading, details: context + lines.joined(separator: "\n"))
    }
}
