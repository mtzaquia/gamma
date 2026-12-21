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
@testable import GammaCodegenCore

@Suite("Gamma code generator")
struct CodeGeneratorTests {
    @Test("Generates valid identifiers and escaped string literals")
    func identifiersAndStringLiterals() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            try writeTheme(
                colors: ["1x-foo", "icon@2x", "class", "get", "quote\"and\\slash"],
                to: input
            )

            let source = try GammaCodeGenerator.generate(
                inputURL: input,
                template: .tokens
            ).source

            #expect(source.contains("static var test1xFoo"))
            #expect(source.contains("static var testIcon2x"))
            #expect(source.contains("static var testClass"))
            #expect(source.contains("static var testGet"))
            #expect(source.contains(#"Self(rawValue: "test/quote\"and\\slash")"#))
        }
    }

    @Test("Group documentation keeps newline and control characters inside comments")
    func groupCommentsAreSanitized() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let group = "test\nBAD SWIFT\r\nend\u{0}"
            try write(validThemeDocument(units: ["\(group)/small": token(group: group)]), to: input)
            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source
            #expect(source.contains("/// An alias for a token in the test\n    /// BAD SWIFT\n    /// end\\u{0} group."))
            #expect(!source.contains("\nBAD SWIFT"))
            #expect(!source.contains("\u{0}"))
        }
    }

    @Test("Fails when distinct tokens generate the same Swift name")
    func identifierCollision() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            try writeTheme(colors: ["foo-bar", "foo_bar"], to: input)

            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
            }
        }
    }

    @Test("Asset namespaces qualify runtime names and Swift members independently of category folders")
    func namespacedAssets() throws {
        try withTemporaryDirectory { directory in
            let catalogue = directory.appendingPathComponent("Assets.xcassets")
            for path in ["Actions/close", "Navigation/close", "Actions/Illustrations/Empty/close", "!Hidden/close"] {
                try FileManager.default.createDirectory(
                    at: catalogue.appendingPathComponent("\(path).imageset"), withIntermediateDirectories: true
                )
            }
            for group in ["Actions", "Navigation", "Actions/Illustrations/Empty"] {
                try write(
                    ["properties": ["provides-namespace": true]],
                    to: catalogue.appendingPathComponent("\(group)/Contents.json")
                )
            }
            let source = try GammaCodeGenerator.generate(inputURL: catalogue, template: .assets).source
            #expect(source.contains("import DeveloperToolsSupport"))
            #expect(source.contains("public extension LocalAsset where Kind == IconAsset"))
            #expect(source.contains("static let actionsClose = Self(resource: .init(name: \"Actions/close\""))
            #expect(source.contains("static let navigationClose"))
            #expect(source.contains("public extension LocalAsset where Kind == IllustrationAsset"))
            #expect(source.contains("static let actionsEmptyClose = Self(resource: .init(name: \"Actions/Empty/close\""))
            #expect(!source.contains("static let close "))
        }
    }

    @Test("Icons and illustrations cannot claim the same unqualified resource")
    func sharedAssetNames() throws {
        try withTemporaryDirectory { directory in
            let catalogue = directory.appendingPathComponent("Assets.xcassets")
            for path in ["Icons/star.imageset", "Illustrations/star.imageset"] {
                try FileManager.default.createDirectory(
                    at: catalogue.appendingPathComponent(path), withIntermediateDirectories: true
                )
            }
            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: catalogue, template: .assets)
            }
        }
    }

    @Test("Legacy JSON asset names are ignored for tokens and cannot generate bundled assets")
    func assetsRequireCatalogues() throws {
        try withTemporaryDirectory { directory in
            let file = directory.appendingPathComponent("Brand.theme.json")
            try write(validThemeDocument(extensions: [
                "assets": ["close": [:]], "illustrations": ["empty-state": [:]],
            ]), to: file)
            let source = try GammaCodeGenerator.generate(inputURL: file, template: .tokens).source
            #expect(!source.contains("close"))
            #expect(!source.contains("emptyState"))
            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: file, template: .assets)
            }
            let catalogue = directory.appendingPathComponent("Icons.xcassets")
            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURLs: [catalogue, file], template: .assets)
            }
            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: catalogue, template: .tokens)
            }
        }
    }

    @Test("Duplicate asset basenames fail with every conflicting path")
    func duplicateAssetsFail() throws {
        try withTemporaryDirectory { directory in
            let catalogue = directory.appendingPathComponent("Assets.xcassets", isDirectory: true)
            let first = catalogue.appendingPathComponent("Actions/close.imageset", isDirectory: true)
            let second = catalogue.appendingPathComponent("Navigation/close.imageset", isDirectory: true)
            let third = catalogue.appendingPathComponent("Toolbar/close.imageset", isDirectory: true)
            try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: third, withIntermediateDirectories: true)

            do {
                _ = try GammaCodeGenerator.generate(
                    inputURL: catalogue,
                    template: .assets
                )
                Issue.record("Expected duplicate basenames to fail generation")
            } catch {
                let message = error.localizedDescription
                #expect(message.contains("Duplicate asset basename \"close\""))
                #expect(message.contains(first.path))
                #expect(message.contains(second.path))
                #expect(message.contains(third.path))
            }
        }
    }

    @Test("Asset identifier collisions fail after catalogue discovery")
    func assetIdentifierCollision() throws {
        try withTemporaryDirectory { directory in
            let catalogue = directory.appendingPathComponent("Assets.xcassets", isDirectory: true)
            try FileManager.default.createDirectory(
                at: catalogue.appendingPathComponent("foo-bar.imageset", isDirectory: true),
                withIntermediateDirectories: true
            )
            try FileManager.default.createDirectory(
                at: catalogue.appendingPathComponent("foo_bar.imageset", isDirectory: true),
                withIntermediateDirectories: true
            )

            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: catalogue, template: .assets)
            }
        }
    }

    @Test("Unit groups and aliases are deterministic")
    func unitGenerationIsDeterministic() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(
                units: [
                    "spacing/large": token(group: "spacing"),
                    "spacing/small": token(group: "spacing"),
                    "radius/card": token(group: "radius"),
                ]
            )
            try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: input)

            let first = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source
            let second = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(first == second)
            #expect(first.contains("Scope == Theme.Units"))
            #expect(first.contains("@_disfavoredOverload"))
            #expect(first.contains("typealias SpacingAlias = Theme.Alias<SpacingGroup>"))
            #expect(first.contains("static var spacingSmall"))
            #expect(first.contains("typealias RadiusAlias = Theme.Alias<RadiusGroup>"))
        }
    }

    @Test("Unit group type names remain valid when the group is a keyword")
    func keywordUnitGroup() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(
                units: ["self/default": token(group: "self")]
            )
            try JSONSerialization.data(withJSONObject: document).write(to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.contains("nonisolated enum SelfGroup: ThemeTokenGroup"))
            #expect(source.contains("typealias SelfAlias = Theme.Alias<SelfGroup>"))
            #expect(source.contains("Scope == Theme.Units.SelfGroup"))
        }
    }

    @Test("Generation accepts empty token groups")
    func emptyTokenGroups() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            var document = validThemeDocument(
                units: ["unit": token(group: "")],
                colorGroup: "",
                fontGroup: ""
            )
            var defaults = document["defaults"] as! [String: String]
            defaults["font"] = "body"
            document["defaults"] = defaults
            var fonts = document["fonts"] as! [String: Any]
            fonts["body"] = fonts.removeValue(forKey: "default")
            document["fonts"] = fonts
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(!source.contains("UngroupedAlias"))
            #expect(!source.contains("UngroupedGroup"))
            #expect(source.contains("Scope == Theme.Colors"))
            #expect(source.contains("Scope == Theme.Fonts"))
            #expect(source.contains("Scope == Theme.Units"))
            #expect(source.contains(#"static var body: Self { Self(rawValue: "body") }"#))
            #expect(source.contains(#"static var unit: Self { Self(rawValue: "unit") }"#))
            #expect(!source.contains("@_disfavoredOverload"))
        }
    }

    @Test("Grouped aliases generate composable family and restricted group members")
    func groupedAliasesGenerateFamilyAndGroupMembers() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(colors: [
                "core/black": colorToken(group: "core"),
                "onSurface/link": colorToken(group: "onSurface"),
            ])
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.contains("Scope == Theme.Colors"))
            #expect(source.contains("Scope == Theme.Colors.CoreGroup"))
            #expect(source.contains("Scope == Theme.Colors.OnSurfaceGroup"))
            #expect(source.components(separatedBy: "static var coreBlack").count - 1 == 2)
            #expect(source.components(separatedBy: "static var onSurfaceLink").count - 1 == 2)
            #expect(source.contains(
                "@_disfavoredOverload\n    nonisolated static var coreBlack: Self"
            ))
            #expect(source.contains(
                "@_disfavoredOverload\n    nonisolated static var onSurfaceLink: Self"
            ))
        }
    }

    @Test("Full-key accessor collisions fail across groups in one family")
    func fullKeyAccessorCollisionsAcrossGroups() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(units: [
                "a-b/c": token(group: "a-b"),
                "a/b-c": token(group: "a"),
            ])
            try write(document, to: input)

            #expect(throws: CodeGenerationError.self) {
                try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
            }
        }
    }

    @Test("Empty and named groups have distinct scopes")
    func emptyAndNamedGroups() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(units: [
                "empty": token(group: ""),
                "general/named": token(group: "general"),
            ])
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.contains("Scope == Theme.Units"))
            #expect(source.contains("typealias GeneralAlias = Theme.Alias<GeneralGroup>"))
            #expect(source.contains("Scope == Theme.Units.GeneralGroup"))
            #expect(!source.contains("Ungrouped"))
        }
    }

    @Test("Custom token families generate markers, aliases, and accessors")
    func customTokenFamilyGeneration() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(extensions: [
                "gradients": [
                    "brand/hero": token(group: "brand"),
                    "brand/something": token(group: "brand"),
                ],
            ])
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.contains("nonisolated enum Gradients: ThemeExtension"))
            #expect(source.contains(#"nonisolated public static let key = "gradients""#))
            #expect(source.contains("nonisolated enum BrandGroup: ThemeTokenGroup"))
            #expect(source.contains("typealias BrandAlias = Theme.Alias<BrandGroup>"))
            #expect(source.contains("Scope == Theme.Gradients"))
            #expect(source.contains("Scope == Theme.Gradients.BrandGroup"))
            #expect(source.contains(#"nonisolated static var brandHero: Self { Self(rawValue: "brand/hero") }"#))
            #expect(source.contains(#"static var brandSomething: Self { Self(rawValue: "brand/something") }"#))
        }
    }

    @Test("Full-key accessor names may repeat across custom token families")
    func customAccessorNamesAreScopedByFamily() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(extensions: [
                "gradients": ["brand/shared": token(group: "brand")],
                "shadows": ["brand/shared": token(group: "brand")],
            ])
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.components(separatedBy: "static var brandShared").count - 1 == 4)
            #expect(source.contains("Scope == Theme.Gradients.BrandGroup"))
            #expect(source.contains("Scope == Theme.Shadows.BrandGroup"))
        }
    }

    @Test("Group names may repeat across token families")
    func groupNamesAreScopedByFamily() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(
                units: ["gradients/default": token(group: "gradients")],
                extensions: ["gradients": ["brand/hero": token(group: "brand")]]
            )
            try write(document, to: input)

            let source = try GammaCodeGenerator.generate(inputURL: input, template: .tokens).source

            #expect(source.contains("Theme.Units.GradientsAlias"))
            #expect(source.contains("Theme.Gradients.BrandAlias"))
        }
    }

    @Test("Custom family markers cannot collide with built-in families")
    func customFamilyMarkerCollision() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(extensions: [
                "Colors": ["brand/hero": token(group: "brand")],
            ])
            try write(document, to: input)

            do {
                _ = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
                Issue.record("Expected built-in Theme type collision to fail generation")
            } catch {
                #expect(error.localizedDescription.contains("Colors"))
                #expect(error.localizedDescription.contains("built-in Theme.Colors"))
                #expect(error.localizedDescription.contains("extension family"))
            }
        }
    }

    @Test("Malformed custom token metadata fails generation")
    func malformedCustomTokenFailsGeneration() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("theme.json")
            let document = validThemeDocument(extensions: [
                "gradients": [
                    "brand/hero": [
                        "name": "",
                        "group": "brand",
                        "modes": ["light": [:]],
                    ],
                ],
            ])
            try write(document, to: input)

            do {
                _ = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
                Issue.record("Expected custom token validation to fail generation")
            } catch {
                #expect(error.localizedDescription.contains(input.path))
                #expect(error.localizedDescription.contains("gradients.brand/hero.name"))
            }
        }
    }

    @Test("Custom descriptions follow the shared theme metadata rules")
    func customDescriptions() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("Theme.theme.json")
            var hero = token(group: "brand")
            for description in [NSNull(), "Hero documentation", 42] as [Any] {
                hero["description"] = description
                try write(validThemeDocument(extensions: ["gradients": ["brand/hero": hero]]), to: input)
                do {
                    let output = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
                    #expect(!(description is Int))
                    if let text = description as? String { #expect(output.source.contains(text)) }
                } catch {
                    #expect(description is Int)
                    #expect(error.localizedDescription.contains("gradients.brand/hero.description"))
                }
            }
        }
    }

    @Test("Generation rejects a malformed theme through the shared schema")
    func malformedThemeFailsGeneration() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("Broken.theme.json")
            var document = validThemeDocument()
            var colors = document["colors"] as! [String: Any]
            var color = colors["test/default"] as! [String: Any]
            var modes = color["modes"] as! [String: Any]
            modes["light"] = ["hex": "broken", "alpha": 1]
            color["modes"] = modes
            colors["test/default"] = color
            document["colors"] = colors
            try write(document, to: input)

            do {
                _ = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
                Issue.record("Expected schema validation to fail generation")
            } catch {
                #expect(error.localizedDescription.contains(input.path))
                #expect(error.localizedDescription.contains("colors.test/default.modes.light.hex"))
            }
        }
    }

    @Test("Only copied resource roots become part of the generated bundle path")
    func nestedThemeReferences() throws {
        try withTemporaryDirectory { directory in
            let root = directory.appendingPathComponent("Themes")
            let folder = root.appendingPathComponent("Variant")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let input = folder.appendingPathComponent("Brand.theme.json")
            try write(validThemeDocument(), to: input)
            let flat = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
            let copied = try GammaCodeGenerator.generate(inputURLs: [input], template: .tokens, bundleRoots: [root])
            #expect(flat.source.contains(#"Self(fileName: "Brand.theme.json", bundle: GammaThemeBundle.bundle)"#))
            #expect(copied.source.contains(#"Self(fileName: "Themes/Variant/Brand.theme.json", bundle: GammaThemeBundle.bundle)"#))
            #expect(!copied.source.contains(directory.path))
        }
    }

    @Test("An absent custom family reports its missing aliases in a second variant")
    func removedCustomFamily() throws {
        try withTemporaryDirectory { directory in
            let first = directory.appendingPathComponent("Day.theme.json")
            let second = directory.appendingPathComponent("Night.theme.json")
            try write(validThemeDocument(
                extensions: ["gradients": ["brand/hero": token(group: "brand")]]
            ), to: first)
            try write(validThemeDocument(), to: second)
            do {
                _ = try GammaCodeGenerator.generate(inputURLs: [first, second], template: .tokens)
                Issue.record("Expected a missing family diagnostic")
            } catch {
                #expect(error.localizedDescription.contains("gradients"))
                #expect(error.localizedDescription.contains("brand/hero"))
            }
        }
    }

    @Test("Multiple theme variants generate one shared alias surface")
    func matchingThemeVariantsGenerateTogether() throws {
        try withTemporaryDirectory { directory in
            let first = directory.appendingPathComponent("Day.theme.json")
            let second = directory.appendingPathComponent("Night.theme.json")
            try write(validThemeDocument(id: "day"), to: first)
            try write(validThemeDocument(id: "night"), to: second)

            let output = try GammaCodeGenerator.generate(
                inputURLs: [second, first],
                template: .tokens
            )

            #expect(output.source.components(separatedBy: #"Self(rawValue: "test/default")"#).count - 1 == 2)
            #expect(output.source.contains("nonisolated static let day = Self(fileName: \"Day.theme.json\", bundle: GammaThemeBundle.bundle)"))
            #expect(output.source.contains("nonisolated static let night = Self(fileName: \"Night.theme.json\", bundle: GammaThemeBundle.bundle)"))
        }
    }

    @Test("Every variant must expose the same full keys in each family")
    func allVariantsMustMatch() throws {
        try withTemporaryDirectory { directory in
            let inputs = ["A", "B", "C"].map { directory.appendingPathComponent("\($0).theme.json") }
            try write(validThemeDocument(), to: inputs[0])
            try write(validThemeDocument(fontGroup: "display"), to: inputs[1])
            try write(validThemeDocument(
                units: ["radius/default": token(group: "radius")],
                extensions: ["gradients": ["brand/hero": token(group: "brand")]]
            ), to: inputs[2])

            do {
                _ = try GammaCodeGenerator.generate(inputURLs: inputs.reversed(), template: .tokens)
                Issue.record("Expected mismatches in both variants")
            } catch {
                let message = error.localizedDescription
                for input in inputs { #expect(message.contains(input.path)) }
                for alias in ["typography/default", "display/default", "spacing/default", "radius/default", "brand/hero"] {
                    #expect(message.contains(alias))
                }
            }
        }
    }

    @Test("Nested resources with the same Swift name are ambiguous")
    func collidingThemeResources() throws {
        try withTemporaryDirectory { directory in
            let inputs = try ["Day", "Night"].map { name in
                let folder = directory.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let input = folder.appendingPathComponent("Brand.theme.json")
                try write(validThemeDocument(id: name), to: input)
                return input
            }
            #expect(throws: CodeGenerationError.identifierCollision(
                scope: "theme resources", generated: "brand", sources: inputs.map(\.path)
            )) {
                try GammaCodeGenerator.generate(inputURLs: inputs, template: .tokens, bundleRoots: [directory])
            }
        }
    }

    @Test("Multiple theme variants fail with both paths when aliases drift")
    func driftingThemeVariantsFailTogether() throws {
        try withTemporaryDirectory { directory in
            let first = directory.appendingPathComponent("BrandA.theme.json")
            let second = directory.appendingPathComponent("BrandB.theme.json")
            try write(validThemeDocument(id: "brand-a"), to: first)
            var drifted = validThemeDocument(id: "brand-b")
            var colors = drifted["colors"] as! [String: Any]
            colors["test/brand-only"] = colorToken()
            drifted["colors"] = colors
            try write(drifted, to: second)

            do {
                _ = try GammaCodeGenerator.generate(
                    inputURLs: [first, second],
                    template: .tokens
                )
                Issue.record("Expected alias contract drift to fail generation")
            } catch {
                #expect(error.localizedDescription.contains(first.path))
                #expect(error.localizedDescription.contains(second.path))
                #expect(error.localizedDescription.contains("test/brand-only"))
            }
        }
    }

    @Test("Token key prefix must match its group exactly")
    func tokenKeyPrefixMatchesGroup() throws {
        try withTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("Brand.theme.json")
            var document = validThemeDocument()
            var colors = document["colors"] as! [String: Any]
            var color = colors["test/default"] as! [String: Any]
            color["group"] = "surface"
            colors["test/default"] = color
            document["colors"] = colors
            try write(document, to: input)

            do {
                _ = try GammaCodeGenerator.generate(inputURL: input, template: .tokens)
                Issue.record("Expected mismatched token group to fail generation")
            } catch {
                #expect(error.localizedDescription.contains(input.path))
                #expect(error.localizedDescription.contains("test/default.group"))
                #expect(error.localizedDescription.contains(#"expected token key "surface"/<name>"#))
            }
        }
    }

    @Test("Multiple theme variants fail when custom extension aliases drift")
    func driftingCustomExtensionsFailTogether() throws {
        try withTemporaryDirectory { directory in
            let first = directory.appendingPathComponent("Day.theme.json")
            let second = directory.appendingPathComponent("Night.theme.json")
            try write(validThemeDocument(
                id: "day",
                extensions: ["gradients": ["brand/hero": token(group: "brand")]]
            ), to: first)
            try write(validThemeDocument(
                id: "night",
                extensions: ["gradients": [
                    "brand/hero": token(group: "brand"),
                    "brand/night-only": token(group: "brand"),
                ]]
            ), to: second)

            do {
                _ = try GammaCodeGenerator.generate(
                    inputURLs: [first, second],
                    template: .tokens
                )
                Issue.record("Expected custom extension contract drift to fail generation")
            } catch {
                #expect(error.localizedDescription.contains(first.path))
                #expect(error.localizedDescription.contains(second.path))
                #expect(error.localizedDescription.contains("brand/night-only"))
                #expect(error.localizedDescription.contains("gradients"))
            }
        }
    }

    @Test("CLI accepts repeated inputs and expands both templates")
    func commandOptionsSupportThemeFamilies() throws {
        let options = try CodeGenerationCommandOptions(arguments: [
            "--input", "BrandA.theme.json",
            "--input", "BrandB.theme.json",
            "-i", "Images.xcassets",
            "--output", "Generated",
            "--template", "both",
        ])

        #expect(options.inputURLs.map(\.lastPathComponent) == [
            "BrandA.theme.json",
            "BrandB.theme.json",
            "Images.xcassets",
        ])
        #expect(options.templates == [.tokens, .assets])
        #expect(try options.outputURL(for: .tokens).lastPathComponent == "Theme+Tokens.generated.swift")
        #expect(try options.outputURL(for: .assets).lastPathComponent == "Theme+Assets.generated.swift")
    }

    @Test("CLI requires one exact template name", arguments: [
        "react", "", " ", ",", "tokens,", ",assets", "tokens,assets", "tokens,tokens", " both",
    ])
    func invalidTemplates(_ name: String) {
        #expect(throws: CodeGenerationCLIError.self) {
            try CodeGenerationCommandOptions(arguments: ["-i", "App.theme.json", "-o", "Gen", "-t", name])
        }
    }

    @Test("CLI rejects missing values and conflicting output and template flags", arguments: [
        [], ["-i", "App.json"], ["-o", "Gen"], ["-i", "App.json", "--output-file", "--template"],
        ["-i", "App.json", "-o", "Gen", "--input", "--help"], ["--input", "", "-o", "Gen"],
        ["-i", "App.json", "-o", "Gen", "--bundle-root", "-t"], ["-i", "App.json", "-o", "Gen", "-t"],
        ["-i", "App.json", "-o", "Gen", "--output", "More"],
        ["-i", "App.json", "-o", "Gen", "--output-file", "File.swift"],
        ["-i", "App.json", "-o", "Gen", "-t", "tokens", "--template", "assets"],
        ["-i", "App.json", "--output-file", "File.swift", "--template", "both"],
    ])
    func invalidOptions(_ arguments: [String]) {
        #expect(throws: CodeGenerationCLIError.self) {
            try CodeGenerationCommandOptions(arguments: arguments)
        }
    }

    @Test("CLI protects inputs by path and file identity, including nested catalogue output")
    func protectedOutputs() throws {
        try withTemporaryDirectory { directory in
            let theme = directory.appendingPathComponent("Base.theme.json")
            let hardLink = directory.appendingPathComponent("same-file.swift")
            let symlink = directory.appendingPathComponent("linked.swift")
            let catalogue = directory.appendingPathComponent("Icons.xcassets")
            let folderLink = directory.appendingPathComponent("linked-folder")
            let manager = FileManager.default
            try write(validThemeDocument(), to: theme)
            try manager.linkItem(at: theme, to: hardLink)
            try manager.createSymbolicLink(at: symlink, withDestinationURL: theme)
            try manager.createDirectory(at: catalogue, withIntermediateDirectories: true)
            try manager.createSymbolicLink(at: folderLink, withDestinationURL: catalogue)
            let inputs = ["-i", theme.path, "-i", catalogue.path]
            for path in [
                theme.path, directory.path + "/unused/../Base.theme.json", hardLink.path, symlink.path,
                catalogue.path + "/Contents.json", folderLink.path + "/New/Output.swift",
            ] {
                let options = try CodeGenerationCommandOptions(arguments: inputs + ["--output-file", path])
                #expect(throws: CodeGenerationCLIError.self) { try options.outputURL(for: .tokens) }
            }
            let inside = try CodeGenerationCommandOptions(arguments: inputs + ["-o", folderLink.path])
            #expect(throws: CodeGenerationCLIError.self) { try inside.outputURL(for: .tokens) }
            let sibling = directory.appendingPathComponent("Icons.xcassets.generated.swift")
            let safe = try CodeGenerationCommandOptions(arguments: inputs + ["--output-file", sibling.path])
            #expect(try safe.outputURL(for: .tokens).path == sibling.path)
        }
    }

    private func writeTheme(colors: [String], to url: URL) throws {
        let colorTokens = Dictionary(uniqueKeysWithValues: colors.map {
            ("test/\($0)", colorToken())
        })
        let document = validThemeDocument(colors: colorTokens)
        try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: url)
    }

    private func validThemeDocument(
        id: String = "codegen-test",
        colors: [String: Any] = [:],
        units: [String: Any]? = nil,
        extensions: [String: Any] = [:],
        colorGroup: String = "test",
        fontGroup: String = "typography"
    ) -> [String: Any] {
        var colors = colors
        let colorDefault = colorGroup.isEmpty ? "default" : "\(colorGroup)/default"
        let fontDefault = fontGroup.isEmpty ? "default" : "\(fontGroup)/default"
        colors[colorDefault] = colorToken(group: colorGroup)
        let units = units ?? ["spacing/default": token(group: "spacing")]
        var document: [String: Any] = [
            "id": id,
            "defaults": [
                "font": fontDefault,
                "primaryTextColor": colorDefault,
            ],
            "colors": colors,
            "fonts": [fontDefault: fontToken(group: fontGroup)],
            "units": units,
        ]
        for (key, value) in extensions {
            document[key] = value
        }
        return document
    }

    private func colorToken(group: String = "test") -> [String: Any] {
        token(
            group: group,
            modes: [
                "light": ["hex": "#000000", "alpha": 1],
                "dark": ["hex": "#FFFFFF", "alpha": 1],
            ]
        )
    }

    private func fontToken(group: String = "typography") -> [String: Any] {
        token(
            group: group,
            modes: [
                "default": [
                    "fontSize": 16,
                    "fontName": "Helvetica",
                    "lineHeight": 20,
                    "letterSpacing": 0,
                    "textCase": "ORIGINAL",
                ],
            ]
        )
    }

    private func token(group: String, modes: [String: Any] = ["default": 8]) -> [String: Any] {
        [
            "name": "Token",
            "group": group,
            "description": "Generated\ndocumentation",
            "modes": modes,
        ]
    }

    private func write(_ document: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: url)
    }

    private func withTemporaryDirectory<Result>(
        _ body: (URL) throws -> Result
    ) throws -> Result {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gamma-codegen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try body(directory)
    }
}
