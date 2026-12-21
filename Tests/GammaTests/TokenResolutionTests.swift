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

nonisolated private enum WrongGroup<F: ThemeTokenFamily>: ThemeTokenGroup {
    typealias Family = F
    static var name: String { "other" }
}

@Suite("Token resolution")
struct TokenResolutionTests {
    private func theme() throws -> RawTheme {
        try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
    }

    private func proxy(_ theme: RawTheme) -> ThemeProxy {
        ThemeProxy(snapshot: .init(
            theme: theme,
            modeResolver: DefaultThemeModeResolver(),
            context: .init(colorScheme: .light, layoutDirection: .leftToRight, horizontalSizeClass: nil),
            fontsPending: false
        ))
    }

    @Test("A rejected color alias cannot replace a valid color in another reader")
    func colorIsolation() throws {
        let base = try theme()
        let first = proxy(base)
        let second = proxy(base)
        let alias = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        let wrong = try JSONDecoder().decode(
            Theme.Alias<WrongGroup<Theme.Colors>>.self,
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

    @Test("Stored font and unit aliases retain their group after decoding")
    func decodedGroups() throws {
        let reader = proxy(try theme())
        let decoder = JSONDecoder()
        let font = try decoder.decode(
            Theme.Alias<WrongGroup<Theme.Fonts>>.self, from: Data(#""typography/body""#.utf8)
        )
        let unit = try decoder.decode(
            Theme.Alias<WrongGroup<Theme.Units>>.self, from: Data(#""spacing/default""#.utf8)
        )
        #expect(reader.font(font) == .fallback)
        #expect(reader.unit(unit) == 0)
        #expect(reader.font(.init(rawValue: font.rawValue)) != .fallback)
        #expect(reader.unit(.init(rawValue: unit.rawValue)) == 12)
    }

    @Test("A unit uses its selected mode directly")
    func unitIsResolvable() throws {
        let reader = proxy(try theme())
        let alias = Theme.Alias<Theme.Units>(rawValue: "spacing/default")
        #expect(reader.unit(alias) == 12)
    }

    @Test("A later selection with a missing unit mode reports a warning and renders zero")
    func missingModeFallback() throws {
        let url = try #require(Bundle.module.url(forResource: "Modifier.theme", withExtension: "json"))
        let source = try String(contentsOf: url, encoding: .utf8)
        let changed = source.replacingOccurrences(of: #""default": 12"#, with: #""other": 12"#)
        let candidate = try theme().decodeVariant(from: Data(changed.utf8), modes: [.init(units: "other")])
        let reader = proxy(candidate)
        #expect(reader.unit(Theme.Alias<Theme.Units>(rawValue: "spacing/default")) == 0)
    }

    @Test("Empty cascade names identify their index during validation")
    func emptyCascade() throws {
        let modes = ThemeModes(fonts: .init(primary: "default", cascades: ["default", ""]))
        let issues = try theme().validationIssues(selections: [modes])
        #expect(issues.contains { $0.path == "resolver.fonts.cascades[1]" })
    }

    @Test("Color and unit overrides leave earlier snapshots unchanged")
    func overridesDoNotAffectOtherReaders() throws {
        let base = try theme()
        let unit = Theme.Alias<Theme.Units>(rawValue: "spacing/default")
        let color = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        var overrides = ThemeOverrides()
        try overrides.set(unit, modes: ["default": 24])
        try overrides.set(color, modes: [
            "light": .init(hex: "#FF0000", alpha: 0.5),
            "dark": .init(hex: "#00FF00", alpha: 1),
        ])
        let changed = try base.applying(overrides)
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
