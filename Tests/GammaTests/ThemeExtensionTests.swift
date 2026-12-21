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

@Suite("Theme extensions")
struct ThemeExtensionTests {
    private var light: ThemeModes {
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = "light"
        return modes
    }

    @Test("A custom root key decodes directly as a keyed token dictionary")
    func flatTokenDictionaryDecodes() throws {
        let theme = try decode(Self.themeJSON)
        let decodedTokens = try theme.family(Theme.TestGradients.self)?.tokens
        let tokens = try #require(decodedTokens)
        let hero = try #require(tokens["brand/hero"])

        #expect(hero.name == "Hero")
        #expect(hero.group == "brand")
        #expect(hero.modes["light"]?.stops == ["color/start", "color/end"])
    }

    @Test("Reserved asset keys are skipped even when their contents cannot be decoded as custom values")
    func reservedAssetKeys() throws {
        let reference = try decode(Self.themeJSON)
        let source = Self.themeJSON.replacingOccurrences(
            of: #""units": {}"#,
            with: #""units": {}, "assets": {"legacy": 1e400}, "illustrations": {"old": {}}"#
        )
        let event = try reference.decodeVariant(from: Data(source.utf8), modes: [light])
        #expect(event.extensionPayloads.keys.sorted() == ["gradients"])
    }

    @Test("Invalid JSON values retain the path to the failing array element", arguments: [
        ("1e400", "outside the supported range"), (#""\uD800""#, "Invalid JSON string"),
    ])
    func nestedValueFailure(value: String, reason: String) throws {
        let reference = try decode(Self.themeJSON)
        let source = Self.themeJSON.replacingOccurrences(
            of: #""color/start", "color/end""#, with: #""color/start", \#(value)"#
        )
        do {
            _ = try reference.decodeVariant(from: Data(source.utf8), modes: [light])
            Issue.record("Accepted invalid value \(value)")
        } catch {
            #expect(error.description.contains("gradients.brand/hero.modes.light.stops[1]"))
            #expect(error.description.contains(reason))
        }
    }

    @Test("Downloads and typed overrides preserve decimals, integer limits and wide exponents")
    func numericPayloads() throws {
        let json = """
        {"fraction":0.123456789012345678901,"large":18446744073709551616,
         "signed":-9223372036854775808,"unsigned":18446744073709551615,"scale":1e200}
        """
        let expected = try JSONDecoder().decode(Measurements.Value.self, from: Data(json.utf8))
        let source = Self.themeJSON.replacingOccurrences(
            of: #""units": {}"#,
            with: #""units": {}, "measurements": {"sample": {"name":"Sample","group":"","modes":{"base":\#(json)}}}"#
        )
        let reference = try decode(source)
        var modes = light
        modes[Measurements.self] = "base"
        let event = try reference.decodeVariant(from: Data(source.utf8), modes: [modes])
        let alias = Theme.Alias<Measurements>(rawValue: "sample")
        let reader = ThemeProxy(theme: event, modes: modes, colorScheme: .light)
        #expect(reader.resolve(alias) == expected)

        var replacement = expected
        replacement.fraction = -expected.fraction
        var changes = ThemeOverrides()
        try changes.set(alias, modes: ["base": replacement])
        let updated = try event.applying(changes, modes: modes)
        #expect(ThemeProxy(theme: updated, modes: modes, colorScheme: .light).resolve(alias) == replacement)
    }

    @Test("Selected families validate their shared token structure")
    func selectedFamilyStructureIsValidated() throws {
        let json = Self.themeJSON
            .replacingOccurrences(of: #""name": "Hero""#, with: #""name": """#)
            .replacingOccurrences(of: #""group": "brand","#, with: "")
            .replacingOccurrences(
                of: "        \"light\": { \"stops\": [\"color/start\", \"color/end\"] },\n",
                with: ""
            )
            .replacingOccurrences(
                of: "        \"dark\": { \"stops\": [\"color/end\", \"color/start\"] }\n",
                with: ""
            )
        let theme = try decode(json)
        let issues = theme.validationIssues(selections: [light])
        let paths = Set(issues.map(\.path))

        #expect(paths.contains("gradients.brand/hero.name"))
        #expect(paths.contains("gradients.brand/hero.group"))
        #expect(paths.contains("gradients.brand/hero.modes"))
    }

    @Test("Selected families must be present in the installed theme")
    func selectedFamilyMustBePresent() throws {
        let extensionStart = try #require(Self.themeJSON.range(of: ",\n  \"gradients\":"))
        let json = String(Self.themeJSON[..<extensionStart.lowerBound]) + "\n}"
        let theme = try decode(json)
        let issues = theme.validationIssues(selections: [light])

        #expect(issues.contains {
            $0.path == "gradients" && $0.message == "selected family payload is missing"
        })
    }

    @Test("Selected families validate their concrete token payload")
    func selectedFamilyPayloadIsValidated() throws {
        let json = Self.themeJSON.replacingOccurrences(
            of: #""stops": ["color/start", "color/end"]"#,
            with: #""stops": "invalid""#
        )
        let theme = try decode(json)
        let issues = theme.validationIssues(selections: [light])

        #expect(issues.contains {
            $0.path == "gradients" && $0.message.contains("stops")
        })
    }

#if canImport(UIKit)
    @Test("ThemeProxy returns the resolver-selected concrete mode type")
    func proxyReturnsSelectedConcreteMode() async throws {
        let rawTheme = try decode(Self.themeJSON)
        var resolvedStops: [String]?
        let view = ExtensionProbe { resolvedStops = $0?.stops }
            .theme(rawTheme, modeResolver: TestExtensionModeResolver())
            .environment(\.colorScheme, .dark)
        let hostingController = UIHostingController(rootView: view)
        let window = UIWindow(frame: UIScreen.main.bounds)

        window.rootViewController = hostingController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        await Task.yield()

        #expect(resolvedStops == ["color/end", "color/start"])
        window.isHidden = true
    }

    @Test("The override modifier gets its custom types from the active selection")
    func customScope() throws {
        let raw = try decode(Self.themeJSON)
        var patch = ThemeOverrides()
        try patch.set(Theme.TestGradients.BrandAlias.brandHero, modes: [
            "light": .init(stops: ["a"]), "dark": .init(stops: ["b"])
        ])
        var inside: [String]?
        var outside: [String]?
        let view = VStack {
            ExtensionProbe { inside = $0?.stops }.themeOverrides(patch)
            ExtensionProbe { outside = $0?.stops }
        }
        .theme(raw, modeResolver: TestExtensionModeResolver())
        .environment(\.colorScheme, .dark)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 360, height: 640))
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        #expect(inside == ["b"])
        #expect(outside == ["color/end", "color/start"])
    }

#endif

    @Test("Selected families validate the resolver-selected mode")
    func selectedFamilyModeIsValidated() throws {
        let theme = try decode(Self.themeJSON)
        let missingSelection = ThemeModes()

        let selectionIssues = theme.validationIssues(
            selections: [light, missingSelection]
        )
        #expect(selectionIssues.contains {
            $0.path == "resolver.gradients"
        })

        var invalidSelection = missingSelection
        invalidSelection[Theme.TestGradients.self] = "highContrast"
        let modeIssues = theme.validationIssues(
            selections: [invalidSelection]
        )
        #expect(modeIssues.contains {
            $0.path == "gradients.brand/hero.modes.highContrast"
        })
    }

    @Test("Selection identity includes the family type even for equal keys and mode names")
    func selectionIdentity() {
        var other = ThemeModes()
        other[ReferenceGradients.self] = "light"
        #expect(light != other)
        #expect(Set([light, other]).count == 2)
    }

    @Test("Families sharing a JSON key select independent modes with value semantics")
    func selectionsUseTypeIdentity() {
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = "light"
        modes[ReferenceGradients.self] = "dark"

        var copy = modes
        copy[Theme.TestGradients.self] = "highContrast"
        copy[ReferenceGradients.self] = nil

        #expect(modes[Theme.TestGradients.self] == "light")
        #expect(modes[ReferenceGradients.self] == "dark")
        #expect(copy[Theme.TestGradients.self] == "highContrast")
        #expect(copy[ReferenceGradients.self] == nil)
        #expect(Set([modes, copy]).count == 2)
    }

    @Test("Downloaded custom families require selections and their concrete payloads")
    func remoteCustomFamily() throws {
        let reference = try decode(Self.themeJSON)
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = "light"
        let data = Data(Self.themeJSON.replacingOccurrences(of: "color/start", with: "color/promo").utf8)
        let event = try reference.decodeVariant(from: data, modes: [modes])
        let broken = Self.themeJSON.replacingOccurrences(of: #""group": "brand""#, with: #""group": "other""#)
        #expect(throws: ThemeValidationError.self) {
            try reference.decodeVariant(from: Data(broken.utf8), modes: [modes])
        }
        #expect(throws: ThemeValidationError.self) { try event.validate(against: reference) }
        #expect(throws: ThemeValidationError.self) {
            try reference.decodeVariant(from: data, modes: [modes, .init()])
        }
        let invalid = try decode(Self.themeJSON.replacingOccurrences(of: #""stops""#, with: #""values""#))
        #expect(throws: ThemeValidationError.self) {
            try invalid.validate(against: reference, modes: modes)
        }
        let json = #"{"gradients":{"brand/hero":{"light":{"stops":[1]},"dark":{"stops":[]}}}}"#
        let changes = try JSONDecoder().decode(ThemeOverrides.self, from: Data(json.utf8))
        #expect(throws: ThemeValidationError.self) {
            try event.applying(changes, modes: modes)
        }
        let valid = json.replacingOccurrences(of: "[1]", with: #"["updated"]"#)
        let patch = try JSONDecoder().decode(ThemeOverrides.self, from: Data(valid.utf8))
        let derived = try event.applying(patch, modes: modes)
        let tokens = try derived.family(Theme.TestGradients.self)?.tokens
        #expect(tokens?["brand/hero"]?.modes["light"]?.stops == ["updated"])
    }

    @Test("Custom descriptions are optional strings in downloaded variants")
    func customDescriptions() throws {
        let reference = try decode(Self.themeJSON)
        func variant(_ description: String) -> Data {
            Data(Self.themeJSON.replacingOccurrences(
                of: #""name": "Hero""#, with: #""name": "Hero", "description": \#(description)"#
            ).utf8)
        }
        _ = try reference.decodeVariant(from: variant("null"), modes: [light])
        _ = try reference.decodeVariant(from: variant(#""New copy""#), modes: [light])
        do {
            _ = try reference.decodeVariant(from: variant("42"), modes: [light])
            Issue.record("Accepted a numeric description")
        } catch {
            #expect(error.description.contains("gradients.brand/hero.description"))
        }
    }

    @Test("Nested aliases must exist in the requested family in every downloaded mode")
    func nestedAliases() throws {
        let reference = try decode(linkedTheme)
        var modes = ThemeModes()
        modes[LinkedGradients<Theme.Colors>.self] = "light"
        _ = try reference.decodeVariant(from: Data(linkedTheme.utf8), modes: [modes])
        for invalid in ["brand/typo", "typography/body"] {
            let broken = linkedTheme.replacingOccurrences(
                of: #""dark": { "stops": ["content/text"]"#,
                with: #""dark": { "stops": ["\#(invalid)"]"#
            )
            do {
                _ = try reference.decodeVariant(from: Data(broken.utf8), modes: [modes])
                Issue.record("Accepted \(invalid) as a color")
            } catch {
                #expect(error.description.contains("brand/hero.modes.dark.stops[0]"))
                #expect(error.description.contains(invalid))
                #expect(error.description.contains("colors"))
            }
        }
    }

    @Test("Nested aliases preserve their group and can reference custom tokens")
    func nestedGroups() throws {
        let theme = try decode(linkedTheme)
        var modes = ThemeModes()
        modes[LinkedGradients<WrongColorGroup>.self] = "light"
        #expect(throws: ThemeValidationError.self) { try theme.validate(against: theme, modes: modes) }

        let custom = linkedTheme.replacingOccurrences(of: #""stops": ["content/text"]"#, with: #""stops": ["brand/hero"]"#)
        modes = ThemeModes()
        modes[LinkedGradients<Theme.TestGradients.BrandGroup>.self] = "light"
        _ = try theme.decodeVariant(from: Data(custom.utf8), modes: [modes])
        #expect(throws: ThemeValidationError.self) { try theme.validate(against: theme, modes: modes) }
    }

    @Test("A missing nested alias affects only the broken token on a direct read")
    func nestedAliasIsolation() throws {
        typealias Gradients = LinkedGradients<Theme.Colors>
        let json = linkedTheme.replacingOccurrences(
            of: #""brand/hero": {"#,
            with: #""brand/extra":{"name":"Extra","group":"brand","modes":{"light":{"stops":["missing"]}}},"brand/hero": {"#
        )
        let theme = try decode(json)
        var modes = ThemeModes()
        modes[Gradients.self] = "light"
        let proxy = ThemeProxy(theme: theme, modes: modes, colorScheme: .light)
        #expect(proxy.resolve(Theme.Alias<Gradients>(rawValue: "brand/extra")) == nil)
        #expect(proxy.resolve(Theme.Alias<Gradients>(rawValue: "brand/hero"))?.stops.first?.rawValue == "content/text")
        #expect(throws: ThemeValidationError.self) { try theme.validate(against: theme, modes: modes) }
        let standalone = try JSONDecoder().decode(Theme.Alias<Theme.Colors>.self, from: Data(#""missing""#.utf8))
        #expect(standalone.rawValue == "missing")
    }

    @Test("Typed and decoded overrides validate references without changing the parent")
    func overrideReferences() throws {
        typealias Gradients = LinkedGradients<Theme.Colors>
        let theme = try decode(linkedTheme)
        var modes = ThemeModes()
        modes[Gradients.self] = "light"
        let alias = Theme.Alias<Gradients>(rawValue: "brand/hero")
        let valid = Gradients.Value(stops: [.init(rawValue: "content/text")])
        let invalid = Gradients.Value(stops: [.init(rawValue: "brand/typo")])
        var changes = ThemeOverrides()
        try changes.set(alias, modes: ["light": valid, "dark": valid])
        let parent = try theme.applying(changes, modes: modes)
        try changes.set(alias, modes: ["light": valid, "dark": invalid])
        let data = Data(#"{"gradients":{"brand/hero":{"light":{"stops":["content/text"]},"dark":{"stops":["brand/typo"]}}}}"#.utf8)
        let decoded = try JSONDecoder().decode(ThemeOverrides.self, from: data)
        for patch in [changes, decoded] {
            #expect(throws: ThemeValidationError.self) { try parent.applying(patch, modes: modes) }
        }
        let proxy = ThemeProxy(theme: parent, modes: modes, colorScheme: .light)
        #expect(proxy.resolve(alias)?.stops == valid.stops)
    }

    @Test("Extension overrides replace modes and invalidate cached token data")
    func extensionOverridesReplaceModes() throws {
        var theme = try decode(Self.themeJSON)
        let original = try theme.family(Theme.TestGradients.self)?.tokens
        #expect(original?["brand/hero"]?.modes["light"]?.stops == ["color/start", "color/end"])

        var overrides = ThemeOverrides()
        try overrides.set(
            Theme.TestGradients.BrandAlias.brandHero,
            modes: [
                "light": Theme.TestGradients.Value(stops: ["brand/start", "brand/end"]),
                "dark": Theme.TestGradients.Value(stops: ["brand/end", "brand/start"]),
            ]
        )

        theme = try theme.applying(overrides, modes: light)
        let replaced = try theme.family(Theme.TestGradients.self)?.tokens
        #expect(replaced?["brand/hero"]?.modes["light"]?.stops == ["brand/start", "brand/end"])
    }

    @Test("Off-main reads share immutable values by type and isolate value mutations")
    func payloadOwnership() async throws {
        let theme = try decode(Self.themeJSON)
        let modes = TestExtensionModeResolver().modes(for: .init(
            colorScheme: .light, layoutDirection: .leftToRight, horizontalSizeClass: nil
        ))
        let proxy = ThemeProxy(theme: theme, modes: modes, colorScheme: .light)
        try await Task.detached {
            let alias = Theme.Alias<ReferenceGradients>(rawValue: "brand/hero")
            let first = try #require(proxy.resolve(alias))
            let second = try #require(proxy.resolve(alias))
            #expect(first === second)
            var copy = try #require(proxy.resolve(Theme.TestGradients.BrandAlias.brandHero))
            copy.stops.removeAll()
            #expect(proxy.resolve(Theme.TestGradients.BrandAlias.brandHero)?.stops == ["color/start", "color/end"])
            #expect(first.stops == ["color/start", "color/end"])
        }.value
    }

    @Test("A bad token does not hide a valid sibling, but rejects the download")
    func malformedSibling() throws {
        let good = Self.themeJSON.replacingOccurrences(
            of: #""brand/hero": {"#,
            with: #""brand/extra":{"name":"Extra","group":"brand","modes":{"light":{"stops":[]}}},"brand/hero": {"#
        )
        let broken = good.replacingOccurrences(of: #""stops":[]"#, with: #""stops":42"#)
        let reference = try decode(good)
        let invalid = try decode(broken)
        let proxy = ThemeProxy(theme: invalid, modes: light, colorScheme: .light)
        #expect(proxy.resolve(Theme.TestGradients.BrandAlias.brandHero)?.stops == ["color/start", "color/end"])
        #expect(proxy.resolve(Theme.Alias<Theme.TestGradients>(rawValue: "brand/extra")) == nil)
        #expect(throws: ThemeValidationError.self) {
            try reference.decodeVariant(from: Data(broken.utf8), modes: [light])
        }
    }

    @Test("Families survive unrelated overrides and never cross same-ID downloads")
    func payloadLifetime() throws {
        let theme = try decode(Self.themeJSON)
        let first = try #require(theme.family(ReferenceGradients.self)?.tokens["brand/hero"]?.modes["light"])
        var changes = ThemeOverrides()
        try changes.set(Theme.Alias<Theme.Colors>(rawValue: "content/text"), modes: [
            "light": .init(hex: "#000000", alpha: 1), "dark": .init(hex: "#FFFFFF", alpha: 1)
        ])
        let scoped = try theme.applying(changes)
        #expect(try scoped.family(ReferenceGradients.self)?.tokens["brand/hero"]?.modes["light"] === first)
        let replacement = try decode(Self.themeJSON)
        #expect(try replacement.family(ReferenceGradients.self)?.tokens["brand/hero"]?.modes["light"] !== first)
    }

    @Test("Concurrent first reads publish one typed view without extending the event lifetime")
    func concurrentReads() async throws {
        weak var retained: ReferenceGradients.Value?
        do {
            let theme = try decode(Self.themeJSON)
            let values = try await withThrowingTaskGroup(of: ReferenceGradients.Value.self) { group in
                for _ in 0..<32 {
                    group.addTask {
                        try #require(theme.family(ReferenceGradients.self)?.tokens["brand/hero"]?.modes["dark"])
                    }
                }
                var results = [ReferenceGradients.Value]()
                for try await value in group { results.append(value) }
                return results
            }
            let first = try #require(values.first)
            #expect(values.count == 32)
            #expect(values.allSatisfy { $0 === first })
            retained = first
        }
        #expect(retained == nil)
    }

    private func decode(_ json: String) throws -> RawTheme {
        try JSONDecoder().decode(RawTheme.self, from: Data(json.utf8))
    }

    private var linkedTheme: String {
        Self.themeJSON
            .replacingOccurrences(of: #""color/start", "color/end""#, with: #""content/text""#)
            .replacingOccurrences(of: #""color/end", "color/start""#, with: #""content/text""#)
    }

    private static let themeJSON = """
    {
      "id": "extension-theme",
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
            "light": { "hex": "#111111", "alpha": 1 },
            "dark": { "hex": "#EEEEEE", "alpha": 1 }
          }
        }
      },
      "fonts": {
        "typography/body": {
          "name": "Body",
          "group": "typography",
          "description": "ios:body",
          "modes": {
            "default": {
              "fontSize": 16,
              "fontName": "Helvetica",
              "lineHeight": 20,
              "letterSpacing": 0,
              "textCase": "ORIGINAL"
            }
          }
        }
      },
      "units": {},
      "gradients": {
        "brand/hero": {
          "name": "Hero",
          "group": "brand",
          "modes": {
            "light": { "stops": ["color/start", "color/end"] },
            "dark": { "stops": ["color/end", "color/start"] }
          }
        }
      }
    }
    """
}

nonisolated private enum Measurements: ThemeExtension {
    static let key = "measurements"

    struct Value: Codable, Equatable, Sendable {
        var fraction: Decimal
        let large: Decimal
        let signed: Int64
        let unsigned: UInt64
        let scale: Double
    }
}

nonisolated private enum LinkedGradients<Scope: ThemeAliasScope>: ThemeExtension {
    static var key: String { "gradients" }

    struct Value: Codable, Sendable {
        let stops: [Theme.Alias<Scope>]
    }
}

nonisolated private enum WrongColorGroup: ThemeTokenGroup {
    typealias Family = Theme.Colors
    static let name = "brand"
}

public extension Theme {
    nonisolated enum TestGradients: ThemeExtension {
        public static let key = "gradients"
    }
}

public extension Theme.TestGradients {
    nonisolated struct Value: Codable, Sendable {
        public var stops: [String]
    }
}

public extension Theme.TestGradients {
    nonisolated enum BrandGroup: ThemeTokenGroup {
        public typealias Family = Theme.TestGradients
        public static let name = "brand"
    }

    typealias BrandAlias = Theme.Alias<BrandGroup>
}

public extension Theme.Alias where Scope == Theme.TestGradients.BrandGroup {
    nonisolated static var brandHero: Self { Self(rawValue: "brand/hero") }
}

#if canImport(UIKit)
private struct ExtensionProbe: View {
    @ThemeReader private var theme

    let onResolve: (Theme.TestGradients.Value?) -> Void

    var body: some View {
        onResolve(theme.resolve(.brandHero))
        return Color.clear
    }
}

#endif

private struct TestExtensionModeResolver: ThemeModeResolving {
    func modes(for context: ThemeModeContext) -> ThemeModes {
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = context.colorScheme == .dark ? "dark" : "light"
        modes[ReferenceGradients.self] = "light"
        return modes
    }
}

nonisolated private enum ReferenceGradients: ThemeExtension {
    static let key = "gradients"
    nonisolated final class Value: Decodable, Sendable {
        let stops: [String]
    }
}
