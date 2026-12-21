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

        #expect(modes.colors == ThemeColorModeSelection(light: "light", dark: "dark"))
        #expect(modes.fonts == ThemeFontModeSelection(primary: "default"))
        #expect(modes.units == "default")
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

        #expect(modes.fonts == ThemeFontModeSelection(primary: "default"))
        #expect(modes.units == "default")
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

        #expect(compactModes.units == "compact")
        #expect(regularModes.units == "regular")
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

    @Test("The environment uses the current resolver for all twelve SwiftUI contexts")
    func environmentMatchesResolverForEveryContext() {
        let resolver = ContextModeResolver(revision: 1)
        var environment = EnvironmentValues()
        environment.themeModeResolver = resolver
        let sizeClasses: [UserInterfaceSizeClass?] = [.compact, .regular, nil]

        for colorScheme in [ColorScheme.light, .dark] {
            for layoutDirection in [LayoutDirection.leftToRight, .rightToLeft] {
                for horizontalSizeClass in sizeClasses {
                    let context = ThemeModeContext(
                        colorScheme: colorScheme,
                        layoutDirection: layoutDirection,
                        horizontalSizeClass: horizontalSizeClass
                    )
                    #expect(environment.themeModeResolver.modes(for: context) == resolver.modes(for: context))
                }
            }
        }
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

    @Test("Sibling readers resolve their own size class under one installation")
    func siblingSizeClasses() throws {
        let theme = try JSONDecoder().decode(RawTheme.self, from: Data(Self.themeJSON.utf8))
        var compact: CGFloat?
        var regular: CGFloat?
        var overrides = ThemeOverrides()
        try overrides.set(Theme.Alias<Theme.Units>(rawValue: "spacing/default"), modes: ["compact": 10, "regular": 31])
        let view = VStack {
            UnitProbe { compact = $0 }
                .environment(\.horizontalSizeClass, .compact)
            UnitProbe { regular = $0 }
                .environment(\.horizontalSizeClass, .regular)
                .themeOverrides(overrides)
        }
        .theme(theme, modeResolver: ResponsiveModeResolver())
        .environment(\.horizontalSizeClass, .compact)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(compact == 12)
        #expect(regular == 31)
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
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = context.colorScheme == .dark ? "night" : "day"
        modes[TestMotion.self] = context.horizontalSizeClass == .compact ? "reduced" : "expressive"
        return modes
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
