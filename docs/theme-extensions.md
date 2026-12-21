# Theme extensions

A family such as `gradients` gives a group of tokens the same Swift value type. Gamma handles the token names, groups and modes. The app supplies the value for one mode, selects a mode in its resolver and decides how to render the result.

## Define the JSON family

A custom top-level key holds a dictionary keyed directly by token alias. Every token requires `name`, `group` and a non-empty `modes` dictionary. You can omit `description`, set it to `null` or supply a string.

```json
"gradients": {
  "brand/hero": {
    "name": "Hero",
    "group": "brand",
    "description": "Primary brand gradient",
    "modes": {
      "day": { "stops": ["color/start", "color/end"] },
      "night": { "stops": ["color/end", "color/start"] }
    }
  }
}
```

Mode names and payloads belong to the app. A family may use appearance variants, responsive variants, one fixed `default`, or any other vocabulary its resolver understands.

## Generated API

The build plugin and CLI generate `Theme.Gradients: ThemeExtension` for the nonempty `gradients` dictionary. Add the nested `Value` in the same target as the generated code. In an app that uses main actor isolation by default, mark the value type `nonisolated` so decoding can run off the main actor.

```swift
public extension Theme.Gradients {
  nonisolated struct Value: Codable, Sendable {
    public let stops: [Theme.Alias<Theme.Colors>]
  }
}
```

Each stop decodes from its existing JSON string. Swift code can use generated colour aliases to construct values. Add a public initializer if another module needs to construct the value directly.

For a scalar family, or to reuse a model, a type alias is enough. For example, a `motion` family whose modes are numbers can use the following declaration.

```swift
public extension Theme.Motion {
  typealias Value = Double
}
```

A value must conform to `Decodable` and `Sendable`. Add `Encodable` when constructing typed overrides. Use value types or immutable references. Readers share the decoded family, including any class instances in the values.

The generator creates `Theme.Alias<Theme.Gradients>` accessors for the entire family and a narrower type such as `Theme.Gradients.BrandAlias` for each nonempty group. An ungrouped token has only a family accessor. Multiple bundled variants must expose the same families and aliases. The roots `id`, `defaults`, `colors`, `fonts`, `units`, `assets` and `illustrations` are reserved.

Gamma skips the legacy `assets` and `illustrations` fields when decoding a theme. This also applies to runtime-only families. Use [asset catalogues](code-generation.md#asset-catalogue-rules) for bundled images and [remote references](tokens.md#assets) for URLs.

## Select a mode

Assign a mode on `ThemeModes` to select the family for validation, resolution and overrides. Assigning `nil` removes the selection.

```swift
struct AppModes: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    var modes = ThemeModes()
    modes[Theme.Gradients.self] = context.colorScheme == .dark ? "night" : "day"
    return modes
  }
}

AppRoot().theme(.app, modeResolver: AppModes())
```

## Resolve the selected payload

`theme.resolve(.brandHero)` returns a `Theme.Gradients.Value?` when the alias is unambiguous. Keep rendering and fallback choices in the app. Give the helper a concrete family parameter so dot completion at `theme.gradient(.)` offers gradient tokens across all groups, even when another family uses the same token names.

```swift
extension ThemeProxy {
  func gradient(_ alias: Theme.Alias<Theme.Gradients>) -> LinearGradient {
    renderGradient(resolve(alias))
  }

  func gradient(_ alias: some ThemeTokenAlias<Theme.Gradients>) -> LinearGradient {
    renderGradient(resolve(alias.themeAlias))
  }

  private func renderGradient(_ value: Theme.Gradients.Value?) -> LinearGradient {
    let stops = value?.stops ?? []
    return LinearGradient(
      colors: stops.isEmpty ? [.clear] : stops.map(color),
      startPoint: .top,
      endPoint: .bottom
    )
  }
}
```

```swift
@ThemeReader private var theme

var body: some View {
  Rectangle().fill(theme.gradient(.brandHero))
}
```

The second overload accepts stored aliases, including narrower types such as `Theme.Gradients.BrandAlias`. Gamma aliases already conform to `ThemeTokenAlias`. The `themeAlias` property preserves the original scope so resolution can check its group.

```swift
let brand: Theme.Gradients.BrandAlias = .brandHero
let background = theme.gradient(brand)
```

If you only call the helper with a family alias or shorthand like `.brandHero`, you can omit the second overload. A generic parameter of type `Theme.Alias<Scope>` can lead SourceKit to suggest unrelated tokens even with a family constraint. Use `some ThemeTokenAlias<Theme.Gradients>` alongside the concrete parameter to keep completion focused.

## Validation and failures

An installed theme checks the selected families. A missing selection at a read, unavailable token, missing mode or undecodable payload produces a warning and `nil`. A malformed sibling does not prevent reading another valid token.

For a [full download](tokens.md#server-provided-themes-and-fonts), include every nonempty custom family in every selection. Gamma checks the complete alias contract, token metadata, all mode payloads and coverage of the selected mode names before returning a theme.

```swift
var day = ThemeModes()
day[Theme.Gradients.self] = "day"
var night = day
night[Theme.Gradients.self] = "night"
active = try reference.decodeVariant(from: data, modes: [day, night])
```

A missing family, missing selection or malformed value rejects the entire download. The plugin and CLI check the shared metadata and alias sets. The app supplies the Swift type for each custom value, so Gamma checks its contents at runtime.

In the gradient example, Gamma decodes every stop as `Theme.Alias<Theme.Colors>` and checks that the colour exists. A group-specific alias also has to match its group. A typo in the first night stop of `brand/hero` rejects the download even if you selected only the day mode. Look for `brand/hero.modes.night.stops[0]` in the error. The same check runs when applying an override.

Use `String` for text that carries no token reference. Standalone alias decoding outside a theme still accepts a string. Domain rules such as a minimum number of stops belong in your value’s decoder.

For numeric fields, Gamma uses Foundation’s `Decimal` when possible and falls back to `Double` for wider exponents. Your value type still determines the final precision. If neither type can represent a number, the error identifies the field and any array index, such as `gradients.brand/hero.modes.day.stops[1].position`.

## Runtime-only families

For a family without generated declarations, define the key and value type directly.

```swift
nonisolated enum Durations: ThemeExtension {
  static let key = "durations"
  typealias Value = Double
}
```

Use `modes[Durations.self]` and `Theme.Alias<Durations>(rawValue: "fade")`. Full downloads still require the same aliases in the reference theme.

Next [Theme format](themes.md) · [Mode resolution](modes.md) · [Using tokens](tokens.md)
