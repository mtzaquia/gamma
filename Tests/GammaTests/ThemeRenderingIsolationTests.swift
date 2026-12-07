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
@testable import Gamma

@Suite("Theme rendering isolation")
struct ThemeRenderingIsolationTests {
    @Test("SwiftUI can use both DynamicProperty conformances from a nonisolated context")
    nonisolated func dynamicPropertyConformancesAreNonisolated() {
        requireNonisolatedDynamicProperty(ThemeProxy.self)
        requireNonisolatedDynamicProperty(ThemeReader.self)
    }

    @Test("Theme snapshot validation and token resolution work on a background thread")
    @MainActor
    func resolvesInstalledThemeOffMain() async throws {
        let theme = try ThemeResource(fileName: "Modifier.theme.json").load(from: .module)
        let modeTable = ThemeModeResolution().table(for: DefaultThemeModeResolver())

        let color = await Task.detached {
            Self.validateAndResolve(theme: theme, modeTable: modeTable)
        }.value

        // SwiftUI's AppKit bridge evaluates NSAppearance on the main thread.
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        #expect(color.resolve(in: environment).red > 0.8)
    }

    private nonisolated static func validateAndResolve(theme: RawTheme, modeTable: ThemeModeTable) -> Color {
        #expect(!Thread.isMainThread)

        var environment = EnvironmentValues()
        let context = ThemeModeContext(
            colorScheme: .dark,
            layoutDirection: .rightToLeft,
            horizontalSizeClass: nil
        )

        #expect(environment.theme == .empty)
        #expect(environment.themeModeTable.modes(for: context)[Theme.Units.self] == "default")
        #expect(environment.themeExtensions.count == 0)
        #expect(!environment.themeFontRegistration.isPending)
        #expect(environment.themeFontLineHeight == nil)

        environment.theme = theme
        environment.themeModeTable = modeTable

        let snapshot = ThemeProxy.Snapshot(
            theme: environment.theme,
            modeTable: environment.themeModeTable,
            context: context,
            extensions: environment.themeExtensions,
            fontRegistration: environment.themeFontRegistration
        )
        #expect(snapshot.cacheScope.resolverID == modeTable.resolverID)
        #expect(snapshot.modes[Theme.Fonts.self]?.primary == "default")
        #expect(theme.validationIssues(modes: snapshot.modes).isEmpty)

        let proxy = ThemeProxy(snapshot: snapshot)
        let color = proxy.color(Theme.Alias<Theme.Colors>(rawValue: "content/text"))
        let font = proxy.font(Theme.Alias<Theme.Fonts>(rawValue: "typography/body"))
        let unit = proxy.unit(Theme.Alias<Theme.Units>(rawValue: "spacing/default"))

        #expect(font.lineHeight(for: .large) == 20)
        #expect(font.font(for: .large) != .system(size: 16))
        #expect(unit == 12)
        return color
    }
}

private nonisolated func requireNonisolatedDynamicProperty<Property: DynamicProperty>(_: Property.Type) {}
