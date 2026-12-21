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

@testable import Gamma

nonisolated private enum WrongGroup: ThemeTokenGroup {
    typealias Family = Theme.Colors
    static let name = "other"
}

@Suite("Token resolution")
struct TokenResolutionTests {
    private func theme() throws -> RawTheme {
        try ThemeResource(fileName: "Modifier.theme.json").load(from: .module)
    }

    private func proxy(_ theme: RawTheme) -> ThemeProxy {
        ThemeProxy(snapshot: .init(
            theme: theme,
            modeResolver: DefaultThemeModeResolver(),
            context: .init(colorScheme: .light, layoutDirection: .leftToRight, horizontalSizeClass: nil),
            extensions: .empty,
            fontRegistration: .ready
        ))
    }

#if !DEBUG
    // A group mismatch intentionally asserts in Debug.
    @Test("A rejected color alias cannot replace a valid color in another reader")
    func colorIsolation() throws {
        let base = try theme()
        let first = proxy(base)
        let second = proxy(base)
        let alias = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        let wrong = try JSONDecoder().decode(
            Theme.Alias<WrongGroup>.self,
            from: Data(#""content/text""#.utf8)
        )
        for scheme in [ColorScheme.light, .dark] {
            var environment = EnvironmentValues()
            environment.colorScheme = scheme
            let original = first.color(alias).resolve(in: environment)
            let fallback = second.color(wrong).resolve(in: environment)
            #expect(original != fallback)
            #expect(first.color(alias).resolve(in: environment) == original)
        }
    }
#endif

    @Test("A unit uses its selected mode directly")
    func unitIsResolvable() throws {
        let reader = proxy(try theme())
        let alias = Theme.Alias<Theme.Units>(rawValue: "spacing/default")
        #expect(reader.unit(alias) == 12)
    }

    @Test("Empty cascade names identify their index during validation")
    func emptyCascade() throws {
        let modes = ThemeModes(fonts: .init(primary: "default", cascades: ["default", ""]))
        let issues = try theme().validationIssues(modes: modes)
        #expect(issues.contains { $0.path == "resolver.fonts.cascades[1]" })
    }

    @Test("Color and unit overrides leave earlier snapshots unchanged")
    func overridesDoNotAffectOtherReaders() throws {
        let base = try theme()
        var changed = base
        let unit = Theme.Alias<Theme.Units>(rawValue: "spacing/default")
        let color = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        let overrides = try ThemeOverrides(tokens: [
            ThemeTokenOverride(unit, modes: ["default": 24]),
            ThemeTokenOverride(color, modes: [
                "light": .init(hex: "#FF0000", alpha: 0.5),
                "dark": .init(hex: "#00FF00", alpha: 1),
            ]),
        ])
        #expect(changed.apply(overrides).isEmpty)
        let first = proxy(base)
        let second = proxy(changed)
        var environment = EnvironmentValues()
        environment.colorScheme = .light
        let original = first.color(color).resolve(in: environment)
        #expect(second.color(color).resolve(in: environment).opacity == 0.5)
        #expect(first.color(color).resolve(in: environment) == original)
        #expect(second.unit(unit) == 24)
        #expect(first.unit(unit) == 12)
    }
}
