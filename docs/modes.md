# Mode resolution

A resolver maps SwiftUI environment values to the mode names in your theme. `ThemeModes()` supplies the standard names. If only spacing changes with the size class, set just the unit mode.

```swift
struct ResponsiveModes: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    ThemeModes(units: context.horizontalSizeClass == .regular ? "regular" : "compact")
  }
}
```

A theme with its own color names and script-specific fonts can set all three properties together.

```swift
struct AppThemeModeResolver: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    ThemeModes(
      colors: .init(light: "day", dark: "night"),
      fonts: context.layoutDirection == .rightToLeft
        ? .init(primary: "arabic", cascades: ["latin"])
        : .init(primary: "latin", cascades: ["arabic"]),
      units: context.horizontalSizeClass == .regular
        ? "regular"
        : "compact"
    )
  }
}
```

Pass the resolver to the theme modifier.

```swift
AppRoot()
  .theme(
    .app,
    modeResolver: AppThemeModeResolver()
  )
```

## Context

`ThemeModeContext` intentionally contains only environment values that have a current resolution use.

| Value | Typical use |
| --- | --- |
| `colorScheme` | Choose modes that vary with light or dark appearance. |
| `layoutDirection` | Choose font priority and cascade order for LTR and RTL content. |
| `horizontalSizeClass` | Choose compact and regular unit modes. It may be `nil`. |

Built-in colors use a light/dark pair so one returned `Color` can follow system appearance dynamically.

## Selections

The built-in properties are nonoptional. Set them in the initializer or update them on a local `var`.

| Property | Meaning | Default |
| --- | --- | --- |
| `colors` | Mode names for light and dark appearance | `light` and `dark` |
| `fonts` | Primary mode and ordered cascade modes | `default` with no cascades |
| `units` | Mode for spacing, sizing, and radius aliases | `default` |

For a [custom family](theme-extensions.md#select-a-mode), set a mode by type, such as `modes[Theme.Gradients.self] = "day"`. The selection supplies the family type for validation and overrides.

Every selected name must be nonempty and exist on every token in that family. Gamma reports invalid selections together.

## Standard resolver

`DefaultThemeModeResolver` uses `ThemeModes()` for every context. Use `.theme(.app)` for a generated bundled resource that follows those names, or `.theme(rawTheme)` for an already decoded value such as a server response.

The standard resolver does not vary fonts or units with layout direction or size class. Use a custom resolver for script-specific faces, cascade order, or responsive measurements.

## SwiftUI updates

Each `@ThemeReader` selects modes for its own color scheme, layout direction, and horizontal size class when SwiftUI updates it. All token reads in that snapshot share one selection. Two views under the same theme can use different modes if one has a local environment override.

The wrapped value is an immutable, `Sendable` `ThemeProxy`. Pass it to a helper or capture it in a task when you want the theme and modes from that update. A saved copy keeps those selections even after the view changes. Read the property again in the view body to get the current snapshot.

SwiftUI can update readers off the main actor. `ThemeModeResolving` is `Sendable`, and `modes(for:)` runs synchronously wherever the reader updates. Keep the calculation inexpensive and free of side effects. Build the resolver from the values it needs in the view that installs the theme.

```swift
struct CampaignModes: ThemeModeResolving {
  let campaign: String

  func modes(for context: ThemeModeContext) -> ThemeModes {
    ThemeModes(
      colors: .init(light: "\(campaign)-light", dark: "\(campaign)-dark")
    )
  }
}

AppRoot()
  .theme(.app, modeResolver: CampaignModes(campaign: preferences.campaign))
```

When SwiftUI observes a change to `preferences.campaign`, the view passes the new value to the resolver. Read observable state in the view so SwiftUI can track the dependency.

Dynamic Type remains outside the resolver because the font modifier rebuilds its scaled concrete font when `dynamicTypeSize` changes.

## Token caching

Each read selects values from the current theme and its scoped overrides. Units are direct dictionary lookups. Gamma caches parsed text styles separately from resolved fonts. A single bounded font cache uses the face, ordered cascades, size, Dynamic Type size and text style as its key.

A custom family keeps its decoded values with the corresponding JSON payload. Replacing the family creates a new cache. Changes to other families reuse its values. Concurrent first reads can decode in parallel and share the first published result.

Gamma skips cache insertion when the named primary face or a cascade is unavailable. The next lookup can pick up a newly registered face even if the view that started registration has disappeared.

Gamma parses each sRGB value once when it decodes or constructs the color. On iOS and macOS, the cache holds up to 256 dynamic colors keyed by the RGB and alpha values for both appearances. A missing light mode falls back to black and a missing dark mode falls back to white. The other appearance keeps its own value. On watchOS, Gamma renders the value selected by the current appearance.

Next: [Using tokens](tokens.md)
