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

import Gamma
import GammaSchema
import SwiftUI

public extension Theme.Gradients {
    /// One gradient mode, decoded from the shared theme JSON.
    nonisolated struct Value: Codable, Sendable {
        public let stops: [Theme.Alias<Theme.Colors>]
    }
}

extension SampleTheme {
    static let campaignOverrides: ThemeOverrides = {
        do {
            var overrides = ThemeOverrides()
            try overrides.set(
                Theme.Colors.BrandAlias.brandAccent,
                modes: [
                    "day": .init(hex: "#D63F77", alpha: 1),
                    "night": .init(hex: "#FF82AD", alpha: 1),
                ]
            )
            try overrides.set(
                Theme.Units.RadiusAlias.radiusCard,
                modes: ["compact": 8, "regular": 12]
            )
            try overrides.set(
                Theme.Gradients.BrandAlias.brandHero,
                modes: [
                    "day": .init(stops: [.brandAccent, .surfaceSurface]),
                    "night": .init(stops: [.surfaceSurface, .brandAccent]),
                ]
            )
            return overrides
        } catch {
            preconditionFailure("Could not create the sample campaign overrides: \(error)")
        }
    }()
}

extension ThemeProxy {
    /// The concrete parameter gives dot completion the full set of gradient aliases.
    func gradient(_ alias: Theme.Alias<Theme.Gradients>) -> LinearGradient {
        renderGradient(resolve(alias))
    }

    /// Stored group aliases retain their group checks during resolution.
    func gradient(_ alias: some ThemeTokenAlias<Theme.Gradients>) -> LinearGradient {
        renderGradient(resolve(alias.themeAlias))
    }

    private func renderGradient(_ mode: Theme.Gradients.Value?) -> LinearGradient {
        guard let mode, !mode.stops.isEmpty else {
            return LinearGradient(
                colors: [.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        return LinearGradient(
            colors: mode.stops.map(color),
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
