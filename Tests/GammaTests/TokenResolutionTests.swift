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
        ThemeProxy(theme: theme, modes: .init(), colorScheme: .light)
    }

    private func expectSRGB(
        _ color: Color, in scheme: ColorScheme, _ rgb: [Int], alpha: Float = 1,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let value = color.resolve(in: environment)
        let bytes = [value.red, value.green, value.blue].map { Int(($0 * 255).rounded()) }
        #expect(bytes == rgb, sourceLocation: sourceLocation)
        #expect(abs(value.opacity - alpha) < 0.00001, sourceLocation: sourceLocation)
    }

    @Test("Platform hex convenience preserves sRGB without a leading hash")
    func platformSRGB() throws {
#if canImport(UIKit)
        let color = Color(uiColor: try #require(UIColor(hex: "  cc2266 ")))
#elseif canImport(AppKit)
        let color = Color(nsColor: try #require(NSColor(hex: "  cc2266 ")))
#endif
        expectSRGB(color, in: .light, [204, 34, 102])
    }

    @Test("A single dynamic color preserves the event's sRGB bytes across appearance changes")
    func dynamicSRGB() throws {
        let event = try ThemeResource(fileName: "Event.theme.json", bundle: .module).load()
        let color = proxy(event).color(Theme.Alias<Theme.Colors>(rawValue: "content/text"))
        expectSRGB(color, in: .light, [204, 34, 102])
        expectSRGB(color, in: .dark, [238, 238, 238])
        expectSRGB(color, in: .light, [204, 34, 102])
    }

    @Test("A same-ID download and an alpha-only override leave earlier dynamic colors intact")
    func replacementColors() throws {
        let base = try theme()
        let alias = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        let original = proxy(base).color(alias)
        let url = try #require(Bundle.module.url(forResource: "Modifier.theme", withExtension: "json"))
        let source = try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: "#111111", with: "#808080")
            .replacingOccurrences(of: "#EEEEEE", with: "#007AFF")
        let remote = try base.decodeVariant(from: Data(source.utf8))
        let downloaded = proxy(remote).color(alias)
        var changes = ThemeOverrides()
        try changes.set(alias, modes: [
            "light": .init(hex: "#808080", alpha: 0.25),
            "dark": try #require(Theme.Colors.Value(hexa: "#007AFF80")),
        ])
        let scoped = proxy(try remote.applying(changes)).color(alias)
        expectSRGB(scoped, in: .light, [128, 128, 128], alpha: 0.25)
        expectSRGB(scoped, in: .dark, [0, 122, 255], alpha: 128 / 255)
        expectSRGB(downloaded, in: .light, [128, 128, 128])
        expectSRGB(proxy(remote).color(alias), in: .dark, [0, 122, 255])
        expectSRGB(original, in: .light, [17, 17, 17])
        expectSRGB(original, in: .dark, [238, 238, 238])
    }

    @Test("A missing color mode falls back only in the affected appearance")
    func missingColorMode() throws {
        let base = try theme()
        let alias = Theme.Alias<Theme.Colors>(rawValue: "content/text")
        func color(light: String, dark: String) -> Color {
            let modes = ThemeModes(colors: .init(light: light, dark: dark))
            return ThemeProxy(theme: base, modes: modes, colorScheme: .light).color(alias)
        }
        let noLight = color(light: "missing", dark: "dark")
        let noDark = color(light: "light", dark: "missing")
        expectSRGB(noLight, in: .light, [0, 0, 0])
        expectSRGB(noLight, in: .dark, [238, 238, 238])
        expectSRGB(noDark, in: .light, [17, 17, 17])
        expectSRGB(noDark, in: .dark, [255, 255, 255])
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
