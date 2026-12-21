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

/// The SwiftUI environment values that may influence theme mode selection.
nonisolated public struct ThemeModeContext: Hashable, Sendable {
    /// The current light or dark appearance.
    public let colorScheme: ColorScheme

    /// The current writing direction for the resolving view hierarchy.
    public let layoutDirection: LayoutDirection

    /// The current horizontal size class, when one is available.
    public let horizontalSizeClass: UserInterfaceSizeClass?

    /// Creates the context supplied to a theme mode resolver.
    ///
    /// - Parameters:
    ///   - colorScheme: The current appearance.
    ///   - layoutDirection: The current writing direction.
    ///   - horizontalSizeClass: The current horizontal size class, if available.
    public init(
        colorScheme: ColorScheme,
        layoutDirection: LayoutDirection,
        horizontalSizeClass: UserInterfaceSizeClass?
    ) {
        self.colorScheme = colorScheme
        self.layoutDirection = layoutDirection
        self.horizontalSizeClass = horizontalSizeClass
    }
}

/// The color modes used by a dynamic color in light and dark appearances.
nonisolated public struct ThemeColorModeSelection: Hashable, Sendable {
    /// The mode name used in light appearance.
    public let light: String
    /// The mode name used in dark appearance.
    public let dark: String

    /// Creates a light and dark color-mode selection.
    public init(light: String, dark: String) {
        self.light = light
        self.dark = dark
    }
}

/// The primary font mode and any modes whose font faces should be cascaded.
nonisolated public struct ThemeFontModeSelection: Hashable, Sendable {
    /// The mode that supplies metrics and the primary font face.
    public let primary: String
    /// The ordered modes whose faces are appended to the font cascade.
    public let cascades: [String]

    /// Creates a primary font-mode selection with optional cascade modes.
    public init(primary: String, cascades: [String] = []) {
        self.primary = primary
        self.cascades = cascades
    }
}

/// The mode names selected for one SwiftUI environment.
///
/// Start with the standard modes and change only the families that vary.
/// Assign custom modes by family type, for example
/// `modes[Theme.Gradients.self] = "day"`.
nonisolated public struct ThemeModes: Hashable, Sendable {
    /// The pair used to construct dynamic colors.
    public var colors: ThemeColorModeSelection

    /// The primary font mode and ordered cascade modes.
    public var fonts: ThemeFontModeSelection

    /// The mode used for numeric units.
    public var units: String

    private var custom: [ObjectIdentifier: String] = [:]

    /// Creates a selection with no custom modes.
    ///
    /// - Parameters:
    ///   - colors: Defaults to `light` and `dark`.
    ///   - fonts: Defaults to `default` without cascades.
    ///   - units: Defaults to `default`.
    public init(
        colors: ThemeColorModeSelection = .init(light: "light", dark: "dark"),
        fonts: ThemeFontModeSelection = .init(primary: "default"),
        units: String = "default"
    ) {
        self.colors = colors
        self.fonts = fonts
        self.units = units
    }

    /// The selected mode for a custom family, or `nil` if none is set.
    ///
    /// Assigning `nil` removes the selection. Each registered family requires
    /// a nonempty mode name that exists on every token in that family.
    public subscript<Family: ThemeExtension>(_ family: Family.Type) -> String? {
        get { custom[ObjectIdentifier(family)] }
        set { custom[ObjectIdentifier(family)] = newValue }
    }
}

/// Selects the raw theme modes to use for a SwiftUI environment.
///
/// Gamma evaluates the supported SwiftUI contexts on the main actor during
/// installation and whenever the resolver's cache identity changes.
@MainActor public protocol ThemeModeResolving {
    /// Identifies state that can change the modes returned for the same context.
    /// Stateless resolvers use the default type identity. A stateful resolver
    /// must return a new identity when the modes for any context change.
    var cacheIdentity: AnyHashable { get }

    /// Returns the family selections for the supplied SwiftUI environment.
    ///
    /// - Parameter context: The environment values available to mode policy.
    func modes(for context: ThemeModeContext) -> ThemeModes
}

public extension ThemeModeResolving {
    var cacheIdentity: AnyHashable {
        AnyHashable(ObjectIdentifier(Self.self))
    }
}

/// The library's standard mode resolver.
///
/// Colors use `light` and `dark`; fonts and units use `default`.
public struct DefaultThemeModeResolver: ThemeModeResolving {
    /// Creates the standard resolver.
    public init() {}

    /// Selects `light` and `dark` colors plus `default` fonts and units.
    public func modes(for _: ThemeModeContext) -> ThemeModes {
        ThemeModes()
    }
}

/// The installed resolver and its selections as seen by SwiftUI's renderer.
nonisolated struct ThemeModeTable: Equatable, Sendable {
    static let standard = Self(resolverID: nil, selections: [:])

    let resolverID: UUID?
    fileprivate let selections: [ThemeModeContext: ThemeModes]

    func modes(for context: ThemeModeContext) -> ThemeModes {
        selections[context] ?? ThemeModes()
    }
}

/// Memoizes mode selection for one mounted theme installation. The public
/// cache identity may contain a non-Sendable value, so it stays on MainActor.
@MainActor
final class ThemeModeResolution {
    private var cached: (identity: ThemeModeResolverIdentity, table: ThemeModeTable)?

    func table<Resolver: ThemeModeResolving>(for resolver: Resolver) -> ThemeModeTable {
        if Resolver.self == DefaultThemeModeResolver.self { return .standard }
        let identity = ThemeModeResolverIdentity(
            type: ObjectIdentifier(Resolver.self),
            state: resolver.cacheIdentity
        )
        if let cached, cached.identity == identity {
            return cached.table
        }

        // Keep this product exhaustive when adding fields to ThemeModeContext.
        // Unknown cases added by a future SDK fall back to standard modes.
        let sizeClasses: [UserInterfaceSizeClass?] = [nil, .compact, .regular]
        var selections: [ThemeModeContext: ThemeModes] = [:]
        for colorScheme in ColorScheme.allCases {
            for layoutDirection in LayoutDirection.allCases {
                for horizontalSizeClass in sizeClasses {
                    let context = ThemeModeContext(
                        colorScheme: colorScheme,
                        layoutDirection: layoutDirection,
                        horizontalSizeClass: horizontalSizeClass
                    )
                    selections[context] = resolver.modes(for: context)
                }
            }
        }

        let table = ThemeModeTable(resolverID: UUID(), selections: selections)
        cached = (identity, table)
        return table
    }
}

private struct ThemeModeResolverIdentity: Equatable {
    let type: ObjectIdentifier
    let state: AnyHashable
}
