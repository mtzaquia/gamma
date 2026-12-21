# Custom families

Use a custom family when a token has a new value type. A gradient can hold typed color aliases, so a change to the event’s accent color also changes the gradient.

## Add a gradient to the starter

Merge this root property into [App.theme.json](App.theme.json) and every bundled variant. The keys in `stops` already exist in the starter. For this example keep the starter’s standard built-in modes.

```json
{
  "gradients": {
    "brand/hero": {
      "name": "Hero",
      "group": "brand",
      "modes": {
        "light": { "stops": ["brand/accent", "text/primary"] },
        "dark": { "stops": ["text/primary", "brand/accent"] }
      }
    }
  }
}
```

Custom tokens require `name`, `group` and a nonempty `modes` dictionary. The optional `description` accepts a string or `null`. The generator creates `Theme.Gradients`, the family member `.brandHero` and `Theme.Gradients.BrandAlias`. You supply the missing `Value` in the same target.

## Describe and select a mode

```swift
import Foundation
import Gamma
import SwiftUI

public extension Theme.Gradients {
  nonisolated struct Value: Codable, Sendable {
    public let stops: [Theme.Alias<Theme.Colors>]
  }
}

struct GradientModes: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    var modes = ThemeModes()
    modes[Theme.Gradients.self] = context.colorScheme == .dark ? "dark" : "light"
    return modes
  }
}
```

A mode value needs `Decodable & Sendable`. Add `Encodable` for typed overrides, as `Codable` does here. Use immutable values because readers share decoded payloads. Mark the type `nonisolated` in targets using default main-actor isolation. Assigning a string selects the family for reading, validation and overrides. Assigning `nil` removes it.

## Resolve the selected payload

Define the renderer on `ThemeProxy`. The concrete alias parameter gives `theme.gradient(.)` completion for gradients alone. The second overload accepts a stored group alias without discarding its group restriction.

```swift
extension ThemeProxy {
  func gradient(_ alias: Theme.Alias<Theme.Gradients>) -> LinearGradient {
    renderGradient(resolve(alias))
  }

  func gradient(_ alias: some ThemeTokenAlias<Theme.Gradients>) -> LinearGradient {
    renderGradient(resolve(alias.themeAlias))
  }

  private func renderGradient(_ value: Theme.Gradients.Value?) -> LinearGradient {
    let colors = value?.stops.map(color) ?? []
    return LinearGradient(
      colors: colors.isEmpty ? [.clear] : colors,
      startPoint: .leading,
      endPoint: .trailing
    )
  }
}

struct Hero: View {
  @ThemeReader private var theme

  var body: some View {
    Rectangle().fill(theme.gradient(.brandHero)).frame(height: 120)
  }
}
```

Install `Hero().theme(.app, modeResolver: GradientModes())`. Use the same resolver for other screens sharing this theme. The [sample extension](../SampleApp/SampleApp/GradientThemeExtension.swift) also changes the stops with `ThemeOverrides.set(_:modes:)`.

## Validation and failures

The plugin can check the metadata and keys. The app supplies the Swift type, so the app checks actual values. Include every nonempty custom family in **each** selection when [validating a download](variants.md#validate-every-selection).

```swift
func gradientVariant(_ data: Data, reference: RawTheme) throws -> RawTheme {
  var day = ThemeModes()
  day[Theme.Gradients.self] = "light"
  var night = day
  night[Theme.Gradients.self] = "dark"
  return try reference.decodeVariant(from: data, modes: [day, night])
}
```

- Gamma decodes all mode payloads for a selected family. A bad color reference in `gradients.brand/hero.modes.dark.stops[0]` rejects the download even if the current screen is light. The same alias checks run for overrides.
- Use `Theme.Alias<Theme.Colors>` for a color reference, a group alias for a narrower contract, or `String` for ordinary text. Enforce domain rules such as a minimum stop count in your decoder.
- Gamma preserves Foundation `Decimal` precision where possible and uses `Double` for wider exponents. Your value type determines the final precision. An unrepresentable number reports its nested path.
- A direct `resolve(_:)` read returns `nil` for a missing selection, token, mode or unusable value. A malformed sibling does not block a valid token. The renderer above falls back to clear.

## Runtime-only families

When you own the aliases manually, declare the family yourself.

```swift
nonisolated enum Durations: ThemeExtension {
  static let key = "durations"
  typealias Value = Double
}
```

Use `modes[Durations.self] = "default"` and `Theme.Alias<Durations>(rawValue: "fade")`. The reference theme still needs the matching keys. The built-in roots and legacy `assets` and `illustrations` names are reserved.

Continue to [diagnostics](diagnostics.md).
