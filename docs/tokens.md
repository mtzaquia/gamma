# Using tokens

Read the active theme and resolve aliases with `@ThemeReader`.

```swift
struct Card: View {
  @ThemeReader private var theme

  var body: some View {
    VStack(alignment: .leading) {
      DSText("Card title")
        .font(theme.font(.typographyBody))
    }
      .padding(theme.unit(.spacingMedium))
      .background(theme.color(.surfaceSurface))
      .clipShape(
        RoundedRectangle(cornerRadius: theme.unit(.radiusCard))
      )
  }
}
```

Generated aliases are typed by both their value family and semantic group. They keep raw theme keys out of view code while letting a component distinguish, for example, spacing from radius even though both resolve to `CGFloat`.

Dot completion follows the accessor's family. For example, `theme.unit(.)` offers spacing and radius aliases together. For a parameter typed as `Theme.Units.SpacingAlias`, completion narrows to just spacing. Pass the stored value directly to `theme.unit(padding)`. Gamma retains the group check, including for decoded aliases.

Consumer-defined families can use the same alias-to-value pattern through a small app-owned proxy extension. See [Theme extensions](theme-extensions.md).

## Compose tokens across groups

Use a family-scoped alias when application logic can select tokens from different semantic groups. Every grouped token also generates a family-scoped member, so the switch remains exhaustive and uses generated names throughout:

```swift
var foregroundToken: Theme.Alias<Theme.Colors> {
  switch variant {
  case .primary:
    .coreBlack
  case .secondary:
    .onSurfaceLink
  }
}
```

The family determines how Gamma resolves the token, while the absence of a group restriction lets the property select any color token in that family.

## Restrict component token parameters

Every non-empty group generates an alias nested under its family. A component can require these types and pass them directly to the built-in accessors.

```swift
struct TokenCard<Content: View>: View {
  @ThemeReader private var theme

  let background: Theme.Colors.SurfaceAlias
  let foreground: Theme.Colors.TextAlias
  let font: Theme.Fonts.TypographyAlias
  let padding: Theme.Units.SpacingAlias
  let cornerRadius: Theme.Units.RadiusAlias
  @ViewBuilder let content: Content

  init(
    background: Theme.Colors.SurfaceAlias,
    foreground: Theme.Colors.TextAlias,
    font: Theme.Fonts.TypographyAlias,
    padding: Theme.Units.SpacingAlias,
    cornerRadius: Theme.Units.RadiusAlias,
    @ViewBuilder content: () -> Content
  ) {
    self.background = background
    self.foreground = foreground
    self.font = font
    self.padding = padding
    self.cornerRadius = cornerRadius
    self.content = content()
  }

  var body: some View {
    content
      .font(theme.font(font))
      .foregroundStyle(theme.color(foreground))
      .padding(theme.unit(padding))
      .background(theme.color(background))
      .clipShape(
        RoundedRectangle(cornerRadius: theme.unit(cornerRadius))
      )
  }
}
```

Consumer code passes ordinary generated members:

```swift
TokenCard(
  background: .surfaceSurface,
  foreground: .textPrimary,
  font: .typographyBody,
  padding: .spacingMedium,
  cornerRadius: .radiusCard
) {
  Text("Account")
}
```

Both `.spacingMedium` and `.radiusCard` resolve through `theme.unit(...)`, but exchanging them in this initializer is a compile-time error. The group restricts the component contract; the owning family selects the resolver and output type. Keeping the group in the accessor also disambiguates direct calls when, for example, both `spacing/medium` and `size/medium` exist.

An empty `group` produces no artificial group type. Its accessors use only the family scope. For example, a font token keyed by `body` with `group: ""` generates `.body` on `Theme.Alias<Theme.Fonts>`:

```swift
let body: Theme.Alias<Theme.Fonts> = .body
```

Aliases are also `Codable` and decode from a plain token-key string:

```swift
let alias = try JSONDecoder().decode(
  Theme.Alias<Theme.Fonts>.self,
  from: Data(#""body""#.utf8)
)
```

The complete string is the token key. Grouped aliases decode from ordinary strings such as `"text/primary"`; `tokenGroup` and `tokenName` expose the two components. The schema requires that the first component exactly match the token's `group` field. An empty group uses a slash-free key such as `"body"` and remains on the family scope rather than receiving an artificial `UngroupedAlias`.

## Colors

`theme.color(...)` returns a SwiftUI `Color` backed by a dynamic `UIColor` on iOS or `NSColor` on macOS. The same value follows light and dark appearance using the resolver's selected pair.

```swift
Text("Account")
  .foregroundStyle(theme.color(.textPrimary))
```

## Typography

`theme.font(...)` returns a nonoptional `ThemeFont`. Apply it with Gamma's `View.font(_:)` overload. SwiftUI handles native fonts and `.font(nil)`.

```swift
DSText("Readable at every size")
  .font(theme.font(.typographyBody))
```

The modifier applies:

- a Dynamic Type-scaled font;
- the resolver's primary and cascade faces;
- line spacing and a scaled line-height value for `DSText`;
- percentage-based letter spacing;
- the token's text case.

Use `DSText` when single-line text should occupy at least the token's scaled line height. It accepts the common SwiftUI `Text` inputs and reads that value from the environment. The font modifier applies line spacing to multiline content; `DSText` does not replace SwiftUI's text-layout engine with an exact line-height renderer.

Like SwiftUI’s `Text`, `DSText` localizes string literals and interpolations. A stored `String` displays verbatim. You can pass an existing `Text` to preserve inline formatting.

```swift
DSText("Details", tableName: "Cards", comment: "Card title")
DSText(verbatim: "Gamma")
DSText(Text("Welcome, \(Text(verbatim: name).bold())"))
  .font(theme.font(.typographyBody))
```

`ThemeFont` also exposes platform fonts and attributed-text values. Read the current Dynamic Type size from the environment and pass it explicitly:

```swift
@Environment(\.dynamicTypeSize) private var dynamicTypeSize

#if os(iOS)
private var bodyPlatformFont: UIFont {
  theme.font(.typographyBody).uiFont(for: dynamicTypeSize)
}
#elseif os(macOS)
private var bodyPlatformFont: NSFont {
  theme.font(.typographyBody).nsFont(for: dynamicTypeSize)
}
#endif

private var bodyAttributes: AttributeContainer {
  theme.font(.typographyBody).attributes(for: dynamicTypeSize)
}
```

## Register custom fonts

Pass local font-file URLs when installing the theme. Colors, layout tokens and default text styling take effect on the first render. While registration runs, text uses a system face at the token's scaled size for a missing primary face. Gamma adds available cascades in order. When registration finishes, text refreshes in place without resetting descendant view state. Glyph widths can change, so lines can wrap differently.

```swift
AppRoot()
  .theme(
    .app,
    modeResolver: AppThemeModeResolver(),
    fontURLs: AppFonts.urls
  )
```

`AppFonts.urls` is simply an application-owned collection of bundled or downloaded local file URLs. It is not a Gamma manifest and does not need to duplicate names from the JSON.

Use [`fontName`](themes.md#fonts) to select `"system"` or a specific face by PostScript name. Only supply files for faces that need registration. Keep each file at its original URL and leave its contents unchanged for the lifetime of the process.

Gamma serializes registrations across views and remembers up to 128 successful local URLs. When a new file contains only faces already available in the process, Gamma skips registration. Cancelling a view task leaves process-wide font registration intact.

Supplied files are first validated independently, so system fonts and faces registered elsewhere do not need entries in `fontURLs`. Gamma defers font-availability validation while registration is pending. After registration, it checks every resolver-selected primary and cascade `fontName` through UIKit on iOS or AppKit on macOS. Gamma warns about unavailable faces and keeps rendering the theme with the font fallback. Enable trace diagnostics while integrating custom faces to compare discovered PostScript names with the JSON.

### Server-provided themes and fonts

The app downloads and caches the JSON and any font files. Keep a bundled theme as the reference for the aliases compiled into the app. A complete event theme can supply its own defaults, token values and logical ID.

This example uses the default resolver and built-in families. Initialize the store with a bundled reference such as `try ThemeResource.app.load()`. The app supplies `ThemeService` and `FontStore`.

```swift
struct ActiveTheme {
  let value: RawTheme
  let fontURLs: [URL]
}

@MainActor
final class AppThemeStore: ObservableObject {
  @Published private(set) var active: ActiveTheme
  private let reference: RawTheme

  init(reference: RawTheme) {
    self.reference = reference
    active = ActiveTheme(value: reference, fontURLs: [])
  }

  func refresh(using service: ThemeService, fonts: FontStore) async throws {
    let response = try await service.fetchTheme()
    let theme = try reference.decodeVariant(
      from: response.themeData,
      validatesFontAvailability: response.fontFiles.isEmpty
    )
    let urls = try await fonts.localURLs(for: response.fontFiles)
    try Task.checkCancellation()
    active = ActiveTheme(value: theme, fontURLs: urls)
  }
}

struct AppRoot: View {
  @ObservedObject var themes: AppThemeStore

  var body: some View {
    RootContent()
      .theme(themes.active.value, fontURLs: themes.active.fontURLs)
  }
}
```

`decodeVariant(from:)` checks the JSON, built-in schema, exact alias sets, selected modes, selected custom families and available font faces. As with the build plugin, the alias comparison excludes assets and illustrations. A rejected download throws `ThemeValidationError` before the assignment to `active`. Inspect `issues` for details. For an already decoded value, `try candidate.validate(against: reference)` checks one selection.

With a custom resolver, supply all layouts in one call, for example `modes: [.init(), .init(units: "regular")]`. The default checks only `ThemeModes()`. An empty list throws. Select every nonempty custom family in each set of modes. Use the same selections in the installed resolver.

Cancel the previous request when the user changes events, for example with SwiftUI's `.task(id:)`. Use a bundled fallback for a new event until its first valid payload arrives. Refreshing the same event with a new payload updates readers even if the theme ID stays the same.

Defer font availability checks only while new faces await registration. Gamma registers the supplied local URLs asynchronously and checks selected faces after registration. Treat downloaded font files as immutable. Core Text cannot reliably replace a registered face with another binary using the same PostScript name during one process. A new face should use a new PostScript name or wait until the next app launch.

## Units

`theme.unit(...)` resolves an alias from any group owned by `Theme.Units` to a `CGFloat` using the selected unit mode.

```swift
VStack(spacing: theme.unit(.spacingSmall)) {
  content
}
.padding(theme.unit(.spacingLarge))
```

Unit groups are separate alias scopes. `spacing` and `radius`, for example, generate `Theme.Units.SpacingAlias` and `Theme.Units.RadiusAlias`. Their full-key members, such as `.spacingSmall` and `.radiusCard`, remain unambiguous even when passed directly to the family-wide `theme.unit(...)` resolver.

## Assets

Choose the parameter type according to the images your component accepts.

| Category | Bundled only | URL only | Either origin |
| --- | --- | --- | --- |
| Icon | `LocalIcon` | `RemoteIcon` | `Icon` |
| Illustration | `LocalIllustration` | `RemoteIllustration` | `Illustration` |

For a local-only parameter, pass a generated member such as `.themeSpark` and render it with `Image(icon.resource)`. The [generator](code-generation.md#asset-catalogue-rules) records the owning bundle, so a client importing your design system can use its public assets without access to that package's `Bundle.module`.

A component that accepts either origin switches on the asset. For example, an event can supply a remote illustration or use artwork from the app.

```swift
import Gamma
import SwiftUI

struct EventArtwork: View {
    let illustration: Illustration

    var body: some View {
        switch illustration {
        case .local(let local):
            Image(local.resource)
        case .remote(let remote):
            AsyncImage(url: remote.url)
        }
    }
}

func artwork(for url: URL?) -> EventArtwork {
    if let url { return EventArtwork(illustration: .remote(url)) }
    return EventArtwork(illustration: .local(.tokenFlow))
}
```

Here, `.tokenFlow` comes from `Illustrations/token-flow.imageset`. Both `.remote(url)` and `.remote(RemoteIllustration(url: url))` create the same value. A remote-only component accepts `RemoteIllustration(url: url)` directly. Gamma stores the URL unchanged. Your app decides which URLs to trust and how to fetch, cache and display the images.

To define a category, declare a marker such as `enum Cover: AssetType {}`. Use `LocalAsset<Cover>`, `RemoteAsset<Cover>` or `Asset<Cover>` for your parameters. Wrap an existing image resource with `LocalAsset<Cover>(resource: resource)`. The compiler keeps covers distinct from icons and illustrations.

## Theme defaults

`.theme(...)` applies the theme's default font and primary foreground color to its entire subtree. When `secondaryTextColor` is present, it also installs the secondary level of a hierarchical foreground style.

Resolve explicit aliases where a component needs to depart from those defaults.

Next: [Code generation](code-generation.md) · [Overrides](overrides.md)
