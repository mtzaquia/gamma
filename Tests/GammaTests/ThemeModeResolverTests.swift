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
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit
#endif
@testable import Gamma

@Suite("Theme mode resolver")
struct ThemeModeResolverTests {
    @Test("Default resolver uses default font and unit modes")
    func defaultResolverUsesDefaultFontAndUnitModes() {
        let modes = DefaultThemeModeResolver().modes(
            for: ThemeModeContext(
                colorScheme: .light,
                layoutDirection: .leftToRight,
                horizontalSizeClass: .compact
            )
        )

        #expect(
            modes[Theme.Colors.self]
                == ThemeColorModeSelection(light: "light", dark: "dark")
        )
        #expect(modes[Theme.Fonts.self] == ThemeFontModeSelection(primary: "default"))
        #expect(modes[Theme.Units.self] == "default")
    }

    @Test("Default font and unit modes do not vary with resolver context")
    func defaultFontAndUnitModesDoNotVaryWithContext() {
        let modes = DefaultThemeModeResolver().modes(
            for: ThemeModeContext(
                colorScheme: .light,
                layoutDirection: .rightToLeft,
                horizontalSizeClass: .regular
            )
        )

        #expect(modes[Theme.Fonts.self] == ThemeFontModeSelection(primary: "default"))
        #expect(modes[Theme.Units.self] == "default")
    }

    @Test("Custom resolver can use horizontal size class")
    func customResolverCanUseHorizontalSizeClass() {
        let resolver = ResponsiveModeResolver()

        let compactModes = resolver.modes(
            for: ThemeModeContext(
                colorScheme: .light,
                layoutDirection: .leftToRight,
                horizontalSizeClass: .compact
            )
        )
        let regularModes = resolver.modes(
            for: ThemeModeContext(
                colorScheme: .light,
                layoutDirection: .leftToRight,
                horizontalSizeClass: .regular
            )
        )

        #expect(compactModes[Theme.Units.self] == "compact")
        #expect(regularModes[Theme.Units.self] == "regular")
    }

    @Test("Custom family modes are selected dynamically by typed family")
    func customFamilyModesAreDynamicallySelected() {
        let resolver = ExtensionModeResolver()
        let lightModes = resolver.modes(
            for: ThemeModeContext(
                colorScheme: .light,
                layoutDirection: .leftToRight,
                horizontalSizeClass: .compact
            )
        )
        let darkModes = resolver.modes(
            for: ThemeModeContext(
                colorScheme: .dark,
                layoutDirection: .leftToRight,
                horizontalSizeClass: .regular
            )
        )

        #expect(lightModes[Theme.TestGradients.self] == "day")
        #expect(darkModes[Theme.TestGradients.self] == "night")
        #expect(lightModes[TestMotion.self] == "reduced")
        #expect(darkModes[TestMotion.self] == "expressive")
    }

    @Test("The installed table matches the resolver for all twelve SwiftUI contexts")
    func modeTableMatchesResolverForEveryContext() {
        let resolver = ContextModeResolver(revision: 1)
        let table = ThemeModeResolution().table(for: resolver)
        let sizeClasses: [UserInterfaceSizeClass?] = [.compact, .regular, nil]

        for colorScheme in [ColorScheme.light, .dark] {
            for layoutDirection in [LayoutDirection.leftToRight, .rightToLeft] {
                for horizontalSizeClass in sizeClasses {
                    let context = ThemeModeContext(
                        colorScheme: colorScheme,
                        layoutDirection: layoutDirection,
                        horizontalSizeClass: horizontalSizeClass
                    )
                    #expect(table.modes(for: context) == resolver.modes(for: context))
                }
            }
        }
    }

    @Test("The installed table refreshes when the resolver cache identity changes")
    func modeTableRefreshesWhenResolverIdentityChanges() {
        let resolution = ThemeModeResolution()
        let context = ThemeModeContext(
            colorScheme: .dark,
            layoutDirection: .rightToLeft,
            horizontalSizeClass: nil
        )

        let first = resolution.table(for: ContextModeResolver(revision: 1))
        let same = resolution.table(for: ContextModeResolver(revision: 1))
        let updatedResolver = ContextModeResolver(revision: 2)
        let updated = resolution.table(for: updatedResolver)

        #expect(first == same)
        #expect(first.resolverID != updated.resolverID)
        #expect(first.modes(for: context) != updated.modes(for: context))
        #expect(updated.modes(for: context) == updatedResolver.modes(for: context))
    }

    @Test("Token cache scope follows the theme, resolver identity, and environment")
    func cacheScopeTracksResolutionInputs() {
        let themeID = UUID()
        let resolverID = UUID()

        func scope(
            theme: UUID = themeID,
            resolver: UUID = resolverID,
            appearance: ColorScheme = .light,
            sizeClass: UserInterfaceSizeClass = .compact
        ) -> ThemeCacheScope {
            ThemeCacheScope(
                themeInstanceID: theme,
                overrideHash: 0,
                resolverID: resolver,
                context: ThemeModeContext(
                    colorScheme: appearance,
                    layoutDirection: .leftToRight,
                    horizontalSizeClass: sizeClass
                )
            )
        }

        #expect(scope() != scope(sizeClass: .regular))
        #expect(scope() != scope(appearance: .dark))
        #expect(scope() != scope(theme: UUID()))
        #expect(scope() != scope(resolver: UUID()))
        #expect(ThemeTokenCacheKey(scope: scope(), alias: "background")
            == ThemeTokenCacheKey(scope: scope(), alias: "background"))
    }

#if canImport(UIKit)
    @Test("Theme modifier injects the resolver used by ThemeProxy")
    func themeModifierInjectsResolverUsedByThemeProxy() async throws {
        let rawTheme = try JSONDecoder().decode(
            RawTheme.self,
            from: Data(Self.themeJSON.utf8)
        )
        var resolvedUnit: CGFloat?

        let view = UnitProbe { resolvedUnit = $0 }
            .theme(rawTheme, modeResolver: ResponsiveModeResolver())
            .environment(\.horizontalSizeClass, .regular)
        let hostingController = UIHostingController(rootView: view)
        let window = UIWindow(frame: UIScreen.main.bounds)

        window.rootViewController = hostingController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        await Task.yield()

        #expect(resolvedUnit == 24)
        window.isHidden = true
    }

    private static let themeJSON = """
        {
          "id": "test-theme",
          "defaults": {
            "font": "typography/body",
            "primaryTextColor": "content/text"
          },
          "colors": {
            "content/text": {
              "name": "Text",
              "group": "content",
              "description": "",
              "modes": {
                "day": { "hex": "#111111", "alpha": 1 },
                "night": { "hex": "#EEEEEE", "alpha": 1 }
              }
            }
          },
          "fonts": {
            "typography/body": {
              "name": "Body",
              "group": "typography",
              "description": "ios:body",
              "modes": {
                "primary": {
                  "fontSize": 16,
                  "fontName": "Helvetica",
                  "lineHeight": 20,
                  "letterSpacing": 0,
                  "textCase": "ORIGINAL"
                }
              }
            }
          },
          "units": {
            "spacing/default": {
              "name": "spacing",
              "group": "spacing",
              "description": "",
              "modes": {
                "compact": 12,
                "regular": 24
              }
            }
          }
        }
        """
#endif
}

private struct ContextModeResolver: ThemeModeResolving {
    let revision: Int

    var cacheIdentity: AnyHashable { revision }

    func modes(for context: ThemeModeContext) -> ThemeModes {
        ThemeModes(
            colors: .init(light: context.colorScheme == .light ? "light" : "dim", dark: "dark"),
            fonts: .init(primary: context.layoutDirection == .leftToRight ? "latin" : "arabic"),
            units: "\(revision)-\(context.horizontalSizeClass.debugDescription)"
        )
    }
}

private struct ResponsiveModeResolver: ThemeModeResolving {
    var fallbackUnitMode = "default"

    var cacheIdentity: AnyHashable { fallbackUnitMode }

    func modes(for context: ThemeModeContext) -> ThemeModes {
        let unitMode: String
        switch context.horizontalSizeClass {
        case .compact:
            unitMode = "compact"
        case .regular:
            unitMode = "regular"
        case nil:
            unitMode = fallbackUnitMode
        @unknown default:
            unitMode = fallbackUnitMode
        }

        return ThemeModes(
            colors: ThemeColorModeSelection(light: "day", dark: "night"),
            fonts: ThemeFontModeSelection(primary: "primary"),
            units: unitMode
        )
    }
}

private struct ExtensionModeResolver: ThemeModeResolving {
    func modes(for context: ThemeModeContext) -> ThemeModes {
        ThemeModes(
            colors: .init(light: "light", dark: "dark"),
            fonts: .init(primary: "default"),
            units: "default",
            extensions: [
                ThemeModeAssignment(
                    Theme.TestGradients.self,
                    mode: context.colorScheme == .dark ? "night" : "day"
                ),
                ThemeModeAssignment(
                    TestMotion.self,
                    mode: context.horizontalSizeClass == .compact ? "reduced" : "expressive"
                ),
            ]
        )
    }
}

nonisolated private enum TestMotion: ThemeExtension {
    typealias Token = TestMotionToken

    static let key = "motion"
}

nonisolated private struct TestMotionToken: ThemeExtensionToken {
    let name: String
    let group: String
    let modes: [String: String]
}

#if canImport(UIKit)
nonisolated private enum SpacingGroup: ThemeTokenGroup {
    typealias Family = Theme.Units
    static let name = "spacing"
}

private typealias SpacingAlias = Theme.Alias<SpacingGroup>

private struct UnitProbe: View {
    @ThemeReader private var theme

    let onResolve: (CGFloat) -> Void

    var body: some View {
        let resolvedUnit = theme.unit(SpacingAlias(rawValue: "spacing/default"))
        onResolve(resolvedUnit)
        return Color.clear
    }
}
#endif
