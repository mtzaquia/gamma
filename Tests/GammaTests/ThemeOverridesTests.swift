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
import Testing
@testable import Gamma

@Suite("Raw theme overrides")
struct ThemeOverridesTests {
    private func base() throws -> RawTheme {
        try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
    }

    private func spacing(_ value: CGFloat) throws -> ThemeOverrides {
        var result = ThemeOverrides()
        try result.set(.spacingDefault, modes: ["default": value])
        return result
    }

    @Test("Scopes compose in order, never mutate siblings and have stable identity")
    func nestedOverrides() throws {
        let theme = try base()
        let first = try spacing(14)
        let second = try spacing(16)
        let parent = try theme.applying(first)
        let nested = try parent.applying(second)
        #expect(try theme.applying(.init()) == theme)
        #expect(try theme.applying(first).applying(second) == nested)
        #expect(try theme.applying(second).applying(first) != nested)
        #expect(try theme.applying(spacing(8)).applying(second) != nested)
        #expect(nested.units["spacing/default"]?.modes["default"] == 16)
        #expect(parent.units["spacing/default"]?.modes["default"] == 14)
        #expect(theme.units["spacing/default"]?.modes["default"] == 12)
    }

    @Test("Repeated typed replacements match the wire format")
    func wireFormat() throws {
        var changes = try spacing(10)
        try changes.set(.spacingDefault, modes: ["default": 32])
        let data = Data(#"{"units":{"spacing/default":{"default":32}}}"#.utf8)
        #expect(try changes == JSONDecoder().decode(ThemeOverrides.self, from: data))
    }

    @Test("Swift defaults produce the same overrides as explicit JSON values")
    func valueDefaults() throws {
        var changes = ThemeOverrides()
        try changes.set(Theme.Alias<Theme.Colors>(rawValue: "content/text"), modes: [
            "light": .init(hex: "#123456"), "dark": .init(hex: "#ABCDEF", alpha: 0.5),
        ])
        try changes.set(Theme.Alias<Theme.Fonts>(rawValue: "typography/body"), modes: [
            "default": .init(fontSize: 16, fontName: "system", lineHeight: 20),
        ])
        let json = ##"""
        {
          "colors": {"content/text": {"light": {"hex":"#123456","alpha":1}, "dark": {"hex":"#ABCDEF","alpha":0.5}}},
          "fonts": {"typography/body": {"default": {
            "fontSize":16,"fontName":"system","lineHeight":20,"letterSpacing":0,"textCase":"ORIGINAL"
          }}}
        }
        """##
        #expect(try changes == JSONDecoder().decode(ThemeOverrides.self, from: Data(json.utf8)))
        for field in [#","alpha":1"#, #","letterSpacing":0"#, #","textCase":"ORIGINAL""#] {
            let incomplete = json.replacingOccurrences(of: field, with: "")
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(ThemeOverrides.self, from: Data(incomplete.utf8))
            }
        }
    }

    @Test("Malformed Swift colors reject the batch with field paths in every build")
    func invalidTypedColors() throws {
        let theme = try base()
        var changes = try spacing(99)
        try changes.set(Theme.Alias<Theme.Colors>(rawValue: "content/text"), modes: [
            "light": .init(hex: "invalid", alpha: 2), "dark": .init(hex: "#123456", alpha: .nan),
        ])
        do {
            _ = try theme.applying(changes)
            Issue.record("Accepted an invalid color")
        } catch let error as ThemeValidationError {
            #expect(error.description.contains("colors.content/text.modes.light.hex"))
            #expect(error.description.contains("colors.content/text.modes.light.alpha"))
            #expect(error.description.contains("colors.content/text.modes.dark.alpha"))
        }
        #expect(theme.units["spacing/default"]?.modes["default"] == 12)
    }

    @Test("Invalid modes and missing tokens reject the entire batch in all builds")
    func rejectBatch() throws {
        let theme = try base()
        for json in [
            #"{"units":{"spacing/default":{"default":99}},"fonts":{"typography/body":{"default":{"fontSize":-9,"lineHeight":-8,"fontName":"Helvetica","letterSpacing":0,"textCase":"ORIGINAL"}}}}"#,
            #"{"units":{"spacing/default":{"default":99},"spacing/gone":{"default":1}}}"#,
            ##"{"colors":{"content/text":{"light":{"hex":"#AAAAAA","alpha":1}}}}"##,
            ##"{"colors":{"content/text":{"light":{"hex":"#AAAAAA","alpha":2},"dark":{"hex":"#EEFFFF","alpha":1}}}}"##,
            #"{"units":{"spacing/default":{}}}"#,
            #"{"gradients":{"brand/hero":{"light":5}}}"#,
        ] {
            let changes = try JSONDecoder().decode(ThemeOverrides.self, from: Data(json.utf8))
            #expect(throws: ThemeValidationError.self) { try theme.applying(changes) }
        }
        #expect(theme.units["spacing/default"]?.modes["default"] == 12)
    }

    @Test("Alias group is checked before modifying the batch")
    func rejectGroup() throws {
        let alias = Theme.Alias<OverrideSurfaceGroup>(rawValue: "brand/accent")
        var changes = ThemeOverrides()
        #expect(throws: ThemeValidationError.self) {
            try changes.set(alias, modes: ["light": .init(hex: "#FFFFFF")])
        }
        #expect(changes == ThemeOverrides())
    }

    @Test("A same-ID event replaces a full theme only after compatible data arrives")
    func events() async throws {
        let reference = try base()
        let url = try #require(Bundle.module.url(forResource: "Modifier.theme", withExtension: "json"))
        let source = try String(contentsOf: url, encoding: .utf8)
        let data = Data(source.replacingOccurrences(of: #""default": 12"#, with: #""default": 42"#).utf8)
        let downloaded = try await Task.detached {
            try reference.decodeVariant(from: data)
        }.value
        #expect(downloaded.id == reference.id)
        #expect(downloaded != reference)
        #expect(downloaded.units["spacing/default"]?.modes["default"] == 42)
        #expect(throws: ThemeValidationError.self) {
            try downloaded.validate(against: reference, modes: .init(units: "regular"))
        }
        let drifted = source.replacingOccurrences(of: "spacing/default", with: "spacing/other")
        let incompatible = try JSONDecoder().decode(RawTheme.self, from: Data(drifted.utf8))
        do {
            try incompatible.validate(against: reference)
            Issue.record("Accepted alias drift")
        } catch {
            #expect(error.description.contains("spacing/default"))
            #expect(error.description.contains("spacing/other"))
        }
        let broken = source.replacingOccurrences(of: #""lineHeight": 20"#, with: #""lineHeight": -8"#)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(RawTheme.self, from: Data(broken.utf8)) }
    }

    @Test("Override diagnostics count extension tokens without exposing payloads")
    func overrideDiagnosticIncludesExtensionCount() {
        let event = GammaLogEvent.overridesApplied(
            themeID: "sample",
            colors: 1,
            fonts: 2,
            units: 3,
            extensions: 4
        )

        #expect(event.logLevel == .normal)
        #expect(
            event.message
                == "[override] ✓ applied | theme=sample colors=1 fonts=2 units=3 extensions=4"
        )
    }

    @Test("Override validation diagnostics identify the derived theme scope")
    func overrideValidationDiagnosticIdentifiesDerivedTheme() {
        let event = GammaLogEvent.validated(
            themeID: "sample", isOverride: true,
            colors: 1,
            fonts: 2,
            units: 3
        )

        #expect(event.logLevel == .trace)
        #expect(
            event.message
                == "[override] ✓ validated | theme=sample colors=1 fonts=2 units=3"
        )
    }
}

nonisolated private enum OverrideSurfaceGroup: ThemeTokenGroup {
    typealias Family = Theme.Colors
    static let name = "surface"
}

nonisolated private enum OverrideSpacingGroup: ThemeTokenGroup {
    typealias Family = Theme.Units
    static let name = "spacing"
}

private extension Theme.Alias where Scope == OverrideSurfaceGroup {
    static var surfaceBackground: Self { Self(rawValue: "surface/background") }
}

private extension Theme.Alias where Scope == OverrideSpacingGroup {
    static var spacingDefault: Self { Self(rawValue: "spacing/default") }
}
