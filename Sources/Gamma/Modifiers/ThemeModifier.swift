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

public extension View {
    /// Installs a bundled theme on the first render and registers supplied fonts asynchronously.
    ///
    /// The first load decodes the resource synchronously. Subsequent installations
    /// reuse its identity. An unreadable resource triggers a precondition failure.
    /// Use ``ThemeResource/load(from:)`` when the app needs to handle loading errors.
    ///
    /// - Parameters:
    ///   - resource: The generated theme resource.
    ///   - bundle: The bundle containing the resource.
    ///   - modeResolver: Selects token modes for each reader's environment.
    ///   - extensions: Custom families to validate during installation.
    ///   - fontURLs: Local font files to keep in place for the lifetime of the process.
    func theme<Resolver: ThemeModeResolving>(
        _ resource: ThemeResource,
        bundle: Bundle = .main,
        modeResolver: Resolver = DefaultThemeModeResolver(),
        extensions: [any ThemeExtension.Type] = [],
        fontURLs: [URL] = []
    ) -> some View {
        theme(
            ThemeResourceCache.load(resource, from: bundle),
            modeResolver: modeResolver,
            extensions: extensions,
            fontURLs: fontURLs
        )
    }

    /// Installs a decoded theme immediately, including its default text styles.
    ///
    /// Colors and layout tokens apply on the first render. Text uses a system
    /// face at the token's size while a named font is unavailable. Registration
    /// refreshes text in place and preserves descendant view state.
    ///
    /// - Parameters:
    ///   - theme: The complete theme to activate.
    ///   - modeResolver: Selects token modes for each reader's environment.
    ///   - extensions: Custom families to validate during installation.
    ///   - fontURLs: Local font files to keep in place for the lifetime of the process.
    func theme<Resolver: ThemeModeResolving>(
        _ theme: RawTheme,
        modeResolver: Resolver = DefaultThemeModeResolver(),
        extensions: [any ThemeExtension.Type] = [],
        fontURLs: [URL] = []
    ) -> some View {
        modifier(ThemeModifier(defaults: theme.defaults))
            .environment(\.theme, theme)
            .environment(\.themeModeResolver, modeResolver)
            .environment(\.themeExtensions, ThemeExtensionRegistrations(extensions))
            .modifier(FontRegistration(urls: fontURLs))
    }
}

private struct FontRegistration: ViewModifier {
    @State private var completed: [URL] = []
    let urls: [URL]

    func body(content: Content) -> some View {
        content
            .environment(\.themeFontsPending, !urls.isEmpty && urls != completed)
            .task(id: urls) {
                guard !urls.isEmpty, urls != completed else { return }
                await Registrar.registerFonts(at: urls)
                guard !Task.isCancelled else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { completed = urls }
            }
    }
}

private struct ThemeModifier: ViewModifier {
    @ThemeReader private var theme

    let fontAlias: Theme.Alias<Theme.Fonts>
    let primaryTextColorAlias: Theme.Alias<Theme.Colors>
    let secondaryTextColorAlias: Theme.Alias<Theme.Colors>?

    func body(content: Content) -> some View {
        let themeFont = theme.font(fontAlias)
        let secondaryTextStyle = secondaryTextColorAlias.map {
            AnyShapeStyle(theme.color($0))
        } ?? AnyShapeStyle(.secondary)

        content
            .foregroundStyle(
                theme.color(primaryTextColorAlias),
                secondaryTextStyle
            )
            .font(themeFont)
    }

    init(defaults: RawDefaults) {
        fontAlias = Theme.Alias(rawValue: defaults.font)
        primaryTextColorAlias = Theme.Alias(rawValue: defaults.primaryTextColor)
        secondaryTextColorAlias = defaults.secondaryTextColor.map(Theme.Alias.init(rawValue:))
    }
}
