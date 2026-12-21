# Using tokens and assets

The [starter theme](App.theme.json) gives a ticket its default font and foreground. Add `@ThemeReader private var theme` wherever a view needs a specific value. The reader observes the local SwiftUI environment. A `ThemeProxy` passed to a helper is an immutable snapshot of that update.

## Choose a component’s parameter type

A ticket needs padding and a corner radius. Both resolve to `CGFloat`. Giving each argument its own group catches an accidental swap at compile time.

```swift
import Foundation
import Gamma
import SwiftUI

struct TicketLabel: View {
  @ThemeReader private var theme
  let title: String
  let inset: Theme.Units.SpacingAlias
  let radius: Theme.Units.RadiusAlias
  let ink: Theme.Alias<Theme.Colors>

  var body: some View {
    DSText(verbatim: title)
      .font(theme.font(.typographyBody))
      .foregroundStyle(theme.color(ink))
      .padding(theme.unit(inset))
      .background(.thinMaterial, in: .rect(cornerRadius: theme.unit(radius)))
  }
}
```

Use it inside a view with the starter theme installed.

```swift
TicketLabel(title: "Balcony", inset: .spacingMedium, radius: .radiusCard, ink: .brandAccent)
```

`ink` can also take `.textPrimary`. Its family allows either group. At `theme.color(.)` completion offers colors. A stored group alias passes directly to the same accessor and keeps its group check.

For a token key received at runtime, use `Theme.Alias<Theme.Colors>(rawValue: "brand/accent")`. The alias encodes as its full key. Its `tokenGroup` is `"brand"` and its `tokenName` is `"accent"`. Creating the alias does not require a theme. Resolution verifies the token and group. [Aliases embedded in custom payloads](theme-extensions.md#validation-and-failures) can be checked before installation.

## Colors and units

`theme.color(_:)` returns a SwiftUI `Color`. On iOS and macOS the same value follows both appearances, including changes below the reader. On watchOS the reader supplies the current appearance. `theme.unit(_:)` returns the number in the selected mode. Use it for padding, spacing, sizing or radii. To change it with width, [select responsive modes](themes.md#choose-modes-in-swift).

## Typography

Apply `.font(theme.font(.typographyBody))` to a view or a subtree. Gamma scales the primary face, adds available cascade faces, and applies kerning, text case and extra line spacing when the requested height exceeds the platform font’s natural height. SwiftUI handles `.font(nil)` and native fonts.

`DSText` wraps SwiftUI `Text` and reserves at least the token’s scaled line height. SwiftUI still wraps and lays out the text. Check actual custom fonts at large Dynamic Type sizes and in every script you support.

```swift
DSText("Admission", tableName: "Tickets", comment: "Entry section title")
DSText(verbatim: "A-17")
DSText(Text("Seat \(Text(verbatim: "A-17").bold())"))
```

Literals and interpolations use localization keys. A stored `String` displays verbatim. Pass an existing `Text` to retain inline formatting. Dates, format styles, timers, images and attributed strings also have initializers.

Outside the view modifier, read `@Environment(\.dynamicTypeSize)` and pass the size to `ThemeFont.font(for:)`, `lineHeight(for:)`, `kerning(for:)` or `attributes(for:)`. For native views, use `uiFont(for:)` on UIKit or `nsFont(for:)` on AppKit.

## Register fonts

The starter uses `"system"`. For another face, set the token’s [PostScript name](themes.md#fonts) and supply local URLs for any fonts the app needs to register. The [sample](../SampleApp/SampleApp/SampleTheme.swift) locates two bundled Noto files and changes cascade order with writing direction.

```swift
func ticketWithFonts(_ urls: [URL]) -> some View {
  Ticket().theme(.app, fontURLs: urls)
}
```

The theme’s colors, layout and text styling apply on the first frame. While a face is unavailable, the system face uses the token’s scaled size. Registration refreshes text in place and preserves descendant state. Different glyph widths can change wrapping.

Registration is process-wide. Keep files at stable local URLs and leave them unchanged for the process lifetime. Use a new PostScript name for a new face. Gamma can reuse an already available face without registering another file. [Trace logging](diagnostics.md#inspect-logs) shows successful registrations.

## Assets

Choose the image category and which sources the component accepts. Names come from [asset catalogues](code-generation.md#asset-catalogue-rules). The app owns URL retrieval and caching.

| Accepted origin | Icon | Illustration | Example argument |
| --- | --- | --- | --- |
| Bundled | `LocalIcon` | `LocalIllustration` | `.themeSpark` for a local icon in the sample |
| URL | `RemoteIcon` | `RemoteIllustration` | `.init(url: url)` |
| Either | `Icon` | `Illustration` | `.local(.themeSpark)` or `.remote(url)` |

```swift
struct EventIcon: View {
  let icon: Icon

  var body: some View {
    switch icon {
    case .local(let local):
      Image(local.resource)
    case .remote(let remote):
      AsyncImage(url: remote.url)
    }
  }
}
```

A generated member like `.themeSpark` knows which bundle owns the image. Use `Image(icon.resource)` even when the asset comes from another module. For a custom category, declare `enum Cover: AssetType {}` and use `LocalAsset<Cover>`, `RemoteAsset<Cover>` or `Asset<Cover>`.

### Look up an image by name

A server may send the name of an icon added in a newer app version. Look it up once when handling the response. Using the fallback’s bundle also works when a package owns the artwork.

```swift
func eventIcon(named name: String) -> LocalIcon {
  let fallback = LocalIcon.themeSpark
  return LocalIcon(rawValue: name, bundle: fallback.bundle) ?? fallback
}
```

Pass the full [catalogue name](code-generation.md#asset-catalogue-rules), including namespaces. In the sample, `LocalIcon.themeSpark.rawValue` is `"theme-spark"`. For images in the main bundle, use `LocalIcon(rawValue: name)`. Both initializers return `nil` if the platform cannot load the image.

The platform can find an image by name even if it belongs to another category. To limit a server to specific icons, map accepted names to generated icon members.

Reserve `init(uncheckedName:bundle:)` for known catalogue entries. Passing a missing resource to `UIImage(resource:)` or `NSImage(resource:)` can crash the app.

Continue to [variants and overrides](variants.md) or [custom families](theme-extensions.md).
