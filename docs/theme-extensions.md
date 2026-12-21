# Theme extensions

Built-in and custom families share the `ThemeTokenFamily` protocol. Conform your own families to `ThemeExtension`, which adds support for selecting one mode by name and resolving its payload through `ThemeProxy.resolve(_:)`. Your app defines the payload and how to render it.

## Define the JSON family

A custom top-level key holds a dictionary keyed directly by token alias. There is no intermediate `values` object. Every token requires `name`, `group`, and a non-empty `modes` dictionary; `description` is optional.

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

For every non-empty custom family in a build input, Gamma generates a family marker plus one typed alias scope for each non-empty token group:

```swift
public extension Theme {
  nonisolated enum Gradients: Sendable {
    nonisolated public static let key = "gradients"
  }
}

public extension Theme.Alias where Scope == Theme.Gradients {
  @_disfavoredOverload
  static var brandHero: Self {
    Self(rawValue: "brand/hero")
  }
}

public extension Theme.Gradients {
  nonisolated enum BrandGroup: ThemeTokenGroup {
    public typealias Family = Theme.Gradients
    nonisolated public static let name = "brand"
  }

  typealias BrandAlias = Theme.Alias<BrandGroup>
}

public extension Theme.Alias where Scope == Theme.Gradients.BrandGroup {
  static var brandHero: Self {
    Self(rawValue: "brand/hero")
  }
}
```

Accessor and group names may repeat across families because each family owns its namespace. A `Brand` gradient group and a `Brand` color group therefore generate `Theme.Gradients.BrandAlias` and `Theme.Colors.BrandAlias` without colliding.

Grouped tokens receive accessors on both the family scope and their generated group alias. Use `Theme.Alias<Theme.Gradients>` to compose tokens across gradient groups and `Theme.Gradients.BrandAlias` to restrict a component parameter to brand gradients. Both forms are accepted by `ThemeProxy.resolve(_:)` and app-owned helpers constrained to the `Theme.Gradients` family.

Tokens whose `group` is empty receive only a family-scoped accessor on `Theme.Alias<Theme.Gradients>`.

The roots `id`, `defaults`, `colors`, `fonts`, `units`, `assets`, and `illustrations` are reserved. Empty custom dictionaries do not generate declarations. Multiple theme variants in one target must expose the same non-empty custom families and token keys.

## Define the payload

The generator cannot infer the Swift representation of a mode payload. Define it by conforming a token type to `ThemeExtensionToken`, then connect that type to the generated marker:

```swift
nonisolated public struct GradientToken: ThemeExtensionToken {
  nonisolated public struct Mode: Codable, Hashable, Sendable {
    public let stops: [String]

    public init(stops: [String]) {
      self.stops = stops
    }
  }

  public let name: String
  public let group: String
  public let modes: [String: Mode]
}

extension Theme.Gradients: ThemeExtension {
  public typealias Token = GradientToken
}
```

Mark the token type, its protocol-witness properties, and the `Token` typealias public because they satisfy requirements on that public family. A public mode initializer is also needed when other source files construct values by hand. In a main-actor-by-default target, declare the token and mode types `nonisolated` so `Codable` synthesis remains available. `Encodable` is only required when the app constructs typed overrides for this family; decoding and resolution require `Decodable`.

The generated group needs a family that conforms to `ThemeTokenFamily`. Add the `ThemeExtension` conformance in the same target as the generated code.

## Select a mode

Start with the standard built-in selections and use the family type to set the custom mode.

```swift
struct AppThemeModeResolver: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    var modes = ThemeModes()
    modes[Theme.Gradients.self] = context.colorScheme == .dark ? "night" : "day"
    return modes
  }
}
```

Reading the subscript returns the selected name or `nil`. Assigning `nil` removes the selection. Selections are independent for each family type, even if two families use the same JSON key.

## Register the family

Register each family alongside the resolver so Gamma can report a missing selection.

```swift
AppRoot()
  .theme(
    .app,
    modeResolver: AppThemeModeResolver(),
    extensions: [Theme.Gradients.self]
  )
```

The overloads that use `DefaultThemeModeResolver` do not accept registrations because the standard resolver has no custom family selections.

## Resolve the selected payload

`ThemeProxy.resolve(_:)` returns the family-specific `Token.Mode`. Keep the app-owned proxy method focused on conversion and fallback:

```swift
public extension ThemeProxy {
  func gradient<Scope: ThemeAliasScope>(
    _ alias: Theme.Alias<Scope>
  ) -> LinearGradient where Scope.Family == Theme.Gradients {
    guard let mode = resolve(alias) else {
      return LinearGradient(
        colors: [.clear],
        startPoint: .top,
        endPoint: .bottom
      )
    }

    return LinearGradient(
      colors: mode.stops.map {
        color(Theme.Alias<Theme.Colors>(rawValue: $0))
      },
      startPoint: .top,
      endPoint: .bottom
    )
  }
}
```

Keep an app-owned helper generic over its alias scope and constrain only the
family. That accepts either a family alias or any generated group alias while
`ThemeProxy.resolve(_:)` supplies the selected mode payload:

```swift
let familyAlias = Theme.Alias<Theme.Gradients>(rawValue: "background")
let brandAlias: Theme.Gradients.BrandAlias = .brandHero

theme.gradient(familyAlias) // accepted by the generic family resolver
theme.gradient(brandAlias)  // also accepted
```

A component that only permits brand gradients should still use the narrower
type at its own boundary:

```swift
struct HeroBackground: View {
  let gradient: Theme.Gradients.BrandAlias
}
```

Views now use the custom family like a built-in one:

```swift
@ThemeReader private var theme

var body: some View {
  Rectangle()
    .fill(theme.gradient(.brandHero))
}
```

## Validation and failures

During installation, Gamma leaves unregistered top-level keys opaque. Registering a family adds the following checks.

- the root key exists and holds a keyed token dictionary;
- aliases and names are non-empty;
- grouped aliases are exactly `<group>/<name>`, with the first component matching `group`;
- every token contains string `name` and `group` fields plus a non-empty `modes` dictionary;
- the full dictionary decodes as the family's concrete token type;
- the resolver selects a non-empty mode for the family;
- every token contains that selected mode.

Failures join Gamma's consolidated warning and trigger a debug assertion. In release builds, `ThemeProxy.resolve(_:)` returns `nil` for a missing selection, token, mode, or invalid payload; the app-owned proxy method supplies the domain fallback.

## Runtime-only families

Generated aliases come from build inputs. If a family exists only at runtime, declare its marker, aliases and `ThemeExtension` conformance manually. To use [full theme validation](tokens.md#server-provided-themes-and-fonts), include the family's aliases in your reference theme and pass its type in `extensions:`. The comparison rejects additional aliases and unregistered nonempty families.

Next: [Theme format](themes.md) · [Mode resolution](modes.md) · [Using tokens](tokens.md)
