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

For a [custom family](theme-extensions.md#select-a-mode), set a mode by type, such as `modes[Theme.Gradients.self] = "day"`. Each registered family needs a selection.

Every selected name must be nonempty and exist on every token in that family. Gamma reports invalid selections together.

## Standard resolver

`DefaultThemeModeResolver` uses `ThemeModes()` for every context. Use `.theme(.app)` for a generated bundled resource that follows those names, or `.theme(rawTheme)` for an already decoded value such as a server response.

The standard resolver does not vary fonts or units with layout direction or size class. Use a custom resolver for script-specific faces, cascade order, or responsive measurements.

## SwiftUI updates

`@ThemeReader` participates in SwiftUI's dynamic-property lifecycle. It reads the active theme and selects the precomputed modes for the current color scheme, layout direction, and horizontal size class. Changing one of those values invalidates the consuming view through SwiftUI's normal dependency tracking.

For custom resolvers, Gamma calls `modes(for:)` on the main actor during installation and when the resolver’s cache identity changes. It evaluates all twelve combinations of appearance, layout direction, and size class, including a `nil` size class. The standard resolver skips this work. Token reads use the selected modes from the same environment snapshot, including when SwiftUI updates dynamic properties off the main thread. Keep `modes(for:)` cheap, deterministic, and free of side effects, and use the supplied context for environment-dependent choices.

Stateless resolvers need no identity boilerplate. If a resolver stores policy state that can change its answer for the same context, expose that state through `cacheIdentity`.

```swift
struct AppThemeModeResolver: ThemeModeResolving {
  let campaign: String

  var cacheIdentity: AnyHashable { campaign }

  func modes(for context: ThemeModeContext) -> ThemeModes {
    ThemeModes(
      colors: .init(
        light: "\(campaign)-light",
        dark: "\(campaign)-dark"
      )
    )
  }
}
```

Passing a resolver with a new identity rebuilds the mode table. If a future size-class case is outside the precomputed table, Gamma uses standard modes for that context.

Dynamic Type remains outside the resolver because the font modifier rebuilds its scaled concrete font when `dynamicTypeSize` changes.

## Token caching

Each read selects values from the current theme and its scoped overrides. Units are direct dictionary lookups. A font token combines the selected metrics and cascade names with a text style parsed from its description. Gamma caches parsed styles and concrete platform fonts separately. The concrete font key includes the face, cascades, size, Dynamic Type size, text style, and registration revision.

On iOS and macOS, dynamic colors are cached by the selected light and dark values, including alpha. On watchOS, Gamma renders the value selected by the current appearance. A rejected alias cannot replace a valid color in the cache.

Next: [Using tokens](tokens.md)
