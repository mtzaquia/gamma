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

import DeveloperToolsSupport
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A category shared by local and remote images. Use an empty enum for a custom category.
nonisolated public protocol AssetType {}

/// The category for icons.
nonisolated public enum IconAsset: AssetType {}

/// The category for illustrations.
nonisolated public enum IllustrationAsset: AssetType {}

/// The category for animation artwork.
nonisolated public enum AnimationAsset: AssetType {}

/// A bundled image of a particular category.
///
/// Generated members capture the resource bundle of the target that owns the catalogue.
/// Keep both the name and bundle when reconstructing an asset from another module.
nonisolated public struct LocalAsset<Kind: AssetType>: RawRepresentable, Hashable, Sendable {
    /// The catalogue lookup name, including any namespaces, such as `Actions/close`.
    public let rawValue: String

    /// The bundle that owns the catalogue.
    public let bundle: Bundle

    /// The resource to pass to SwiftUI's `Image` initializer.
    public var resource: ImageResource { ImageResource(name: rawValue, bundle: bundle) }

    /// Returns nil if the main bundle has no image with this name.
    public init?(rawValue: String) {
        self.init(rawValue: rawValue, bundle: .main)
    }

    /// Looks up a runtime name in the specified bundle. Returns nil if the image cannot load.
    ///
    /// The platform checks image availability. Only generated members enforce catalogue categories.
    ///
    /// - Parameters:
    ///   - rawValue: The exact lookup name, including any catalogue namespaces.
    ///   - bundle: The bundle that contains the image.
    public init?(rawValue: String, bundle: Bundle) {
        guard !rawValue.isEmpty else { return nil }
        #if canImport(UIKit)
        guard UIImage(named: rawValue, in: bundle, with: nil) != nil else { return nil }
        #else
        guard bundle.image(forResource: rawValue) != nil else { return nil }
        #endif
        self.init(uncheckedName: rawValue, bundle: bundle)
    }

    /// Creates a generated reference without loading the image.
    ///
    /// A missing image can crash a native image initializer. For runtime names, use
    /// ``init(rawValue:bundle:)`` and provide a fallback.
    public init(uncheckedName: String, bundle: Bundle) {
        self.rawValue = uncheckedName
        self.bundle = bundle
    }

    // RawRepresentable's defaults would conflate identically named images in different bundles.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue == rhs.rawValue && lhs.bundle == rhs.bundle
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
        hasher.combine(bundle)
    }
}

/// A URL for an image of a particular category.
///
/// The caller chooses which URLs to accept and how to load and cache the image.
nonisolated public struct RemoteAsset<Kind: AssetType>: Hashable, Sendable {
    /// The location supplied by the caller.
    public let url: URL

    /// Stores the URL without validation or a network request.
    public init(url: URL) {
        self.url = url
    }
}

/// An image that a component can display from either origin within one category.
nonisolated public enum Asset<Kind: AssetType>: Hashable, Sendable {
    /// An image in the owning target's resources.
    case local(LocalAsset<Kind>)
    /// An image the caller can load from a URL.
    case remote(RemoteAsset<Kind>)

    /// Wraps a URL in a remote asset of this category.
    public static func remote(_ url: URL) -> Self {
        .remote(RemoteAsset(url: url))
    }
}

/// A bundled icon.
public typealias LocalIcon = LocalAsset<IconAsset>
/// An icon supplied by URL.
public typealias RemoteIcon = RemoteAsset<IconAsset>
/// An icon from either origin.
public typealias Icon = Asset<IconAsset>

/// A bundled illustration.
public typealias LocalIllustration = LocalAsset<IllustrationAsset>
/// An illustration supplied by URL.
public typealias RemoteIllustration = RemoteAsset<IllustrationAsset>
/// An illustration from either origin.
public typealias Illustration = Asset<IllustrationAsset>
