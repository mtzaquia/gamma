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

import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
typealias NativeFont = UIFont
#else
import AppKit
typealias NativeFont = NSFont
#endif

/// A resolved font from the active theme that scales with Dynamic Type.
///
/// `ThemeFont` carries the font name, size, line height, letter spacing, and
/// text case for a single design token. Obtain one through ``ThemeReader``:
/// `theme.font(.typographyBody)`.
nonisolated public struct ThemeFont: Hashable, Sendable {
    // nil selects the preferred body after a failed token lookup. The JSON
    // value "system" keeps the token's own size, style and spacing.
    private let fontName: String?
    private let cascadeFontNames: [String]
    private let baseFontSize: CGFloat
    private let baseLineHeight: CGFloat?
    private let baseLetterSpacing: CGFloat?
    private let textStyle: ThemeFontTextStyle

    let textCase: Text.Case?

    private func fontSize(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        scaledValue(baseFontSize, for: dynamicTypeSize)
    }

    /// Returns the line height scaled to the given Dynamic Type size.
    public func lineHeight(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        guard let baseLineHeight else { return platformFontLineHeight(for: dynamicTypeSize) }
        return scaledValue(baseLineHeight, for: dynamicTypeSize)
    }

    func lineSpacing(for dynamicTypeSize: DynamicTypeSize) -> CGFloat? {
        guard baseLineHeight != nil else { return nil }
        let candidate = lineHeight(for: dynamicTypeSize) - platformFontLineHeight(for: dynamicTypeSize)
        guard candidate >= 0 else { return nil }
        return candidate
    }

    /// Returns the kerning (letter spacing) scaled to the given Dynamic Type size.
    public func kerning(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
        guard let baseLetterSpacing else { return 0 }
        let letterSpacingPercentage = baseLetterSpacing / 100
        return fontSize(for: dynamicTypeSize) * letterSpacingPercentage
    }

    /// Returns the SwiftUI font scaled to the requested Dynamic Type size.
    public func font(for dynamicTypeSize: DynamicTypeSize) -> Font {
        resolved(for: dynamicTypeSize).swiftUI
    }

#if canImport(UIKit)
    /// Returns the native font at the requested Dynamic Type size.
    public func uiFont(for dynamicTypeSize: DynamicTypeSize) -> UIFont {
        resolved(for: dynamicTypeSize).native
    }
#else
    /// Returns the native font at the requested Dynamic Type size.
    public func nsFont(for dynamicTypeSize: DynamicTypeSize) -> NSFont {
        makeFont(for: dynamicTypeSize).font
    }
#endif

    private struct Key: Hashable, Sendable {
        let name: String?
        let cascades: [String]
        let size: CGFloat
        let style: ThemeFontTextStyle
        let category: DynamicTypeSize
    }

    private struct Resolved: Sendable {
#if canImport(UIKit)
        let native: UIFont
#else
        let lineHeight: CGFloat
#endif
        let swiftUI: Font
    }

    private static let cache = BoundedCache<Key, Resolved>(countLimit: 256)

    private func resolved(for category: DynamicTypeSize) -> Resolved {
        let key = Key(
            name: fontName, cascades: cascadeFontNames, size: baseFontSize,
            style: textStyle, category: category
        )
        if let hit = Self.cache[key] { return hit }
        let (font, complete) = makeFont(for: category)
#if canImport(UIKit)
        let value = Resolved(native: font, swiftUI: Font(font))
#else
        let value = Resolved(lineHeight: font.ascender - font.descender + font.leading, swiftUI: Font(font as CTFont))
#endif
        // Never persist a temporary replacement or an incomplete cascade.
        if complete { Self.cache[key] = value }
        return value
    }

    static func face(named name: String, size: CGFloat) -> NativeFont? {
        name == "system" ? .systemFont(ofSize: size) : NativeFont(name: name, size: size)
    }

    private func makeFont(for category: DynamicTypeSize) -> (font: NativeFont, complete: Bool) {
#if canImport(UIKit) && !os(watchOS)
        let traits = UITraitCollection(preferredContentSizeCategory: category.uiContentSizeCategory)
        if fontName == nil {
            return (UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits), true)
        }
        let size = baseFontSize
#else
        let size = fontSize(for: category)
#endif
        let primary = Self.face(named: fontName ?? "system", size: size)
        let cascades = cascadeFontNames.compactMap { Self.face(named: $0, size: size)?.fontDescriptor }
        var result = primary ?? NativeFont.systemFont(ofSize: size)
        if !cascades.isEmpty {
            let descriptor = result.fontDescriptor.addingAttributes([.cascadeList: cascades])
#if canImport(UIKit)
            result = UIFont(descriptor: descriptor, size: size)
#else
            guard let combined = NSFont(descriptor: descriptor, size: size) else { return (result, false) }
            result = combined
#endif
        }
#if canImport(UIKit) && !os(watchOS)
        result = UIFontMetrics(forTextStyle: textStyle.uiTextStyle)
            .scaledFont(for: result, compatibleWith: traits)
#endif
        return (result, primary != nil && cascades.count == cascadeFontNames.count)
    }

    /// Returns an `AttributeContainer` with the font, kerning, and line height applied for the given Dynamic Type size.
    public func attributes(for dynamicTypeSize: DynamicTypeSize) -> AttributeContainer {
        var container = AttributeContainer()
        container.font = font(for: dynamicTypeSize)
        container.kern = kerning(for: dynamicTypeSize)
        if #available(iOS 26, macOS 26, *) {
            container.lineHeight = .exact(points: lineHeight(for: dynamicTypeSize))
        }
        return container
    }

    init(
        fontName: String?,
        cascadeFontNames: [String],
        fontSize: CGFloat,
        lineHeight: CGFloat?,
        letterSpacing: CGFloat?,
        textCase: Text.Case?,
        textStyle: ThemeFontTextStyle
    ) {
        self.fontName = fontName
        self.cascadeFontNames = cascadeFontNames
        self.baseFontSize = fontSize
        self.baseLineHeight = lineHeight
        self.baseLetterSpacing = letterSpacing
        self.textCase = textCase
        self.textStyle = textStyle
    }

#if canImport(AppKit)
    private static let bodySize = NSFont.preferredFont(forTextStyle: .body, options: [:]).pointSize
#else
    private static let bodySize: CGFloat = 17
#endif
    static let fallback = ThemeFont(
        fontName: nil, cascadeFontNames: [], fontSize: bodySize,
        lineHeight: nil, letterSpacing: nil, textCase: nil, textStyle: .body
    )

    private func scaledValue(
        _ value: CGFloat,
        for dynamicTypeSize: DynamicTypeSize
    ) -> CGFloat {
#if os(watchOS)
        let style = Font.system(textStyle.swiftUITextStyle)
        var environment = EnvironmentValues()
        environment.dynamicTypeSize = .large
        let base = style.resolve(in: environment.fontResolutionContext).pointSize
        environment.dynamicTypeSize = dynamicTypeSize
        return value * style.resolve(in: environment.fontResolutionContext).pointSize / base
#elseif canImport(UIKit)
        let traits = UITraitCollection(
            preferredContentSizeCategory: dynamicTypeSize.uiContentSizeCategory
        )
        return UIFontMetrics(forTextStyle: textStyle.uiTextStyle)
            .scaledValue(for: value, compatibleWith: traits)
#elseif canImport(AppKit)
        value * dynamicTypeSize.gammaScaleFactor
#endif
    }

    private func platformFontLineHeight(for dynamicTypeSize: DynamicTypeSize) -> CGFloat {
#if canImport(UIKit)
        uiFont(for: dynamicTypeSize).lineHeight
#elseif canImport(AppKit)
        resolved(for: dynamicTypeSize).lineHeight
#endif
    }
}

#if canImport(UIKit) && !os(watchOS)
nonisolated private extension DynamicTypeSize {
    var uiContentSizeCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

nonisolated private extension ThemeFontTextStyle {
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title1: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption1: .caption1
        case .caption2: .caption2
        }
    }
}
#elseif canImport(AppKit)
nonisolated private extension DynamicTypeSize {
    var gammaScaleFactor: CGFloat {
        switch self {
        case .xSmall: 14 / 17
        case .small: 15 / 17
        case .medium: 16 / 17
        case .large: 1
        case .xLarge: 19 / 17
        case .xxLarge: 21 / 17
        case .xxxLarge: 23 / 17
        case .accessibility1: 28 / 17
        case .accessibility2: 33 / 17
        case .accessibility3: 40 / 17
        case .accessibility4: 47 / 17
        case .accessibility5: 53 / 17
        @unknown default: 1
        }
    }
}
#endif

#if os(watchOS)
nonisolated private extension ThemeFontTextStyle {
    var swiftUITextStyle: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title1: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption1: .caption
        case .caption2: .caption2
        }
    }
}
#endif
