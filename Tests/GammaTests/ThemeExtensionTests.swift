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
    @Test("A custom root key decodes directly as a keyed token dictionary")
    func flatTokenDictionaryDecodes() throws {
        let theme = try decode(Self.themeJSON)
        let decodedTokens = try ThemeExtensionTokenCache.tokens(
            for: Theme.TestGradients.self,
            in: theme
        )
        let tokens = try #require(decodedTokens)
        let hero = try #require(tokens["brand/hero"])

        #expect(hero.name == "Hero")
        #expect(hero.group == "brand")
        #expect(hero.modes["light"]?.stops == ["color/start", "color/end"])
    }

    @Test("Registered extensions validate their shared token structure")
    func registeredExtensionStructureIsValidated() throws {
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
        let issues = theme.validationIssues(
            extensions: [Theme.TestGradients.self]
        )
        let paths = Set(issues.map(\.path))

        #expect(paths.contains("gradients.brand/hero.name"))
        #expect(paths.contains("gradients.brand/hero.group"))
        #expect(paths.contains("gradients.brand/hero.modes"))
    }

    @Test("Registered extensions must be present in the installed theme")
    func registeredExtensionMustBePresent() throws {
        let extensionStart = try #require(Self.themeJSON.range(of: ",\n  \"gradients\":"))
        let json = String(Self.themeJSON[..<extensionStart.lowerBound]) + "\n}"
        let theme = try decode(json)
        let issues = theme.validationIssues(
            extensions: [Theme.TestGradients.self]
        )

        #expect(issues.contains {
            $0.path == "gradients" && $0.message == "registered extension payload is missing"
        })
    }

    @Test("Registered extensions validate their concrete token payload")
    func registeredExtensionPayloadIsValidated() throws {
        let json = Self.themeJSON.replacingOccurrences(
            of: #""stops": ["color/start", "color/end"]"#,
            with: #""stops": "invalid""#
        )
        let theme = try decode(json)
        let issues = theme.validationIssues(
            extensions: [Theme.TestGradients.self]
        )

        #expect(issues.contains {
            $0.path == "gradients" && $0.message.contains("TestGradientToken")
        })
    }

#if canImport(UIKit)
    @Test("ThemeProxy returns the resolver-selected concrete mode type")
    func proxyReturnsSelectedConcreteMode() async throws {
        let rawTheme = try decode(Self.themeJSON)
        var resolvedStops: [String]?
        var installedExtensionCount = 0
        let view = ExtensionProbe { mode, extensionCount in
            resolvedStops = mode?.stops
            installedExtensionCount = extensionCount
        }
            .theme(
                rawTheme,
                modeResolver: TestExtensionModeResolver(),
                extensions: [Theme.TestGradients.self]
            )
            .environment(\.colorScheme, .dark)
        let hostingController = UIHostingController(rootView: view)
        let window = UIWindow(frame: UIScreen.main.bounds)

        window.rootViewController = hostingController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        await Task.yield()

        #expect(resolvedStops == ["color/end", "color/start"])
        #expect(installedExtensionCount == 1)
        window.isHidden = true
    }

#endif

    @Test("Registered extensions validate the resolver-selected mode")
    func registeredExtensionModeIsValidated() throws {
        let theme = try decode(Self.themeJSON)
        let missingSelection = ThemeModes()
        let registration = Theme.TestGradients.self

        let selectionIssues = theme.validationIssues(
            selections: [missingSelection],
            extensions: [registration]
        )
        #expect(selectionIssues.contains {
            $0.path == "resolver.gradients"
        })

        var invalidSelection = missingSelection
        invalidSelection[Theme.TestGradients.self] = "highContrast"
        let modeIssues = theme.validationIssues(
            selections: [invalidSelection],
            extensions: [registration]
        )
        #expect(modeIssues.contains {
            $0.path == "gradients.brand/hero.modes.highContrast"
        })
    }

    @Test("Environment registration values compare by family identity")
    func environmentRegistrationsCompareByFamilyIdentity() {
        let gradients = ThemeExtensionRegistrations([Theme.TestGradients.self])
        let sameGradients = ThemeExtensionRegistrations([Theme.TestGradients.self])
        let otherFamily = ThemeExtensionRegistrations([ReferenceGradients.self])

        #expect(gradients == sameGradients)
        #expect(gradients != otherFamily)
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

    @Test("Downloaded custom families require registration and their concrete payloads")
    func remoteCustomFamily() throws {
        let reference = try decode(Self.themeJSON)
        var modes = ThemeModes()
        modes[Theme.TestGradients.self] = "light"
        let data = Data(Self.themeJSON.replacingOccurrences(of: "color/start", with: "color/promo").utf8)
        let event = try reference.decodeVariant(from: data, modes: [modes], extensions: [Theme.TestGradients.self])
        let broken = Self.themeJSON.replacingOccurrences(of: #""group": "brand""#, with: #""group": "other""#)
        #expect(throws: ThemeValidationError.self) {
            try reference.decodeVariant(from: Data(broken.utf8), modes: [modes], extensions: [Theme.TestGradients.self])
        }
        #expect(throws: ThemeValidationError.self) { try event.validate(against: reference, modes: modes) }
        let invalid = try decode(Self.themeJSON.replacingOccurrences(of: #""stops""#, with: #""values""#))
        #expect(throws: ThemeValidationError.self) {
            try invalid.validate(against: reference, modes: modes, extensions: [Theme.TestGradients.self])
        }
        let json = #"{"gradients":{"brand/hero":{"light":{"stops":[1]},"dark":{"stops":[]}}}}"#
        let changes = try JSONDecoder().decode(ThemeOverrides.self, from: Data(json.utf8))
        #expect(throws: ThemeValidationError.self) {
            try event.applying(changes, extensions: [Theme.TestGradients.self])
        }
        let valid = json.replacingOccurrences(of: "[1]", with: #"["updated"]"#)
        let patch = try JSONDecoder().decode(ThemeOverrides.self, from: Data(valid.utf8))
        let derived = try event.applying(patch, extensions: [Theme.TestGradients.self])
        let tokens = try ThemeExtensionTokenCache.tokens(for: Theme.TestGradients.self, in: derived)
        #expect(tokens?["brand/hero"]?.modes["light"]?.stops == ["updated"])
    }

    @Test("Extension overrides replace modes and invalidate cached token data")
    func extensionOverridesReplaceModes() throws {
        var theme = try decode(Self.themeJSON)
        let original = try ThemeExtensionTokenCache.tokens(
            for: Theme.TestGradients.self,
            in: theme
        )
        #expect(original?["brand/hero"]?.modes["light"]?.stops == ["color/start", "color/end"])

        var overrides = ThemeOverrides()
        try overrides.set(
            Theme.TestGradients.BrandAlias.brandHero,
            modes: [
                "light": TestGradientToken.Mode(stops: ["brand/start", "brand/end"]),
                "dark": TestGradientToken.Mode(stops: ["brand/end", "brand/start"]),
            ]
        )

        theme = try theme.applying(overrides, extensions: [Theme.TestGradients.self])
        let replaced = try ThemeExtensionTokenCache.tokens(
            for: Theme.TestGradients.self,
            in: theme
        )
        #expect(replaced?["brand/hero"]?.modes["light"]?.stops == ["brand/start", "brand/end"])
    }

    @Test("Reference payloads resolved off main are owned by each caller")
    func referencePayloadsAreNotShared() async throws {
        let theme = try decode(Self.themeJSON)
        try await Task.detached {
            let snapshot = ThemeProxy.Snapshot(
                theme: theme,
                modeResolver: TestExtensionModeResolver(),
                context: ThemeModeContext(
                    colorScheme: .light,
                    layoutDirection: .leftToRight,
                    horizontalSizeClass: nil
                ),
                extensions: ThemeExtensionRegistrations([ReferenceGradients.self]),
                fontsPending: false
            )
            let proxy = ThemeProxy(snapshot: snapshot)
            let alias = Theme.Alias<ReferenceGradients>(rawValue: "brand/hero")

            let first = try #require(proxy.resolve(alias))
            first.stops.removeAll()

            let second = try #require(proxy.resolve(alias))
            #expect(second.stops == ["color/start", "color/end"])
        }.value
    }

    private func decode(_ json: String) throws -> RawTheme {
        try JSONDecoder().decode(RawTheme.self, from: Data(json.utf8))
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

nonisolated public struct TestGradientToken: ThemeExtensionToken {
    nonisolated public struct Mode: Codable, Hashable, Sendable {
        public let stops: [String]

        public init(stops: [String]) {
            self.stops = stops
        }
    }

    public let name: String
    public let group: String
    public let modes: [String: Mode]
}

public extension Theme {
    nonisolated enum TestGradients {
        public static let key = "gradients"
    }
}

extension Theme.TestGradients: ThemeExtension {
    public typealias Token = TestGradientToken
}

public extension Theme.TestGradients {
    nonisolated enum BrandGroup: ThemeTokenGroup {
        public typealias Family = Theme.TestGradients
        public static let name = "brand"
    }

    typealias BrandAlias = Theme.Alias<BrandGroup>
}

public extension Theme.Alias where Scope == Theme.TestGradients.BrandGroup {
    static var brandHero: Self { Self(rawValue: "brand/hero") }
}

#if canImport(UIKit)
private struct ExtensionProbe: View {
    @ThemeReader private var theme
    @Environment(\.themeExtensions) private var themeExtensions

    let onResolve: (TestGradientToken.Mode?, Int) -> Void

    var body: some View {
        onResolve(theme.resolve(.brandHero), themeExtensions.count)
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
    typealias Token = ReferenceGradientToken
    static let key = "gradients"
}

nonisolated private struct ReferenceGradientToken: ThemeExtensionToken {
    nonisolated final class Mode: Decodable {
        var stops: [String]
    }

    let name: String
    let group: String
    let modes: [String: Mode]
}
