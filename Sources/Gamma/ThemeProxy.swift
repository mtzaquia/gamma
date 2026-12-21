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
import SwiftUI

/// An immutable snapshot of the theme and modes selected for a view update.
///
/// Read the current value through ``ThemeReader``. A copy passed to a helper
/// or task keeps the same theme and selections after the view updates.
nonisolated public struct ThemeProxy: Sendable {
    static let empty = Self(theme: .empty, modes: .init(), colorScheme: .light)

    let theme: RawTheme
    let modes: ThemeModes
    let colorScheme: ColorScheme
}

nonisolated public extension ThemeProxy {
    /// Resolves a consumer-defined alias to its selected mode payload.
    ///
    /// The active ``ThemeModeResolving`` implementation selects the mode name
    /// for each custom family. Readers share the decoded family and return the
    /// selected value. Failures produce a Gamma resolution
    /// diagnostic and return `nil`.
    ///
    /// - Parameter alias: The typed token alias to resolve.
    /// - Returns: The selected mode payload, or `nil` when the family, token,
    ///   selection, or selected mode is unavailable or invalid.
    func resolve<Scope: ThemeAliasScope>(
        _ alias: Theme.Alias<Scope>
    ) -> Scope.Family.Value?
    where Scope.Family: ThemeExtension {
        guard let name = modes[Scope.Family.self], !name.isEmpty else {
            fail(alias, "the resolver did not provide a non-empty mode name")
            return nil
        }
        do {
            let raw = try theme.family(Scope.Family.self)?.tokens[alias.rawValue]
            return token(raw, for: alias).flatMap { mode(name, in: $0, for: alias) }
        } catch {
            fail(alias, "the payload is invalid: \(themeDecodingDescription(error))")
            return nil
        }
    }

    /// Resolves a color alias to a `Color` that adapts to light and dark mode.
    ///
    /// - Parameter alias: An alias from any group owned by ``Theme/Colors``.
    /// - Returns: The resolved dynamic color, or Gamma's color fallback when
    ///   resolution fails.
    func color(_ alias: Theme.Alias<Theme.Colors>) -> Color {
        resolveColor(alias)
    }

    /// Resolves a stored color alias while preserving its group restriction.
    func color(_ alias: some ThemeTokenAlias<Theme.Colors>) -> Color {
        resolveColor(alias.themeAlias)
    }

    private func resolveColor<Scope: ThemeAliasScope>(_ alias: Theme.Alias<Scope>) -> Color
    where Scope.Family == Theme.Colors {
        let color = token(theme.colors[alias.rawValue], for: alias)
        let selection = modes.colors
        return ColorPair(
            light: color.flatMap { mode(selection.light, in: $0, for: alias) },
            dark: color.flatMap { mode(selection.dark, in: $0, for: alias) }
        ).color(for: colorScheme)
    }

    /// Resolves a font alias to a ``ThemeFont`` for the current layout direction.
    /// Pass the result to Gamma's `View.font(_:)` modifier.
    ///
    /// - Parameter alias: An alias from any group owned by ``Theme/Fonts``.
    /// - Returns: The resolved theme font, or a system-font fallback when
    ///   resolution fails.
    func font(_ alias: Theme.Alias<Theme.Fonts>) -> ThemeFont {
        resolveFont(alias)
    }

    /// Resolves a stored font alias while preserving its group restriction.
    func font(_ alias: some ThemeTokenAlias<Theme.Fonts>) -> ThemeFont {
        resolveFont(alias.themeAlias)
    }

    private func resolveFont<Scope: ThemeAliasScope>(_ alias: Theme.Alias<Scope>) -> ThemeFont
    where Scope.Family == Theme.Fonts {
        let selection = modes.fonts
        guard let font = token(theme.fonts[alias.rawValue], for: alias),
              let primary = mode(selection.primary, in: font, for: alias)
        else { return .fallback }

        return ThemeFont(
            fontName: primary.fontName,
            cascadeFontNames: selection.cascades.compactMap {
                mode($0, in: font, for: alias)?.fontName
            },
            fontSize: primary.fontSize,
            lineHeight: primary.lineHeight,
            letterSpacing: primary.letterSpacing,
            textCase: .init(primary.textCase),
            textStyle: font.textStyle
        )
    }

    /// Resolves a unit alias to a `CGFloat` for this platform.
    ///
    /// - Parameter alias: An alias from any group owned by ``Theme/Units``.
    /// - Returns: The resolved unit, or `0` when resolution fails.
    func unit(_ alias: Theme.Alias<Theme.Units>) -> CGFloat {
        resolveUnit(alias)
    }

    /// Resolves a stored unit alias while preserving its group restriction.
    func unit(_ alias: some ThemeTokenAlias<Theme.Units>) -> CGFloat {
        resolveUnit(alias.themeAlias)
    }

    private func resolveUnit<Scope: ThemeAliasScope>(_ alias: Theme.Alias<Scope>) -> CGFloat
    where Scope.Family == Theme.Units {
        guard let unit = token(theme.units[alias.rawValue], for: alias) else { return 0 }
        return mode(modes.units, in: unit, for: alias) ?? 0
    }
}

nonisolated private extension ThemeProxy {
    func token<Scope, Token: ThemeToken>(
        _ raw: Token?,
        for alias: Theme.Alias<Scope>
    ) -> Token? {
        guard let raw else {
            fail(alias, "the token does not exist")
            return nil
        }
        if let group = Scope.groupName, raw.group != group {
            fail(alias, "the token belongs to group \(raw.group.debugDescription), not \(group.debugDescription)")
            return nil
        }
        return raw
    }

    func mode<Scope, Token: ThemeToken>(
        _ name: String,
        in token: Token,
        for alias: Theme.Alias<Scope>
    ) -> Token.Mode? {
        guard let value = token.modes[name] else {
            fail(alias, "mode \(name) is missing")
            return nil
        }
        return value
    }

    func fail<Scope>(_ alias: Theme.Alias<Scope>, _ detail: String) {
        guard theme != .empty else { return }
        ThemeDiagnostics.warn(
            "[resolve] token unavailable",
            ["\(Scope.Family.key).\(alias.rawValue.debugDescription): \(detail)"],
            themeID: theme.id
        )
    }
}

/// A dynamic color depends only on the two selected values.
nonisolated private struct ColorPair: Hashable, Sendable {
    let light: Theme.Colors.Value?
    let dark: Theme.Colors.Value?

#if !os(watchOS)
    private static let cache = BoundedCache<Self, Color>(countLimit: 256)
#endif

    func color(for scheme: ColorScheme) -> Color {
#if os(watchOS)
        let chosen = scheme == .dark ? dark : light
        return Color(uiColor: chosen.flatMap(platformColor) ?? (scheme == .dark ? .white : .black))
#else
        if let cached = Self.cache[self] { return cached }
        let light = light.flatMap(platformColor) ?? .black
        let dark = dark.flatMap(platformColor) ?? .white
#if canImport(UIKit)
        let color = Color(uiColor: UIColor { @Sendable trait in
            trait.userInterfaceStyle == .dark ? dark : light
        })
#elseif canImport(AppKit)
        let color = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
#endif
        Self.cache[self] = color
        return color
#endif
    }

    private func platformColor(_ mode: Theme.Colors.Value) -> PlatformColor? {
        PlatformColor(hex: mode.hex)?.withAlphaComponent(mode.alpha)
    }
}

#if canImport(UIKit)
private typealias PlatformColor = UIColor
#elseif canImport(AppKit)
private typealias PlatformColor = NSColor
#endif
