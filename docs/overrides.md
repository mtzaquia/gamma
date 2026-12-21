# Overrides

Use `.themeOverrides(_:)` to change the tokens read by one subtree. Siblings and ancestors keep their original values. To change the defaults and tokens for a whole event, [validate and install a complete theme](tokens.md#server-provided-themes-and-fonts).

## Build a batch

Prepare a batch outside the view body. Each alias determines the type of its mode values. The last call for a given alias wins.

```swift
var campaign = ThemeOverrides()
try campaign.set(.brandAccent, modes: [
  "day": .init(hex: "#D63F77"),
  "night": .init(hex: "#FF82AD"),
])
try campaign.set(.radiusCard, modes: ["compact": 8, "regular": 12])
```

When you need to name a value, use `Theme.Colors.Value`, `Theme.Fonts.Value` or `Theme.Units.Value` (`CGFloat`). Qualify the alias if multiple families accept the same input, for example `Theme.Colors.BrandAlias.brandAccent`.

```swift
let display = Theme.Fonts.Value(
  fontSize: 34, fontName: "system", lineHeight: 42, textCase: .upper
)
try campaign.set(.typographyDisplay, modes: ["latin": display, "arabic": display])
```

Swift defaults to full opacity, zero letter spacing and `.original` casing. Use `.upper` or `.lower` to change the case. JSON still requires `alpha`, `letterSpacing` and `textCase` on their respective values.

Pass the batch to the view that contains the affected readers.

```swift
CampaignView()
  .themeOverrides(campaign)
```

Each replacement preserves the token's name, group and description. Supply every mode inherited from the parent, including modes a descendant might select after a size class or appearance change. A nested batch must also cover any modes its parent added.

The modifier changes token reads. It leaves inherited text styling in place. If an override needs a custom font, supply the local file through the root `.theme(..., fontURLs:)` or register it before showing the override.

## Decode a batch

The wire format uses family, alias and mode keys. Omitted tokens keep their inherited values. This example replaces a font and a radius together.

```json
{
  "colors": {},
  "fonts": {
    "typography/display": {
      "latin": {
        "fontSize": 34,
        "fontName": "CampaignDisplay-Regular",
        "lineHeight": 42,
        "letterSpacing": -1,
        "textCase": "ORIGINAL"
      },
      "arabic": {
        "fontSize": 34,
        "fontName": "CampaignArabicDisplay-Regular",
        "lineHeight": 44,
        "letterSpacing": 0,
        "textCase": "ORIGINAL"
      }
    }
  },
  "units": {
    "radius/card": {
      "compact": 8,
      "regular": 12
    }
  }
}
```

```swift
var campaign = try JSONDecoder().decode(ThemeOverrides.self, from: data)
```

## Override an extension token

Select the [custom family](theme-extensions.md) in the resolver. Typed replacements require an `Encodable` value. Gamma snapshots the values as JSON and checks them against the selected family when applying the batch. If a stop decoded as a colour alias points to a missing token, Gamma rejects the whole batch.

```swift
try campaign.set(Theme.Gradients.BrandAlias.brandHero, modes: [
  "day": .init(stops: [.surfaceBackground, .brandAccent]),
  "night": .init(stops: [.brandAccent, .surfaceBackground]),
])
```

## Handle a rejected batch

A missing token, invalid color or metric, incomplete mode dictionary or unselected family rejects the whole batch. Gamma checks Swift color values when applying the batch, including in Debug builds. The view modifier logs a warning and shows the inherited theme. To keep the last valid batch on a failed refresh, check the candidate before updating your state.

```swift
let candidate = try JSONDecoder().decode(ThemeOverrides.self, from: data)
var modes = ThemeModes()
modes[Theme.Gradients.self] = "day"
_ = try parent.applying(candidate, modes: modes)
activeOverrides = candidate
```

`applying(_:modes:)` returns a derived `RawTheme` or throws `ThemeValidationError`. The parent remains unchanged. Readers still check selected modes and font availability in their own environment.

Next: [Diagnostics](diagnostics.md) · [Token caching](modes.md#token-caching)
