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

import GammaSchema
import SwiftUI

/// A property wrapper that resolves the active theme's tokens for the current SwiftUI environment.
///
/// ```swift
/// @ThemeReader private var theme
/// // theme.color(.textPrimary)
/// // theme.font(.typographyBody)
/// ```
@propertyWrapper
nonisolated public struct ThemeReader: DynamicProperty {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.theme) private var theme
    @Environment(\.themeModeResolver) private var modeResolver
    @Environment(\.themeFontsPending) private var fontsPending

    /// The snapshot for the current SwiftUI update.
    public private(set) var wrappedValue: ThemeProxy = .empty

    /// Creates a reader that SwiftUI populates before evaluating the view body.
    public init() {}

    /// Selects modes once for all token reads in the upcoming body evaluation.
    public mutating func update() {
        let context = ThemeModeContext(
            colorScheme: colorScheme,
            layoutDirection: layoutDirection,
            horizontalSizeClass: horizontalSizeClass
        )
        let modes = modeResolver.modes(for: context)
        ThemeDiagnostics.validate(theme, modes: modes, validatesFontAvailability: !fontsPending)
        wrappedValue = ThemeProxy(theme: theme, modes: modes, colorScheme: colorScheme)
    }
}
