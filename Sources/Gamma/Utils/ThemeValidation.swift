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

package typealias ThemeValidationIssue = GammaSchema.ThemeValidationIssue

/// Recoverable validation failures encountered before publishing theme data.
nonisolated public struct ThemeValidationError: Error, CustomStringConvertible, Sendable {
    /// The schema, contract or mode failures encountered.
    public let issues: [String]
    /// One diagnostic per line.
    public var description: String { issues.joined(separator: "\n") }
    init(_ issues: [String]) { self.issues = issues }
}

nonisolated extension RawTheme {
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
    ) throws {
        let expected = reference.aliasContract
        let actual = aliasContract
        var errors = themeContractDifferences(expected: expected, actual: actual)
        let registered = Set(extensions.map { $0.key })
        for key in Set(actual.keys).subtracting(["colors", "fonts", "units"]).subtracting(registered).sorted() {
            errors.append("Unregistered family \(key)")
        }
        errors += validationIssues(
            modes: modes, extensions: extensions, validatesFontAvailability: validatesFontAvailability
        ).map(\.description)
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
        modes: ThemeModes? = nil,
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) -> [ThemeValidationIssue] {
        var issues = schemaValidationIssues()
        issues.append(contentsOf: extensions.flatMap {
            extensionValidationIssues(for: $0, modes: modes)
        })

        guard let modes else {
            return issues.sortedForDiagnostics()
        }

        let colorSelection = modes.colors
        let fontSelection = modes.fonts
        let unitSelection = modes.units

        func requireName(_ name: String, at path: String) {
            if name.isEmpty {
                issues.append(.init(path: path, message: "mode name must not be empty"))
            }
        }
        requireName(colorSelection.light, at: "resolver.colors.light")
        requireName(colorSelection.dark, at: "resolver.colors.dark")
        requireName(fontSelection.primary, at: "resolver.fonts.primary")
        requireName(unitSelection, at: "resolver.units")
        for (index, name) in fontSelection.cascades.enumerated() {
            requireName(name, at: "resolver.fonts.cascades[\(index)]")
        }

        let colorModes = Set([colorSelection.light, colorSelection.dark]).subtracting([""])
        let fontModes = Set([fontSelection.primary] + fontSelection.cascades).subtracting([""])
        for (token, color) in colors {
            for mode in colorModes {
                if color.modes[mode] == nil {
                    issues.append(.init(path: "colors.\(token).modes.\(mode)", message: "mode selected by the resolver is missing"))
                }
            }
        }

        for (token, font) in fonts {
            for mode in fontModes {
                guard let value = font.modes[mode] else {
                    issues.append(.init(path: "fonts.\(token).modes.\(mode)", message: "mode selected by the resolver is missing"))
                    continue
                }

                if validatesFontAvailability,
                   !PlatformFontAvailabilityBackend().isFontAvailable(
                    named: value.fontName,
                    size: value.fontSize
                ) {
                    issues.append(.init(
                        path: "fonts.\(token).modes.\(mode).fontName",
                        message: "PostScript name \(value.fontName.inspecting) is not available to this process"
                    ))
                }
            }
        }

        for (token, unit) in units where !unitSelection.isEmpty && unit.modes[unitSelection] == nil {
            issues.append(.init(
                path: "units.\(token).modes.\(unitSelection)",
                message: "mode selected by the resolver is missing"
            ))
        }

        return issues.sortedForDiagnostics()
    }

}

nonisolated enum ThemeDiagnostics {
    private nonisolated static let reportedKeys = OSAllocatedUnfairLock(initialState: Set<String>())

    static func validate(
        _ theme: RawTheme,
        modes: ThemeModes,
        extensions: [any ThemeExtension.Type] = [],
        validatesFontAvailability: Bool = true
    ) {
        guard theme != .empty else { return }

        let key = validationKey(
            theme: theme,
            modes: modes,
            extensions: extensions,
            validatesFontAvailability: validatesFontAvailability
        )
        guard markReported(key) else { return }

        let issues = theme.validationIssues(
            modes: modes,
            extensions: extensions,
            validatesFontAvailability: validatesFontAvailability
        ).uniqueSortedForDiagnostics()

        guard !issues.isEmpty else {
            gammaLog.gammaDebug(
                theme.overrideHash != 0
                    ? .overridesValidated(
                        themeID: theme.id,
                        colors: theme.colors.count,
                        fonts: theme.fonts.count,
                        units: theme.units.count
                    )
                    : .themeValidated(
                        themeID: theme.id,
                        colors: theme.colors.count,
                        fonts: theme.fonts.count,
                        units: theme.units.count
                    )
            )
            return
        }

        reportFailure(
            consolidatedMessage(
                heading: "[theme] ⚠ validation failed | id=\(theme.id) issues=\(issues.count)",
                issues: issues
            )
        )
    }

    static func overridesApplied(_ theme: RawTheme, overrides: ThemeOverrides) {
        let key = "overrides|\(theme.instanceID)|\(theme.overrideHash)"
        guard markReported(key) else { return }
        gammaLog.gammaDebug(.overridesApplied(
            themeID: theme.id,
            colors: overrides.colors.count,
            fonts: overrides.fonts.count,
            units: overrides.units.count,
            extensions: overrides.custom.values.reduce(0) { $0 + $1.count }
        ))
    }

    static func fontRegistrationFailed(_ issues: [FontRegistrationIssue]) {
        let issues = Array(Set(issues)).sorted {
            if $0.fileName == $1.fileName {
                $0.reason < $1.reason
            } else {
                $0.fileName < $1.fileName
            }
        }
        guard !issues.isEmpty else { return }

        let key = "font-registration|" + issues.map(\.description).joined(separator: "|")
        guard markReported(key) else { return }

        reportFailure(
            (["[font] ⚠ registration failed | issues=\(issues.count)"]
                + issues.map { "  • \($0.description)" })
                .joined(separator: "\n")
        )
    }

    static func resolutionFailure(
        kind: String,
        alias: String,
        themeInstanceID: UUID,
        detail: String
    ) {
        guard themeInstanceID != RawTheme.empty.instanceID else { return }

        let key = "resolution|\(themeInstanceID)|\(kind)|\(alias)|\(detail)"
        guard markReported(key) else { return }
        reportFailure("[resolve] ⚠ \(kind) token \(alias.inspecting) could not be resolved | \(detail)")
    }

    private static func validationKey(
        theme: RawTheme,
        modes: ThemeModes,
        extensions: [any ThemeExtension.Type],
        validatesFontAvailability: Bool
    ) -> String {
        let extensionIdentity = extensions
            .map { "\(ObjectIdentifier($0))" }
            .sorted()
            .joined(separator: ",")
        return "validation|\(theme.instanceID)|\(theme.overrideHash)"
            + "|\(modes.hashValue)|\(extensionIdentity)"
            + "|fonts=\(validatesFontAvailability)"
    }

    private static func markReported(_ key: String) -> Bool {
        reportedKeys.withLock { $0.insert(key).inserted }
    }

    private static func reportFailure(_ message: String) {
        gammaLog.gammaWarning(message)
#if DEBUG
        assertionFailure(message)
#endif
    }

    private static func consolidatedMessage(
        heading: String,
        issues: [ThemeValidationIssue]
    ) -> String {
        ([heading] + issues.map { "  • \($0.description)" }).joined(separator: "\n")
    }
}

nonisolated private extension Array where Element == ThemeValidationIssue {
    func sortedForDiagnostics() -> Self {
        sorted {
            if $0.path == $1.path {
                $0.message < $1.message
            } else {
                $0.path < $1.path
            }
        }
    }

    func uniqueSortedForDiagnostics() -> Self {
        Array(Set(self)).sortedForDiagnostics()
    }
}

nonisolated private extension String {
    var inspecting: String {
        "\"\(self)\""
    }
}
