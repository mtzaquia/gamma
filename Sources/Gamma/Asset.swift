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
nonisolated public struct LocalAsset<Kind: AssetType>: Hashable, Sendable {
    /// The resource to pass to SwiftUI's `Image` initializer.
    public let resource: ImageResource

    /// Wraps an image resource in the chosen category.
    public init(resource: ImageResource) {
        self.resource = resource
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
