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
import GammaSchema

/// A typed alias that retains its family and any restriction to a token group.
///
/// Gamma's aliases already conform. Use this constraint for an accessor that
/// accepts stored aliases from different groups in the same family.
nonisolated public protocol ThemeTokenAlias<Family>: Sendable {
    /// The built-in or custom family that owns the token.
    associatedtype Family: ThemeTokenFamily
    /// The family or group used to validate the token.
    associatedtype AliasScope: ThemeAliasScope where AliasScope.Family == Family
    /// The original alias, retaining its group for runtime validation.
    var themeAlias: Theme.Alias<AliasScope> { get }
}

/// Namespace for design token alias types used to look up theme values.
public enum Theme {
    /// Identifies a design token in a family or one generated token group.
    ///
    /// A family scope accepts tokens from any of its groups. A generated group
    /// scope lets component parameters accept only that group, such as
    /// `Theme.Units.SpacingAlias`.
    nonisolated public struct Alias<Scope: ThemeAliasScope>: RawRepresentable, Codable, Hashable, ThemeTokenAlias {
        /// The family that owns this alias.
        public typealias Family = Scope.Family
        /// The original alias, including its scope.
        public var themeAlias: Self { self }

        /// The family or generated group represented by this alias.
        public typealias AliasScope = Scope

        /// The token key as it appears in the theme.
        public let rawValue: String

        /// The first path component, or `nil` for a single-component ungrouped key.
        public var tokenGroup: String? {
            let components = rawValue.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard components.count == 2 else { return nil }
            return String(components[0])
        }

        /// The name component that follows the token group.
        public var tokenName: String {
            let components = rawValue.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            return String(components.last ?? "")
        }

        /// Creates an alias from a theme token key.
        ///
        /// Resolution fails when the key does not exist in
        /// ``ThemeAliasScope/Family`` or violates a generated group scope.
        ///
        /// - Parameter rawValue: The token key as it appears in the theme.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// Decodes an alias from one JSON string containing its complete token key.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            rawValue = try container.decode(String.self)
            // Standalone aliases have no theme to check. Custom mode values
            // decode with the owning theme's contract, including in overrides.
            guard let contract = decoder.userInfo[ThemeContract.decoderKey] as? ThemeContract else { return }
            guard let token = contract.families[Family.key]?[rawValue] else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Unknown \(Family.key) alias \(rawValue.debugDescription)"
                )
            }
            if let group = Scope.groupName, token.group != group {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "\(Family.key).\(rawValue) must belong to group \(group)"
                )
            }
        }

        /// Encodes the alias as one JSON string containing its complete token key.
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }
}
