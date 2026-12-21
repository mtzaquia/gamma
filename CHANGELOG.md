# Unreleased

- Local assets expose their catalogue name as `rawValue` and their owning `bundle`. Use [checked lookups](docs/tokens.md#look-up-an-image-by-name) for server names. A missing image returns `nil`.
- `LocalAsset.init(resource:)` has been removed. Use generated members for known images. Regenerate checked-in asset files with the matching CLI. The build plugin handles this automatically.

# Gamma 3.0.0-beta.1

Gamma 3 lets the same SwiftUI components use a bundled design system, a downloaded event theme or a local override while keeping typed token access.

## Added

- Use `"fontName": "system"` to request the platform face at the token’s size. Pass stable local URLs for named font files and collections.
- Use `--bundle-root` with the CLI for theme folders copied intact into a resource bundle.
- Validate a complete download with `RawTheme.decodeVariant(from:modes:validatesFontAvailability:)`. Check an existing theme with `validate(against:modes:validatesFontAvailability:)`. Inspect `ThemeValidationError.issues` to explain a rejected update.
- Use typed local, remote or mixed image references. Generated local members carry the owning target’s image resource and respect catalogue namespaces.
- Pass an existing SwiftUI `Text` to `DSText` to retain inline formatting.

## Changed

- Readers expose immutable snapshots. Resolvers select modes from the current environment and can run off the main actor. Custom families define the value of one mode.
- Generated theme resources carry their bundle and copied folder path. Copies share the first successful load. Bundled variants and downloaded themes use the same alias contract.
- Scoped overrides replace complete mode dictionaries as one batch. A rejected batch leaves the inherited theme intact.
- Use the build plugin or the standalone CLI. The command plugin is removed. Bundled asset aliases come exclusively from asset catalogues.
- Missing runtime selections and unavailable faces produce warnings and fallbacks in both Debug and Release. Explicit validation still throws.

## Fixed

- Color values now render in sRGB on macOS, matching iOS. A rejected group alias cannot change a valid read in another view.
- Font registration can complete after the first themed frame without leaving a temporary face or partial cascade in the cache.
- `DSText` literals and interpolations follow SwiftUI localization and preserve table names and extraction comments. SwiftUI handles `.font(nil)` again.
- Custom payloads retain decimal precision within Foundation’s supported range. Invalid nested values identify the failing key or index. The CLI protects source inputs and preserves generated files when validation fails.

## Migration notes

Pin [3.0.0-beta.1](README.md#install) with Swift tools 6.3. The deployment targets remain iOS 17, macOS 14 and watchOS 26. Start by regenerating sources, then update resolvers, custom values and component signatures. Standard `@ThemeReader` declarations and `color`, `font` and `unit` call sites can usually stay as they are.

### Build and load resources

| In 2.1.2 | In 3.0.0-beta.1 |
| --- | --- |
| `GammaGeneratePlugin` or `swift package generate-gamma` | Attach `GammaBuildPlugin` or run [gamma-codegen](docs/code-generation.md#standalone-cli). Remove old generated files when moving to the plugin. |
| Comma-separated template list | Use `--template both --output Generated`. Pass all variants and each catalogue once. Use `--output-file` for a single template. |
| Asset names in theme JSON | Put bundled images in `.xcassets`. Gamma ignores the reserved `assets` and `illustrations` fields. |
| `.theme(.app, bundle: .module)` | Regenerate references and use `.theme(.app)`. |
| `ThemeResource.app.load(from: .module)` | Use `try ThemeResource.app.load()`. For a manually owned resource, construct `ThemeResource(fileName:bundle:)` once and retain it. |

### Update readers and modes

- Keep `import Gamma`. Remove direct imports of `GammaSchema`. The public theme and validation types are available through `Gamma`.
- Replace `ThemeProxy()`, manual proxy updates and `ThemeReader(wrappedValue:)` with a reader in the view. Pass its current value to helpers.
- Make `ThemeModeResolving` conformances `Sendable` and `modes(for:)` nonisolated. Remove `cacheIdentity`. Capture settings as immutable inputs.
- Replace built-in type subscripts with `modes.colors`, `modes.fonts` and `modes.units`. Remove optional unwrapping. `ThemeModes()` supplies light/dark colors and default fonts and units.
- Replace `theme.resolve(unitAlias)` with `theme.unit(unitAlias)`. Only custom families use `resolve`.

### Update custom families

Remove `ThemeExtensionRegistration`, `ThemeModeAssignment` and both `extensions:` arrays. Set `modes[Theme.Gradients.self] = "light"` inside the resolver. A custom selection is a string. Assign `nil` to remove it.

Replace `ThemeExtensionToken` wrappers, `Token` and `Selection` declarations with a [nested Value](docs/theme-extensions.md#describe-and-select-a-mode) on the generated marker. It must be `Decodable & Sendable`. Add `Encodable` for typed overrides. Use `ThemeTokenFamily` for generic helpers spanning built-in and custom families. Use `ThemeExtension` for custom families only.

### Update overrides and typography

Replace `WithThemeOverrides`, `ThemeOverrides(tokens:)` and `ThemeTokenOverride` with [a mutable batch and modifier](docs/variants.md#override-one-subtree). Handle `ThemeValidationError` for group mismatches in place of `ThemeTokenOverrideError`. The wire shape remains family → alias → mode. Include all inherited modes.

Use `Theme.Colors.Value`, `Theme.Fonts.Value` and `Theme.Units.Value` in place of `RawColor.Mode`, `RawFont.Mode` and `RawUnit.Mode`. Use `.original`, `.upper` or `.lower` for casing. Swift initializers default to full opacity, zero letter spacing and original case. The JSON fields remain required.

Unwrap optional `ThemeFont` values before applying Gamma’s `.font(_:)`. Use `DSText(verbatim:)` for literal text that should bypass localization. Recheck any color values adjusted to compensate for calibrated RGB on macOS.

### Update asset parameters

Replace `Theme.IconAlias` with `LocalIcon` and `Theme.AssetAlias<IllustrationAsset>` with `LocalIllustration`. Use `LocalAsset<Kind>` for a custom category and `Image(asset.resource)` for display. Check namespaced member names after regeneration.

Use `RemoteIcon` or `RemoteIllustration` for URL-only inputs. Use `Icon` or `Illustration` for [either origin](docs/tokens.md#assets) and pass `.local(.themeSpark)` or `.remote(url)`.

[Full comparison with v2.1.2](https://github.com/mtzaquia/gamma/compare/v2.1.2...v3.0.0-beta.1)
