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

import CoreGraphics
import Foundation
#if canImport(os)
import os
#endif

package func themeDecodingDescription(_ error: any Error) -> String {
    switch error {
    case let DecodingError.dataCorrupted(context):
        let path = codingPath(context.codingPath)
        return path == "<root>" ? context.debugDescription : "\(path): \(context.debugDescription)"
    case let DecodingError.keyNotFound(key, context):
        return "missing key \(key.stringValue.debugDescription) at \(codingPath(context.codingPath))"
    case let DecodingError.typeMismatch(type, context):
        return "expected \(type) at \(codingPath(context.codingPath)): \(context.debugDescription)"
    case let DecodingError.valueNotFound(type, context):
        return "missing \(type) at \(codingPath(context.codingPath)): \(context.debugDescription)"
    default:
        return error.localizedDescription
    }
}

private func codingPath(_ codingPath: [any CodingKey]) -> String {
    var path = ""
    for key in codingPath {
        if let index = key.intValue {
            path += "[\(index)]"
        } else {
            if !path.isEmpty { path += "." }
            path += key.stringValue
        }
    }
    return path.isEmpty ? "<root>" : path
}

package struct ThemeCodingKey: CodingKey {
    package let stringValue: String
    package let intValue: Int?

    package init(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    package init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

package enum ThemeJSONValue: Codable, Hashable, Sendable {
    case null
    case boolean(Bool)
    case decimal(Decimal)
    case floatingPoint(Double)
    case string(String)
    case array([Self])
    case object([String: Self])

    package init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if (try? decoder.container(keyedBy: ThemeCodingKey.self)) != nil {
            // Probe only the container shape. A child failure must retain its own coding path.
            self = .object(try container.decode([String: Self].self))
        } else if (try? decoder.unkeyedContainer()) != nil {
            self = .array(try container.decode([Self].self))
        } else if let value = try? container.decode(Bool.self) {
            self = .boolean(value)
        } else {
            do {
                self = .string(try container.decode(String.self))
            } catch DecodingError.typeMismatch {
                self = try Self.number(from: container)
            } catch {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: decoder.codingPath, debugDescription: "Invalid JSON string", underlyingError: error
                ))
            }
        }
    }

    private static func number(from container: any SingleValueDecodingContainer) throws -> Self {
        if let value = try? container.decode(Decimal.self) { return .decimal(value) }
        // Double also supports exponents outside the range of Decimal.
        do {
            return .floatingPoint(try container.decode(Double.self))
        } catch {
            throw DecodingError.dataCorrupted(.init(
                codingPath: container.codingPath,
                debugDescription: "Number is outside the supported range of Decimal and Double",
                underlyingError: error
            ))
        }
    }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .boolean(value):
            try container.encode(value)
        case let .decimal(value):
            try container.encode(value)
        case let .floatingPoint(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }
}

/// Recoverable validation failures encountered before publishing theme data.
public struct ThemeValidationError: LocalizedError, CustomStringConvertible, Sendable {
    /// The schema, contract or mode failures encountered.
    public let issues: [String]
    /// One diagnostic per line.
    public var description: String { issues.joined(separator: "\n") }
    /// The diagnostic text for error reporting.
    public var errorDescription: String? { description }
    package init(_ issues: [String]) { self.issues = issues }
}

/// A single validation problem in a decoded theme document.
package struct ThemeValidationIssue: Hashable, Sendable, CustomStringConvertible {
    package let path: String
    package let message: String

    package init(path: String, message: String) {
        self.path = path
        self.message = message
    }

    package var description: String {
        "\(path): \(message)"
    }
}

/// The raw family and its typed views have the same lifetime. Replacing the
/// family creates a new cache, while unrelated overrides share the original.
package struct ThemePayload: Sendable {
    package let json: ThemeJSONValue

    package init(_ json: ThemeJSONValue) { self.json = json }

#if canImport(os)
    // Only the SwiftUI runtime asks for app-defined values. The standalone
    // generator reads the JSON metadata on every host.
    private let views = OSAllocatedUnfairLock(initialState: [ObjectIdentifier: any Sendable]())

    package func decoded<T: Decodable & Sendable>(_ type: T.Type, contract: ThemeContract) throws -> T {
        let key = ObjectIdentifier(type)
        if let value = views.withLock({ $0[key] as? T }) { return value }

        // Decode outside the lock. A concurrent first read can race to publish.
        let decoder = JSONDecoder()
        decoder.userInfo[ThemeContract.decoderKey] = contract
        let value = try decoder.decode(type, from: JSONEncoder().encode(json))
        return views.withLock { values in
            if let stored = values[key] as? T { return stored }
            values[key] = value
            return value
        }
    }
#endif
}

/// A design-system theme decoded from the shared JSON format.
///
/// Each decoded payload has a distinct runtime identity. Replacing server data
/// with the same logical `id` still invalidates SwiftUI and token caches.
public struct RawTheme: Decodable, Identifiable, Hashable, Sendable {
    /// A logical identifier supplied by the theme producer.
    public let id: String

    package let defaults: RawDefaults
    package var colors: [String: RawColor]
    package var fonts: [String: RawFont]
    package var units: [String: RawUnit]
    package var extensionPayloads: [String: ThemePayload]

    // Overrides only replace mode values. The aliases and metadata stay valid
    // for every descendant, including the typed views cached by ThemePayload.
    package let contract: ThemeContract

    /// Distinguishes separately decoded payloads even when their logical IDs match.
    package let instanceID: UUID
    /// Composes the dynamic override scopes applied to this value.
    package var overrideHash: Int

    private enum CodingKeys: String, CodingKey {
        case id, defaults, colors, fonts, units
        // Reserved legacy keys. Bundled assets come exclusively from catalogues.
        case assets, illustrations
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        defaults = try container.decode(RawDefaults.self, forKey: .defaults)
        colors = try container.decode([String: RawColor].self, forKey: .colors)
        fonts = try container.decode([String: RawFont].self, forKey: .fonts)
        units = try container.decode([String: RawUnit].self, forKey: .units)

        let rootContainer = try decoder.container(keyedBy: ThemeCodingKey.self)
        extensionPayloads = [:]
        for key in rootContainer.allKeys where CodingKeys(rawValue: key.stringValue) == nil {
            extensionPayloads[key.stringValue] = ThemePayload(try rootContainer.decode(ThemeJSONValue.self, forKey: key))
        }
        contract = ThemeContract(colors: colors, fonts: fonts, units: units, extensions: extensionPayloads)
        instanceID = UUID()
        overrideHash = 0

        let issues = schemaValidationIssues()
        guard issues.isEmpty else {
            let error = ThemeValidationError(issues.map(\.description))
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "Theme validation failed:\n\(error)",
                underlyingError: error
            ))
        }
    }

    package init(
        id: String,
        defaults: RawDefaults,
        colors: [String: RawColor],
        fonts: [String: RawFont],
        units: [String: RawUnit],
        extensionPayloads: [String: ThemePayload] = [:],
        instanceID: UUID = UUID(),
        overrideHash: Int = 0
    ) {
        self.id = id
        self.defaults = defaults
        self.colors = colors
        self.fonts = fonts
        self.units = units
        self.extensionPayloads = extensionPayloads
        contract = ThemeContract(colors: colors, fonts: fonts, units: units, extensions: extensionPayloads)
        self.instanceID = instanceID
        self.overrideHash = overrideHash
    }

    package static let empty = Self(
        id: "<empty>",
        defaults: .init(font: "", primaryTextColor: "", secondaryTextColor: nil),
        colors: [:],
        fonts: [:],
        units: [:]
    )

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.instanceID == rhs.instanceID && lhs.overrideHash == rhs.overrideHash
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(instanceID)
        hasher.combine(overrideHash)
    }
}

package struct RawDefaults: Decodable, Hashable, Sendable {
    package let font: String
    package let primaryTextColor: String
    package let secondaryTextColor: String?

    package init(font: String, primaryTextColor: String, secondaryTextColor: String?) {
        self.font = font
        self.primaryTextColor = primaryTextColor
        self.secondaryTextColor = secondaryTextColor
    }
}

package struct RawToken<Mode: Decodable & Hashable & Sendable>: Decodable, Hashable, Sendable {
    package let name: String
    package let group: String
    package let description: String
    package var modes: [String: Mode]

    package init(name: String, group: String, description: String, modes: [String: Mode]) {
        self.name = name
        self.group = group
        self.description = description
        self.modes = modes
    }
}

package typealias RawColor = RawToken<ThemeColorValue>
package typealias RawFont = RawToken<ThemeFontValue>
package typealias RawUnit = RawToken<CGFloat>

/// An sRGB color for one theme mode. Gamma checks its format and opacity when validating the theme or applying overrides.
public struct ThemeColorValue: Codable, Hashable, Sendable {
    public let hex: String
    public let alpha: Double
    // Keep invalid inputs intact so validation can report all issues with their token paths.
    package let rgb: UInt32?

    private enum CodingKeys: CodingKey { case hex, alpha }

    /// Creates a color mode with a six-digit `#RRGGBB` value and opacity.
    public init(hex: String, alpha: Double = 1) {
        self.hex = hex
        self.alpha = alpha
        rgb = hex.hasPrefix("#") ? parseThemeHex(hex.dropFirst(), count: 6) : nil
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            hex: container.decode(String.self, forKey: .hex),
            alpha: container.decode(Double.self, forKey: .alpha)
        )
    }

    /// Creates a color mode from an eight-digit `#RRGGBBAA` value.
    /// Returns `nil` instead of substituting a color when the input is malformed.
    public init?(hexa: String) {
        let digits = themeHexDigits(hexa)
        guard let rgba = parseThemeHex(digits, count: 8) else { return nil }
        hex = "#" + digits.prefix(6)
        rgb = rgba >> 8
        alpha = Double(rgba & 0xFF) / 255.0
    }
}

/// The face and metrics for one font mode.
public struct ThemeFontValue: Codable, Hashable, Sendable {
    public let fontSize: CGFloat
    /// The face's PostScript name, or `system` for the platform default at the token's size.
    public let fontName: String
    public let lineHeight: CGFloat
    public let letterSpacing: CGFloat
    public let textCase: TextCase

    /// Creates a font mode with the given baseline metrics, face and text case.
    public init(
        fontSize: CGFloat,
        fontName: String,
        lineHeight: CGFloat,
        letterSpacing: CGFloat = 0,
        textCase: TextCase = .original
    ) {
        self.fontSize = fontSize
        self.fontName = fontName
        self.lineHeight = lineHeight
        self.letterSpacing = letterSpacing
        self.textCase = textCase
    }

    /// The casing applied to text rendered with this font.
    public enum TextCase: String, Codable, Hashable, Sendable {
        case original = "ORIGINAL"
        case upper = "UPPER"
        case lower = "LOWER"

        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            let rawValue = try container.decode(String.self)
            guard let value = Self(rawValue: rawValue) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Unknown font text case \(rawValue.debugDescription); expected ORIGINAL, UPPER, or LOWER"
                )
            }
            self = value
        }
    }
}

package extension RawTheme {
    private func schemaValidationIssues() -> [ThemeValidationIssue] {
        var issues: [ThemeValidationIssue] = []

        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(path: "id", message: "theme id must not be empty"))
        }

        validateDefaultAlias(defaults.font, in: fonts, path: "defaults.font", issues: &issues)
        validateDefaultAlias(defaults.primaryTextColor, in: colors, path: "defaults.primaryTextColor", issues: &issues)
        if let secondaryTextColor = defaults.secondaryTextColor {
            validateDefaultAlias(secondaryTextColor, in: colors, path: "defaults.secondaryTextColor", issues: &issues)
        }

        for (token, color) in colors {
            validateTokenMetadata(
                token: token,
                name: color.name,
                group: color.group,
                modesAreEmpty: color.modes.isEmpty,
                kind: "colors",
                issues: &issues
            )
            Self.validateModes(color.modes, token: token, issues: &issues)
        }

        for (token, font) in fonts {
            validateTokenMetadata(
                token: token,
                name: font.name,
                group: font.group,
                modesAreEmpty: font.modes.isEmpty,
                kind: "fonts",
                issues: &issues
            )
            Self.validateModes(font.modes, token: token, issues: &issues)
        }

        for (token, unit) in units {
            validateTokenMetadata(
                token: token,
                name: unit.name,
                group: unit.group,
                modesAreEmpty: unit.modes.isEmpty,
                kind: "units",
                issues: &issues
            )
            Self.validateModes(unit.modes, token: token, issues: &issues)
        }

        return issues.sortedForDiagnostics()
    }

    static func validateModes(
        _ modes: [String: ThemeColorValue], token: String, issues: inout [ThemeValidationIssue]
    ) {
        for (mode, value) in modes {
            let path = "colors.\(token).modes.\(mode)"
            if mode.isEmpty {
                issues.append(.init(path: path, message: "mode name must not be empty"))
            }
            if value.rgb == nil {
                issues.append(.init(path: "\(path).hex", message: "expected a six-digit #RRGGBB value"))
            }
            if !value.alpha.isFinite || !(0...1).contains(value.alpha) {
                issues.append(.init(path: "\(path).alpha", message: "expected a finite value between 0 and 1"))
            }
        }
    }

    static func validateModes(
        _ modes: [String: ThemeFontValue], token: String, issues: inout [ThemeValidationIssue]
    ) {
        for (mode, value) in modes {
            let path = "fonts.\(token).modes.\(mode)"
            if mode.isEmpty {
                issues.append(.init(path: path, message: "mode name must not be empty"))
            }
            if value.fontName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(path: "\(path).fontName", message: "font name must not be empty"))
            }
            if !value.fontSize.isFinite || value.fontSize <= 0 {
                issues.append(.init(path: "\(path).fontSize", message: "expected a finite value greater than zero"))
            }
            if !value.lineHeight.isFinite || value.lineHeight <= 0 {
                issues.append(.init(path: "\(path).lineHeight", message: "expected a finite value greater than zero"))
            }
            if !value.letterSpacing.isFinite {
                issues.append(.init(path: "\(path).letterSpacing", message: "expected a finite value"))
            }
        }
    }

    static func validateModes(
        _ modes: [String: CGFloat], token: String, issues: inout [ThemeValidationIssue]
    ) {
        for (mode, value) in modes {
            let path = "units.\(token).modes.\(mode)"
            if mode.isEmpty {
                issues.append(.init(path: path, message: "mode name must not be empty"))
            }
            if !value.isFinite {
                issues.append(.init(path: path, message: "expected a finite numeric value"))
            }
        }
    }

    private func validateDefaultAlias<Value>(
        _ alias: String,
        in values: [String: Value],
        path: String,
        issues: inout [ThemeValidationIssue]
    ) {
        if alias.isEmpty {
            issues.append(.init(path: path, message: "default alias must not be empty"))
        } else if values[alias] == nil {
            issues.append(.init(path: path, message: "references missing token \(alias.debugDescription)"))
        }
    }

    /// Common metadata checks for generated and selected families. Unselected
    /// families stay opaque when loading a theme directly.
    func extensionStructureValidationIssues(forKey key: String) -> [ThemeValidationIssue] {
        guard !key.isEmpty else { return [.init(path: "extensions", message: "extension key must not be empty")] }
        guard let payload = extensionPayloads[key]?.json else {
            return [.init(path: key, message: "selected family payload is missing")]
        }
        guard case let .object(tokens) = payload else {
            return [.init(path: key, message: "expected a keyed token dictionary")]
        }
        var issues = [ThemeValidationIssue]()
        for (alias, value) in tokens {
            let path = "\(key).\(alias)"
            guard case let .object(token) = value else {
                issues.append(.init(path: path, message: "expected a token object"))
                continue
            }
            if let description = token["description"], description != .null, description.string == nil {
                issues.append(.init(path: "\(path).description", message: "expected a string"))
            }
            validateTokenMetadata(
                token: alias, name: token["name"]?.string, group: token["group"]?.string,
                kind: key, issues: &issues
            )
            guard case let .object(modes)? = token["modes"] else {
                issues.append(.init(path: "\(path).modes", message: "expected a keyed mode dictionary"))
                continue
            }
            if modes.isEmpty || modes.keys.contains("") {
                issues.append(.init(path: "\(path).modes", message: "expected one or more named modes"))
            }
        }
        return issues.sortedForDiagnostics()
    }

    private func validateTokenMetadata(
        token: String,
        name: String?,
        group: String?,
        modesAreEmpty: Bool = false,
        kind: String,
        issues: inout [ThemeValidationIssue]
    ) {
        let path = "\(kind).\(token)"
        if token.isEmpty {
            issues.append(.init(path: kind, message: "token key must not be empty"))
        }
        if (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(path: "\(path).name", message: "expected a non-empty token name"))
        }
        if modesAreEmpty {
            issues.append(.init(path: "\(path).modes", message: "token must define at least one mode"))
        }
        guard let group else {
            issues.append(.init(path: "\(path).group", message: "expected a string"))
            return
        }
        if group.isEmpty {
            if token.contains("/") {
                issues.append(.init(
                    path: "\(path).group",
                    message: "an empty group requires a single-component token key"
                ))
            }
        } else {
            let components = token.split(separator: "/", omittingEmptySubsequences: false)
            if components.count != 2 || components[0] != group || components[1].isEmpty {
                issues.append(.init(
                    path: "\(path).group",
                    message: "expected token key \(group.debugDescription)/<name>"
                ))
            }
        }
    }
}

package extension Array where Element == ThemeValidationIssue {
    func sortedForDiagnostics() -> Self {
        sorted {
            if $0.path == $1.path {
                $0.message < $1.message
            } else {
                $0.path < $1.path
            }
        }
    }
}

/// Only convenience initializers accept surrounding whitespace and an optional hash.
package func themeHexDigits(_ value: String) -> Substring {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.dropFirst(trimmed.hasPrefix("#") ? 1 : 0)
}

package func parseThemeHex(_ digits: Substring, count: Int) -> UInt32? {
    guard digits.utf8.count == count, digits.allSatisfy(\.isHexDigit) else { return nil }
    return UInt32(digits, radix: 16)
}

private extension ThemeJSONValue {
    var string: String? {
        guard case let .string(value) = self else { return nil }
        return value
    }
}

/// The aliases compiled into Swift and required of downloaded variants.
/// Descriptions are for documentation. Validated keys already encode their group.
package struct ThemeContract: Sendable {
    package static let builtIns = ["colors", "fonts", "units"]
    package static let decoderKey = CodingUserInfoKey(rawValue: "Gamma.themeContract")!

    package struct Metadata: Sendable {
        package let group: String
        package let description: String?
    }

    package let families: [String: [String: Metadata]]
    package var customFamilies: [String] { Set(families.keys).subtracting(Self.builtIns).sorted() }

    fileprivate init(
        colors: [String: RawColor], fonts: [String: RawFont], units: [String: RawUnit],
        extensions: [String: ThemePayload]
    ) {
        func metadata<T>(_ token: RawToken<T>) -> Metadata {
            Metadata(group: token.group, description: token.description)
        }
        var families = [
            "colors": colors.mapValues(metadata),
            "fonts": fonts.mapValues(metadata),
            "units": units.mapValues(metadata),
        ]
        for (key, payload) in extensions {
            guard case let .object(tokens) = payload.json else {
                // Keep malformed families visible to validation.
                families[key] = [:]
                continue
            }
            guard !tokens.isEmpty || key.isEmpty else { continue }
            families[key] = tokens.mapValues { token in
                guard case let .object(fields) = token else { return Metadata(group: "", description: nil) }
                return Metadata(group: fields["group"]?.string ?? "", description: fields["description"]?.string)
            }
        }
        self.families = families
    }

    package func differences(from reference: Self) -> [String] {
        var differences: [String] = []
        for family in Set(reference.families.keys).union(families.keys).sorted() {
            let required = reference.families[family, default: [:]].keys
            let provided = families[family, default: [:]].keys
            for (kind, keys) in [
                ("missing", required.filter { !provided.contains($0) }),
                ("extra", provided.filter { !required.contains($0) }),
            ] where !keys.isEmpty {
                let aliases = keys.sorted().map(\.debugDescription).joined(separator: ", ")
                differences.append("\(kind) \(family.debugDescription) aliases: \(aliases)")
            }
        }
        return differences
    }
}
