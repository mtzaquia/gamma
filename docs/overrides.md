# Overrides

Use `.themeOverrides(_:)` to change the tokens read by one subtree. Siblings and ancestors keep their original values. To change the defaults and tokens for a whole event, [validate and install a complete theme](tokens.md#server-provided-themes-and-fonts).

## Build a batch

Prepare a batch outside the view body. Each alias determines the type of its mode values. The last call for a given alias wins.

```swift
var campaign = ThemeOverrides()
try campaign.set(.brandAccent, modes: [
  "day": .init(hex: "#D63F77", alpha: 1),
  "night": .init(hex: "#FF82AD", alpha: 1),
])
try campaign.set(.radiusCard, modes: ["compact": 8, "regular": 12])
```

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

Register the [custom family](theme-extensions.md) at installation. Swift replacements require an `Encodable` mode. Gamma snapshots those values as JSON and checks them against the registered token type when applying the batch.

```swift
try campaign.set(Theme.Gradients.BrandAlias.brandHero, modes: [
  "day": GradientToken.Mode(stops: ["surface/background", "brand/accent"]),
  "night": GradientToken.Mode(stops: ["brand/accent", "surface/background"]),
])
```

## Handle a rejected batch

A missing token, invalid metric, incomplete mode dictionary or unregistered family rejects the whole batch. The view modifier logs a warning and shows the inherited theme. To keep the last valid batch on a failed refresh, check the candidate before updating your state.

```swift
let candidate = try JSONDecoder().decode(ThemeOverrides.self, from: data)
_ = try parent.applying(candidate, extensions: [Theme.Gradients.self])
activeOverrides = candidate
```

`applying(_:extensions:)` returns a derived `RawTheme` or throws `ThemeValidationError`. The parent remains unchanged. Readers still check selected modes and font availability in their own environment.

Next: [Diagnostics](diagnostics.md) · [Token caching](modes.md#token-caching)
