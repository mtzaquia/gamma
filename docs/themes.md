# Theme format and modes

A token has a stable key and one value per mode. For example, `brand/accent` has a light value and a dark value. A view asks for `theme.color(.brandAccent)` and keeps the same Swift code when either value changes.

Start with [App.theme.json](App.theme.json). The [sample theme](../SampleApp/SampleApp/SampleTheme.theme.json) shows custom mode names, multiple scripts and gradients.

## Describe the document

| Root key | What to supply |
| --- | --- |
| `id` | A nonblank string for the theme producer and diagnostics. A refresh may reuse it. |
| `defaults` | Full keys for `font` and `primaryTextColor`. Optional `secondaryTextColor` defaults to SwiftUI’s secondary style. Each supplied key must exist in its family. |
| `colors`, `fonts`, `units` | Three required token dictionaries. Use `{}` for units if there are none. |
| Other names | A dictionary per [custom family](theme-extensions.md). Gamma skips the reserved legacy keys `assets` and `illustrations`. |

Every built-in token has a nonblank `name`, a `group` string, a `description` string and a nonempty `modes` dictionary. Mode names cannot be empty. A description may be empty. The dictionary key determines the alias. Changing the display name leaves Swift call sites alone.

| Key | Group | Swift member | Narrowest parameter |
| --- | --- | --- | --- |
| `text/primary` | `text` | `.textPrimary` | `Theme.Colors.TextAlias` |
| `spacing/medium` | `spacing` | `.spacingMedium` | `Theme.Units.SpacingAlias` |
| `body` | `""` | `.body` | `Theme.Alias<Theme.Fonts>` |

Use exactly `group/name` with two nonempty components, or one slash-free key with an empty group. Every grouped member is also available on its family alias. Renaming a key affects the [contract across variants](code-generation.md#multiple-themes).

## Give each mode a value

### Colors

Each mode supplies a six-digit sRGB string with the leading `#` and a numeric `alpha` from 0 to 1. Include `alpha` even for opaque colors. This is the `modes` object from the accent token.

```json
{
  "light": { "hex": "#6531B5", "alpha": 1 },
  "dark": { "hex": "#CFB5FF", "alpha": 1 }
}
```

### Fonts

Each mode needs all five fields. The primary mode supplies the metrics. Cascade modes contribute additional faces in order.

| Field | Meaning |
| --- | --- |
| `fontName` | `"system"` for the platform default at the token size, or a PostScript name such as `"NotoSans-Regular"`. |
| `fontSize`, `lineHeight` | Positive finite base sizes in points on Apple platforms. |
| `letterSpacing` | A finite percentage of the scaled font size. At 20 points, `2` adds 0.4 points. |
| `textCase` | `"ORIGINAL"`, `"UPPER"` or `"LOWER"`. |

For a shared iOS and Android export, keep this identifier stable. The Apple app [registers local files](tokens.md#register-fonts) when needed. The Android app maps the same name to a typeface in its resources or download cache. Each app owns paths and downloads.

Put a Dynamic Type marker in the font token’s `description` to choose the iOS scaling curve. Gamma recognizes `ios:largeTitle`, `ios:title` or `ios:title1`, `ios:title2`, `ios:title3`, `ios:headline`, `ios:subheadline`, `ios:body`, `ios:callout`, `ios:footnote`, `ios:caption` or `ios:caption1`, and `ios:caption2`. Unmarked fonts use body scaling. Dynamic Type changes the scale independently of the selected font mode.

### Units

Use a finite number for each mode. The starter uses `{ "default": 16 }` for `spacing/medium`. For responsive spacing, replace that dictionary with `{ "compact": 16, "regular": 24 }` and give `radius/card` the same mode names. A selection applies to every token in its family.

## Choose modes in Swift

`ThemeModes()` uses `light` and `dark` colors, a `default` primary font with no cascades and `default` units. Only change the families that vary. After the responsive edit above, install the following resolver with `.theme(.app, modeResolver: TicketModes())`.

```swift
import Gamma
import SwiftUI

struct TicketModes: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    ThemeModes(units: context.horizontalSizeClass == .regular ? "regular" : "compact")
  }
}
```

The compact branch also handles a missing size class. A local environment change can select a different value in one subtree. Each `@ThemeReader` captures its selection for that update. Keep `modes(for:)` inexpensive and deterministic. It may run off the main actor. Pass app settings to the resolver as immutable `Sendable` values.

For more axes, [SampleThemeModeResolver](../SampleApp/SampleApp/SampleTheme.swift) uses `colors: .init(light: "day", dark: "night")`, swaps `latin` and `arabic` based on `layoutDirection`, and picks a gradient mode using `colorScheme`. Every resolver selection that a downloaded theme may encounter belongs in its [validation list](variants.md#validate-every-selection).

Continue to [code generation](code-generation.md) or [using tokens](tokens.md).
