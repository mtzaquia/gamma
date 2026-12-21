# Gamma 3 (unreleased)

## Migrating from 2.x

The theme JSON and generated aliases stay the same. Apps using the standard resolver and the built-in `color(_:)`, `font(_:)`, and `unit(_:)` methods can keep those calls.

`import Gamma` is enough to construct theme values, read `RawTheme` and inspect `ThemeValidationError`, including in targets with member import visibility enabled. Remove any `import GammaSchema` added for those APIs.

Gamma’s `.font(_:)` now takes a nonoptional `ThemeFont`. Calls such as `.font(theme.font(.typographyBody))` stay the same. Unwrap a stored `ThemeFont?` before applying it. SwiftUI handles `.font(nil)` again.

`DSText` now treats literals and interpolations as localization keys, including the table and comment supplied for string catalog extraction. Use `DSText(verbatim:)` for a literal that should stay unchanged. You can also pass an existing SwiftUI `Text` to `DSText`.

`ThemeModes()` selects `light` and `dark` colors, `default` fonts without cascades, and `default` units. Supply just the properties that differ. Selecting a custom mode supplies the family type for validation and overrides.

```swift
struct AppModes: ThemeModeResolving {
  func modes(for context: ThemeModeContext) -> ThemeModes {
    var modes = ThemeModes(
      units: context.horizontalSizeClass == .regular ? "regular" : "compact"
    )
    modes[Theme.Gradients.self] = context.colorScheme == .dark ? "night" : "day"
    return modes
  }
}

AppRoot()
  .theme(.app, modeResolver: AppModes())
```

| Gamma 2 | Gamma 3 |
| --- | --- |
| `modes[Theme.Colors.self]`, `modes[Theme.Fonts.self]`, `modes[Theme.Units.self]` | Read or write `modes.colors`, `modes.fonts`, and `modes.units` directly. Remove optional unwrapping. |
| `ThemeModes(..., extensions: [ThemeModeAssignment(Theme.Gradients.self, mode: "day")])` | Create `var modes = ThemeModes(...)` and assign `modes[Theme.Gradients.self] = "day"`. Assigning `nil` removes the selection. |
| `extensions: [ThemeExtensionRegistration(Theme.Gradients.self)]` | Remove the registration array. Select the family in the resolver. |
| `ThemeExtension.Selection` | Custom selections use `String`. Remove the associated type and any `Selection == String` constraints. Define the mode payload as `Theme.Gradients.Value`. |
| `ThemeExtensionToken` and a custom token wrapper | Regenerate aliases. Replace the wrapper and manual conformance with a nested `Value: Decodable & Sendable` or type alias on the generated family. Use immutable values because readers share decoded instances. |
| Generic helpers using `ThemeExtension` for all families | Use `ThemeTokenFamily` for shared code. Keep `ThemeExtension` for custom families. |
| `theme.resolve(unitAlias)` | Use `theme.unit(unitAlias)`. It returns a nonoptional `CGFloat` with a fallback of `0` in both Debug and Release. `resolve(_:)` accepts only custom families. |

`ThemeModeResolving` now requires `Sendable` and a nonisolated `modes(for:)`. Remove `cacheIdentity`. Read main-actor state in the installing view and pass those values to the resolver. An ordinary value-type resolver with immutable, sendable inputs needs no extra annotations.

See [Mode resolution](docs/modes.md) and [Theme extensions](docs/theme-extensions.md) for complete examples.

## Reading the theme

Keep using `@ThemeReader private var theme` and declaring custom accessors on `ThemeProxy`. The reader now owns all SwiftUI environment observation. Its wrapped value is a read-only, `Sendable` snapshot. Replace direct `ThemeProxy()` construction, manual `update()` calls on the proxy and `ThemeReader(wrappedValue:)` with a reader in the view. Pass its current value to helpers that need a proxy.

## Overrides and downloaded themes

Replace `ThemeOverrides(tokens:)` and `ThemeTokenOverride` with a mutable batch. Replace `WithThemeOverrides` with the view modifier. For alias group errors, catch `ThemeValidationError` in place of `ThemeTokenOverrideError`.

Replace `RawColor.Mode`, `RawFont.Mode` and `RawUnit.Mode` with `Theme.Colors.Value`, `Theme.Fonts.Value` and `Theme.Units.Value`. The token containers are internal. Use `.original`, `.upper` or `.lower` for font casing. Swift initializers default to full opacity, zero letter spacing and original casing. The JSON fields remain required. Invalid Swift color values now reject the override batch through validation in all builds.

```swift
var campaign = ThemeOverrides()
try campaign.set(.radiusCard, modes: ["compact": 8, "regular": 12])

CampaignCard().themeOverrides(campaign)
```

The [override JSON format](docs/overrides.md) stays the same. Each replacement must cover every inherited mode. Invalid replacements reject the entire batch and leave the parent intact. Use `try parent.applying(campaign)` to handle rejection explicitly.

The generator and runtime now share the same alias contract and custom token metadata rules. Custom descriptions accept a string, `null` or an omitted field. When decoding [custom mode values](docs/theme-extensions.md#validation-and-failures), Gamma checks every `Theme.Alias` against its family and group. Missing references reject downloads and overrides. Plain strings keep their existing behaviour.

Custom downloads and overrides preserve Foundation `Decimal` precision. Errors for out-of-range numbers include the nested field and array index. The theme decoder skips the reserved `assets` and `illustrations` fields entirely.

For [complete server themes](docs/tokens.md#server-provided-themes-and-fonts), use `active = try bundledTheme.decodeVariant(from: data)`. If validation throws `ThemeValidationError`, the current theme stays in place. Pass every resolver selection in `modes:`, with all custom families selected in each. For an already decoded theme, `try candidate.validate(against: bundledTheme)` checks one selection.

Missing modes, token resolution failures and font registration failures now produce [warnings and fallbacks](docs/diagnostics.md) in both Debug and Release. Gamma bounds the history of recent checks and warnings. Explicit validation always runs.

## Font registration and rendering

Existing `.theme(..., fontURLs:)` calls continue to work. A bundled resource and a decoded theme each have one overload with a default resolver. Colors and layout apply on the first render. Registration refreshes text in place. Temporary fallback faces and incomplete cascades stay out of the font cache, so cancelling a view cannot leave a stale fallback for later readers.

Use `"fontName": "system"` for the platform default at the token's own size. Existing named faces keep their PostScript identifiers. The fallback for a missing token uses the preferred system body style. See [the shared font format](docs/themes.md#share-a-theme-across-ios-and-android).

Core Text now registers local files by URL. Keep each file in place and unchanged for the lifetime of the process.

## Code generation

Gamma 3 removes `GammaGeneratePlugin` and the `swift package generate-gamma` command. Choose one of these paths for each target.

- Attach `GammaBuildPlugin` to generate aliases at build time. Remove any previously generated source files from the target to avoid duplicate declarations.
- For checked-in sources, run [the standalone CLI](docs/code-generation.md#standalone-cli). Use `--output-file` for an existing filename such as `Generated/Gamma/Gamma+Tokens.generated.swift`. Clean up obsolete files explicitly.

Pass all variants together for contract validation. Generated `ThemeResource.fileName` values now include the bundle-relative path for copied folders. Regenerate checked-in references for nested resources.

The CLI and build plugin now generate local asset aliases exclusively from `.xcassets`. Move any images declared only in the reserved JSON dictionaries `assets` and `illustrations` into a catalogue. Pass each shared catalogue once.

Replace comma-separated template lists with `--template both --output Generated`. The CLI rejects missing values, repeated template or output options, and outputs that would overwrite inputs or write inside a supplied catalogue. Successful runs still overwrite edits to generated files.

## Bundled themes

Regenerate checked-in theme declarations so each resource captures its owning bundle. Replace `.theme(.app, bundle: .module)` with `.theme(.app)` and `try ThemeResource.app.load(from: .module)` with `try ThemeResource.app.load()`. For a custom bundle, pass it once to `ThemeResource(fileName:bundle:)` and retain that value.

Loading can run off the main actor. Explicit loads and SwiftUI installations share the first successful decode of the same resource. Construct a new resource to request a fresh decode. Downloaded themes still use `decodeVariant(from:)`.

## Asset references

Regenerate asset files for Gamma 3. Replace `Theme.IconAlias` with `LocalIcon` and `Theme.AssetAlias<IllustrationAsset>` with `LocalIllustration`. For custom categories, replace `Theme.AssetAlias<Kind>` with `LocalAsset<Kind>`. Use `Image(asset.resource)` in place of `Image(asset.rawValue, bundle: asset.bundle)`. Catalogue namespaces now contribute to the generated member name.

Use `RemoteIcon` or `RemoteIllustration` for URL-only parameters. Components accepting either origin use `Icon` or `Illustration` and receive `.local(.themeSpark)` or `.remote(url)`. See [Assets](docs/tokens.md#assets) for an example.

## Alias completion

`theme.color(.)`, `theme.font(.)` and `theme.unit(.)` give completion a concrete family. Existing calls with stored group aliases continue to work. Custom accessors can use the same [two overloads](docs/theme-extensions.md#resolve-the-selected-payload) to support both forms. The generated aliases and theme JSON stay the same.

## Resolution and caching

- Gamma now interprets hex colors as sRGB on macOS, matching iOS. Check any colors you previously adjusted to compensate for the shift from AppKit's calibrated RGB. The JSON format stays the same.
- Gamma reads units directly and caches dynamic colors by both selected color values. A rejected alias from the wrong group no longer affects valid color reads.
- Gamma caches parsed text styles and concrete fonts separately. Each reader computes one selection per SwiftUI update. Changing the mode policy keeps registration ready when the font URLs stay the same.
- Validation reports empty font cascade names with their index in the resolver output.
