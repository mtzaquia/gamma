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

nonisolated struct ThemeFontRegistrationContext: Hashable, Sendable {
    static let ready = Self(revision: 0, isPending: false)

    let revision: Int
    let isPending: Bool
}

nonisolated extension EnvironmentValues {
    var theme: RawTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }

    var themeModeResolver: any ThemeModeResolving {
        get { self[ThemeModeResolverKey.self] }
        set { self[ThemeModeResolverKey.self] = newValue }
    }

    var themeExtensions: ThemeExtensionRegistrations {
        get { self[ThemeExtensionsKey.self] }
        set { self[ThemeExtensionsKey.self] = newValue }
    }

    var themeFontRegistration: ThemeFontRegistrationContext {
        get { self[ThemeFontRegistrationKey.self] }
        set { self[ThemeFontRegistrationKey.self] = newValue }
    }

    var themeFontLineHeight: CGFloat? {
        get { self[ThemeFontLineHeightKey.self] }
        set { self[ThemeFontLineHeightKey.self] = newValue }
    }
}

nonisolated private enum ThemeKey: EnvironmentKey {
    static let defaultValue = RawTheme.empty
}

nonisolated private enum ThemeModeResolverKey: EnvironmentKey {
    static let defaultValue: any ThemeModeResolving = DefaultThemeModeResolver()
}

nonisolated private enum ThemeExtensionsKey: EnvironmentKey {
    static let defaultValue = ThemeExtensionRegistrations.empty
}

nonisolated private enum ThemeFontRegistrationKey: EnvironmentKey {
    static let defaultValue = ThemeFontRegistrationContext.ready
}

nonisolated private enum ThemeFontLineHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}
