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

import SwiftUI

public extension View {
    /// Applies a theme font, setting the font face, line spacing, kerning, and text case.
    func font(_ themeFont: ThemeFont?) -> some View {
        modifier(ThemeFontModifier(themeFont: themeFont))
    }
}

private struct ThemeFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.themeFontsPending) private var pending

    let themeFont: ThemeFont?

    func body(content: Content) -> some View {
        // A stored ThemeFont also needs to refresh when its face becomes available.
        let _ = pending
        content
            .font(themeFont?.font(for: dynamicTypeSize))
            .lineSpacing(themeFont?.lineSpacing(for: dynamicTypeSize) ?? .zero)
            .kerning(themeFont?.kerning(for: dynamicTypeSize) ?? 0)
            .textCase(themeFont?.textCase)
            .environment(\.themeFontLineHeight, themeFont?.lineHeight(for: dynamicTypeSize))
    }
}
