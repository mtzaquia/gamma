# How Gamma resolves a theme

A ticket calls `theme.color(.brandAccent)`. The build gives that member a type and the string `brand/accent`. A reader supplies the theme and modes. The color follows the selected light and dark values, even when the ticket belongs to a different event than the last one displayed.

## What owns each decision?

| Owner | Decision |
| --- | --- |
| Design system | Which families, groups and keys components may use |
| Resource target | Which files ship together and which bundle owns their generated references |
| App | Which event to display, when to accept a download, where to store fonts and how modes map to the environment |
| SwiftUI subtree | Which theme, overrides, appearance, direction and width reach this reader |
| Component | Which aliases, groups or image sources its parameters accept |

The [starter](docs/App.theme.json) is sufficient for the [README](README.md#five-minute-start). The [sample](SampleApp/README.md) adds custom gradients, responsive layout and script-specific fonts.

## Follow one key through the build

1. [GammaBuildPlugin](Plugins/GammaBuildPlugin/plugin.swift) discovers the target’s themes and catalogues. It passes all themes to one command and catalogues to another. The [CLI](Sources/gamma-codegen/Command.swift) also accepts both kinds in one invocation.
2. [RawTheme and ThemeContract](Sources/GammaSchema/ThemeSchema.swift) associate each full key with its family, group and description. A valid grouped key already contains its exact group. The generator and the runtime compare the same alias sets. Values and descriptions can differ.
3. [CodeGenerator](Sources/GammaCodegenCore/CodeGenerator.swift) emits `.brandAccent` for the color family and the brand group. It also emits one `ThemeResource` per file. A consumer importing the design system can use those public members.
4. [Theme.Alias](Sources/Gamma/Alias.swift) carries the key and scope. The compiler checks the family and group of generated call sites. Runtime checks still matter because a raw or decoded alias can contain any string.

A catalogue is independent of the selected theme. [LocalAsset](Sources/Gamma/Asset.swift) stores the catalogue name and owning bundle. Both participate in equality and hashing. Generated members use `init(uncheckedName:bundle:)` to avoid loading images during construction. Runtime names use the failable `init(rawValue:bundle:)`, which checks image availability without inferring the catalogue category. A remote asset stores a URL.

## Follow one key through a view update

[ThemeResource](Sources/Gamma/ThemeResource.swift) knows its bundle-relative path. Copies share a lock and the first successful decode. A separately constructed resource has its own cache, even when it compares equal by bundle and filename. A failed read can be retried.

[The installation modifiers](Sources/Gamma/Modifiers/ThemeModifier.swift) put a `RawTheme` and resolver into the environment, apply the default font and foreground, and start any font work. Installation of a bundled resource is synchronous. The subtree sees the theme on its first evaluation.

[ThemeReader](Sources/Gamma/Utils/ThemeReader.swift) samples the local appearance, layout direction and optional horizontal size class. It calls [the resolver](Sources/Gamma/ThemeModeResolver.swift) once per reader update and publishes a new immutable [ThemeProxy](Sources/Gamma/ThemeProxy.swift). Readers in different subtrees can disagree about modes. A captured proxy keeps its previous selection.

The proxy checks the key and group before looking up the selected values. For `brand/accent`, iOS and macOS package two sides into one dynamic color. watchOS uses the current side. Units read one number. Fonts carry metrics and face names until the caller supplies a Dynamic Type size.

## Three ways values change

| Operation | Identity and validation |
| --- | --- |
| Switch bundled resources | Each resource keeps its own decoded instance. `.theme` installs the new defaults in the same update. |
| Accept a [complete download](docs/variants.md#download-a-complete-event-theme) | A new decode gets a fresh instance ID even if the producer reuses `id`. Validate against the bundled contract before updating app state. The previous theme stays usable. |
| Apply [overrides](Sources/Gamma/ThemeOverrides.swift) | A derived value keeps the instance ID and combines the parent’s override fingerprint with the batch. The batch replaces entire mode dictionaries. A failure leaves the parent unchanged. Inherited text styling stays in place. |

[ThemeValidation](Sources/Gamma/Utils/ThemeValidation.swift) checks selections, available faces and custom families. The explicit download API always checks. Reader diagnostics use bounded histories to suppress repeat work and messages. Failure handling depends on the boundary. See [diagnostics](docs/diagnostics.md).

## What can be reused?

- Parsed sRGB values live on the color modes. The dynamic color cache uses both sides, including alpha. Font and unit results cannot change that key.
- [ThemeFont](Sources/Gamma/ThemeFont.swift) keys resolved fonts by primary face, ordered cascades, size, style and Dynamic Type size. Incomplete results stay out of the cache. [Registrar](Sources/Gamma/Utils/Registrar.swift) serializes process-wide registration. Finishing registration refreshes text without replacing the subtree.
- A [custom family](Sources/Gamma/ThemeExtension.swift) decodes into the app’s `Value` type using the owning contract to check nested aliases. Each payload retains a typed view per requested type. Concurrent first reads can perform duplicate decode work and share the first published result. Replacing that family creates a new payload. Other families keep theirs.
- [BoundedCache](Sources/Gamma/Utils/BoundedCache.swift) limits shared lookups. A downloaded theme’s string ID alone never identifies its resolved values.

## Where to verify a change

| Behavior | Evidence |
| --- | --- |
| Generated names, collisions and template routing | [Generator suite](Tests/GammaCodegenTests/CodeGeneratorTests.swift) and [plugin consumer](Tests/Integration/verify_theme_variants.py) |
| Module visibility, asset ownership and origin restrictions | [Public API](Tests/GammaTests/PublicAPIContractTests.swift) and [separate asset client](Tests/Integration/verify_assets.py) |
| Local mode changes and captured snapshots | [Reader lifecycle](Tests/GammaTests/ThemeReaderLifecycleTests.swift) and [token resolution](Tests/GammaTests/TokenResolutionTests.swift) |
| Failed downloads, overrides and custom references | [Remote themes](Tests/GammaTests/RemoteThemeTests.swift), [overrides](Tests/GammaTests/ThemeOverridesTests.swift) and [extensions](Tests/GammaTests/ThemeExtensionTests.swift) |
| First-frame colors and script changes | [iOS rendering tests](Tests/GammaTests/FontFirstFrameTests.swift) and [sample UI tests](SampleApp/SampleAppUITests/SampleAppUITests.swift) |

Run these from the package root on macOS.

```sh
swift test
swift test -c release
python3 -B Tests/Integration/verify_theme_variants.py
python3 -B Tests/Integration/verify_assets.py
```

To include Xcode incremental builds in the asset suite, pick an iOS simulator from `xcodebuildmcp simulator list` and run the following command with its ID.

```sh
python3 -B Tests/Integration/verify_assets.py --simulator-id "$SIMULATOR_ID"
```

The test uses a temporary copy of SampleApp and one DerivedData directory for three builds. It checks that renaming a nested image set replaces the old alias and that deleting both generated Swift files causes Xcode to restore them on the next build.

For UIKit behavior, run `Gamma-Package` on an iOS simulator. Run `SampleAppUITests` from [the sample project](SampleApp/SampleApp.xcodeproj) for the five interactive scenarios. Check watchOS separately when changing a platform-specific path.
