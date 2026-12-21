# Theme format

A theme is a JSON document decoded as `RawTheme`. Token keys are stable identifiers. A grouped token key has the exact form `<group>/<name>`; its first path component must exactly match its `group` field.

| Field | Purpose |
| --- | --- |
| `id` | Logical identity supplied by the theme producer and used in diagnostics. |
| `defaults` | Font and foreground aliases applied by `.theme(...)`. |
| `colors` | Dynamic color tokens keyed by alias. |
| `fonts` | Typography tokens keyed by alias. |
| `units` | Numeric spacing, sizing, or radius tokens keyed by alias. |
| Other keys | [Consumer-defined token families](theme-extensions.md) preserved by `RawTheme`. |

Every color, font, and unit entry contains `name`, `group`, `description`, and `modes`. The first three fields are required by the schema; `name` must be non-empty, while `group` and `description` may be empty. A token with an empty group uses a single-component key with no slash.

Each successfully decoded payload receives a separate runtime identity. Replacing server data therefore updates SwiftUI and resolution caches even when the logical `id` remains unchanged.

Each generated `ThemeResource` owns its bundle and caches its first successful decode. Copies, concurrent calls to `load()` and installations with `.theme(.app)` share that identity. A manually constructed `ThemeResource(fileName:bundle:)` has its own cache. Keep it in a static property or another stable location to reuse it across view updates.

Bundled and server-provided themes use the same `RawTheme` format. The app may decode downloaded JSON away from the main actor, then install the resulting value with `.theme(...)`. If the payload references custom faces, download them separately and supply their local file URLs through `fontURLs:`.

The build plugin compares the aliases of all bundled variants. For a downloaded theme, call `try reference.decodeVariant(from: data)` with a bundled reference before installation. This catches missing and extra aliases even when the defaults still resolve. See [Server-provided themes and fonts](tokens.md#server-provided-themes-and-fonts) for custom selections and font registration.

## Defaults

Defaults reference keys in the same document.

```json
"defaults": {
  "font": "typography/body",
  "primaryTextColor": "text/primary",
  "secondaryTextColor": "text/secondary"
}
```

`font` and `primaryTextColor` are required. `secondaryTextColor` is optional. When present, Gamma installs a hierarchical foreground style with both colors.

## Colors

Each color mode contains a six-digit sRGB value in `#RRGGBB` format and an alpha between `0` and `1`. The leading `#` is required in theme JSON. Keep opacity in `alpha` even for fully opaque colors.

```json
"surface/background": {
  "name": "Background",
  "group": "surface",
  "description": "App background",
  "modes": {
    "day": { "hex": "#F3F5FA", "alpha": 1 },
    "night": { "hex": "#111319", "alpha": 1 }
  }
}
```

Mode names are yours. The resolver chooses which mode represents light appearance and which represents dark appearance.

## Fonts

A font mode describes one face and its design metrics.

```json
"typography/body": {
  "name": "Body",
  "group": "typography",
  "description": "ios:body",
  "modes": {
    "default": {
      "fontSize": 17,
      "fontName": "NotoSans-Regular",
      "lineHeight": 24,
      "letterSpacing": 0,
      "textCase": "ORIGINAL"
    }
  }
}
```

| Field | Rule |
| --- | --- |
| `fontName` | The reserved string `"system"` or a non-empty PostScript name such as `"NotoSans-Regular"`. |
| `fontSize` | A finite value greater than zero. |
| `lineHeight` | A finite value greater than zero. |
| `letterSpacing` | A finite percentage; `0` disables kerning adjustment. |
| `textCase` | `ORIGINAL`, `UPPER`, or `LOWER`. |

### Share a theme across iOS and Android

Use `"fontName": "system"` for the platform default. The token still controls size, line height, letter spacing and text case. This choice requires no font file.

For a specific face, use its PostScript name as a stable identifier on both platforms. On Apple platforms, Gamma looks up the face by that name. An Android consumer can map the same string to a typeface from its resources or download cache. Each app owns file locations and downloads. Keep platform-specific resource paths and private system names out of the JSON.

The [event fixture](../Tests/GammaTests/Resources/Event.theme.json) shows both choices in one token. A theme only needs the modes its resolver selects.

### Dynamic Type

The description may include an iOS text-style marker so Dynamic Type uses the matching `UIFontMetrics` on iOS. Supported markers are `ios:largeTitle`, `ios:title`, `ios:title1`, `ios:title2`, `ios:title3`, `ios:headline`, `ios:subheadline`, `ios:body`, `ios:callout`, `ios:footnote`, `ios:caption`, `ios:caption1`, and `ios:caption2`. An unmarked font uses `.body` metrics. On macOS, Gamma scales the same base metrics for the requested SwiftUI `DynamicTypeSize` and constructs the face and cascade with AppKit.

## Units

Units are finite numeric values. A non-empty group produces the generated alias type; all units in that group share it. Units with an empty group remain valid but do not receive a grouped generated alias.

```json
"spacing/medium": {
  "name": "Medium",
  "group": "spacing",
  "description": "Default content spacing",
  "modes": {
    "default": 16
  }
}
```

This group generates `Theme.Units.SpacingAlias`; the token itself is available as `.spacingMedium`. Responsive modes such as `compact` and `regular` remain available through a custom resolver.

## Validation

`RawTheme` rejects malformed built-in schema during decoding. Validation checks:

- non-empty theme IDs, token keys, and names;
- exact `<group>/<name>` keys for grouped tokens, and slash-free keys for empty groups;
- defaults that reference existing tokens;
- at least one mode for every token;
- color format and alpha bounds;
- font names, metrics, and text case;
- finite unit values.

The modes selected by a resolver are checked when the theme is installed and whenever its resolution context changes. That catches a structurally valid theme whose resolver asks for a mode it does not define. After supplied font files are registered, the selected primary and cascade PostScript names are also checked for availability in the current process through UIKit on iOS or AppKit on macOS.

Next: [Mode resolution](modes.md) · [Diagnostics](diagnostics.md)
