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
import Gamma

nonisolated private enum SurfaceColorGroup: ThemeTokenGroup {
    typealias Family = Theme.Colors
    static let name = "surface"
}

nonisolated private enum TextFontGroup: ThemeTokenGroup {
    typealias Family = Theme.Fonts
    static let name = "text"
}

nonisolated private enum OnSurfaceColorGroup: ThemeTokenGroup {
    typealias Family = Theme.Colors
    static let name = "onSurface"
}

private typealias SurfaceColorAlias = Theme.Alias<SurfaceColorGroup>
private typealias TextFontAlias = Theme.Alias<TextFontGroup>

public extension Theme.Alias where Scope == Theme.Colors {
    static var canvas: Self {
        Self(rawValue: "canvas")
    }

    @_disfavoredOverload
    static var surfacePrimary: Self {
        Self(rawValue: "surface/primary")
    }

    @_disfavoredOverload
    static var onSurfaceLink: Self {
        Self(rawValue: "onSurface/link")
    }
}

private extension Theme.Alias where Scope == SurfaceColorGroup {
    static var surfacePrimary: Self {
        Self(rawValue: "surface/primary")
    }
}

private extension Theme.Alias where Scope == OnSurfaceColorGroup {
    static var onSurfaceLink: Self {
        Self(rawValue: "onSurface/link")
    }
}

@Suite("Public API contracts")
struct PublicAPIContractTests {
    @Test("DSText preserves an existing Text and its inline formatting")
    func composedText() throws {
        let label = Text("Hello \(Text(verbatim: "Gamma").bold())").font(.system(size: 32))
        #expect(try width(DSText(label)) == width(label))
        #expect(try width(DSText(label)) > width(Text(verbatim: "Hello Gamma")))
    }

    @Test("DSText respects the localization table, bundle and verbatim strings")
    func localizedText() throws {
        let key = "welcome"
        let translated = Bundle.module.localizedString(forKey: key, value: nil, table: "TextTests")
        #expect(translated != key)
        let localized = DSText("welcome", tableName: "TextTests", bundle: .module)
        let resource = LocalizedStringResource("welcome", table: "TextTests", bundle: .atURL(Bundle.module.bundleURL))
        #expect(try width(localized) == width(Text(verbatim: translated)))
        #expect(try width(DSText(resource)) == width(localized))
        #expect(try width(DSText(key)) == width(Text(verbatim: key)))
        #expect(try width(DSText(verbatim: "welcome")) == width(Text(verbatim: key)))
    }

    @Test("A resolved theme font overrides an inherited SwiftUI font", arguments: [DynamicTypeSize.large, .accessibility2])
    func appliesThemeFont(size: DynamicTypeSize) throws {
        let theme = try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
        var observed: Font?
        var expected: Font?
        let view = ThemeFontProbe { actual, token in
            observed = actual
            expected = token.font(for: size)
        }
        .theme(theme)
        .dynamicTypeSize(size)
        _ = try width(view)
        #expect(try #require(observed) == #require(expected))
    }

    private func width(_ view: some View) throws -> Int {
        let renderer = ImageRenderer(content: view.fixedSize())
        return try #require(renderer.cgImage).width
    }

    @Test("Unknown runtime image names return nil and allow a local fallback")
    func unknownAssetNames() {
        func fromName<Asset: RawRepresentable>(_ name: String) -> Asset? where Asset.RawValue == String {
            Asset(rawValue: name)
        }
        let name = "Actions/missing-icon"
        let icon: LocalIcon? = fromName(name)
        #expect(icon == nil)
        #expect(LocalIcon(rawValue: "") == nil)
        #expect(LocalIllustration(rawValue: name, bundle: .module) == nil)
        let fallback = LocalIcon(uncheckedName: "spark", bundle: .module)
        #expect((LocalIcon(rawValue: name, bundle: fallback.bundle) ?? fallback) == fallback)
    }

    @Test("Local asset names retain their namespace and bundle identity")
    func localAssetNames() {
        let name = "Actions/close"
        let app = LocalIcon(uncheckedName: name, bundle: .main)
        let packaged = LocalIcon(uncheckedName: name, bundle: .module)
        #expect(packaged.rawValue == name)
        #expect(packaged.bundle == .module)
        #expect(packaged.resource == .init(name: name, bundle: .module))
        #expect(app != packaged)
        #expect(Set([app, packaged]).count == 2)
    }

    @Test("An icon keeps its category when switching between local and remote sources")
    func assetOrigins() throws {
        let local = LocalIcon(uncheckedName: "spark", bundle: .module)
        let url = try #require(URL(string: "https://example.com/avatar.png"))
        let remote = RemoteIcon(url: url)
        let icons: [Icon] = [.local(local), .remote(url), .remote(remote), .remote(.init(url: url))]
        #expect(Set(icons) == [.local(local), .remote(remote)])
        for icon in icons {
            switch icon {
            case .local(let asset):
                #expect(asset.resource == local.resource)
                _ = Image(asset.resource)
            case .remote(let asset):
                #expect(asset.url == url)
            }
        }
        let illustration: Illustration = .remote(url)
        #expect(illustration == .remote(RemoteIllustration(url: url)))
    }

    @Test("Custom asset categories support both origins")
    func customAssetCategory() throws {
        enum Cover: AssetType {}
        let url = try #require(URL(string: "https://example.com/cover.jpg"))
        let cover = LocalAsset<Cover>(uncheckedName: "cover", bundle: .module)
        let covers: [Asset<Cover>] = [.local(cover), .remote(url)]
        #expect(covers.last == .remote(RemoteAsset<Cover>(url: url)))
    }

    @Test("Alias groups retain their family and raw token key")
    func aliasesRetainGroupAndFamily() {
        let color: SurfaceColorAlias = .surfacePrimary
        let font = TextFontAlias(rawValue: "text/body")
        let familyColor: Theme.Alias<Theme.Colors> = .canvas

        #expect(color.rawValue == "surface/primary")
        #expect(font.rawValue == "text/body")
        #expect(SurfaceColorAlias.AliasScope.name == "surface")
        #expect(TextFontAlias.AliasScope.name == "text")
        #expect(familyColor.rawValue == "canvas")
    }

    @Test("Grouped members compose through family aliases without weakening inference")
    func groupedMembersComposeThroughFamilyAliases() {
        let primary = foregroundToken(for: .primary)
        let secondary = foregroundToken(for: .secondary)

        #expect(primary.rawValue == "surface/primary")
        #expect(secondary.rawValue == "onSurface/link")
        #expect(inferredColorScope(.surfacePrimary) == "surface")
        #expect(inferredColorScope(.onSurfaceLink) == "onSurface")
    }

    @Test("Aliases decode from and encode to a plain token-key string")
    func aliasesAreSingleValueCodable() throws {
        let alias = try JSONDecoder().decode(
            Theme.Alias<Theme.Colors>.self,
            from: Data(#""foo/bar""#.utf8)
        )
        let encoded = try JSONEncoder().encode(alias)
        let encodedRawValue = try JSONDecoder().decode(String.self, from: encoded)

        #expect(alias.rawValue == "foo/bar")
        #expect(alias.tokenGroup == "foo")
        #expect(alias.tokenName == "bar")
        #expect(encodedRawValue == "foo/bar")
        #expect(Theme.Colors.groupName == nil)
    }

    @Test("Resolvers can customize one family while keeping the standard defaults")
    func customizeModes() {
        var modes = ThemeModes(units: "regular")
        #expect(modes.colors == .init(light: "light", dark: "dark"))
        #expect(modes.fonts == .init(primary: "default"))
        #expect(modes.units == "regular")
        #expect(modes[Theme.TestGradients.self] == nil)

        modes[Theme.TestGradients.self] = "day"
        modes.units = "compact"
        #expect(modes[Theme.TestGradients.self] == "day")
        #expect(modes.units == "compact")
    }

    @Test("Mode initializer stores built-in family selections")
    func modeInitializerStoresBuiltInFamilies() {
        let colors = ThemeColorModeSelection(light: "day", dark: "night")
        let fonts = ThemeFontModeSelection(primary: "latin", cascades: ["arabic"])
        let modes = ThemeModes(colors: colors, fonts: fonts, units: "compact")

        #expect(modes.colors == colors)
        #expect(modes.fonts == fonts)
        #expect(modes.units == "compact")
    }

}

private enum ColorVariant {
    case primary
    case secondary
}

private func foregroundToken(for variant: ColorVariant) -> Theme.Alias<Theme.Colors> {
    switch variant {
    case .primary:
        .surfacePrimary
    case .secondary:
        .onSurfaceLink
    }
}

private struct ThemeFontProbe: View {
    @ThemeReader private var theme
    let capture: (Font?, ThemeFont) -> Void

    var body: some View {
        let token = theme.font(Theme.Alias<Theme.Fonts>(rawValue: "typography/body"))
        ReadFont { capture($0, token) }
            .font(token)
            .font(Font.system(size: 8))
    }

    private struct ReadFont: View {
        @Environment(\.font) private var font
        let capture: (Font?) -> Void

        var body: some View {
            capture(font)
            return DSText("Hello")
        }
    }
}

private func inferredColorScope<Scope: ThemeAliasScope>(
    _ alias: Theme.Alias<Scope>
) -> String? where Scope.Family == Theme.Colors {
    Scope.groupName
}
