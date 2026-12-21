# Code generation

Gamma generates Swift aliases from `*.theme.json` files and `.xcassets` catalogues. The build plugin invokes the same `gamma-codegen` executable you can run from a terminal. Choose one generation method per target to avoid compiling duplicate declarations.

## Build plugin

Use `GammaBuildPlugin` when generated files should remain build artifacts.

For a Swift package target:

```swift
.target(
  name: "MyFeature",
  dependencies: [
    .product(name: "Gamma", package: "Gamma"),
  ],
  resources: [
    .process("App.theme.json"),
    .process("Assets.xcassets"),
  ],
  plugins: [
    .plugin(name: "GammaBuildPlugin", package: "Gamma"),
  ]
)
```

For an Xcode target, add `GammaBuildPlugin` under **Build Phases → Run Build Tool Plug-ins**.

The plugin recursively discovers files ending exactly in `.theme.json` and directories with an `.xcassets` extension in that target, including inputs inside nested folders. Resource declarations remain necessary for SwiftPM to bundle those inputs at runtime. The plugin writes Swift into its work directory and passes those files directly to the compiler. Generated files do not appear in the project navigator and should not be committed.

If the plug-in does not discover a `*.theme.json` input, it fails the build with the likely filename and target-membership fixes, even when it finds an asset catalogue. A recognized but malformed theme reaches the generator and fails the build with schema diagnostics.

## Multiple themes

The plugin sends every `*.theme.json` file in the target to one token generation step. Gamma emits one `ThemeResource` for each filename and one set of typed aliases shared by every variant.

- All variants must have the same full keys and groups for colors, fonts, units, and each nonempty custom family. An empty custom dictionary generates no declarations.
- Values and descriptions can differ. The app’s resolver must select valid mode names for the active theme.
- Resource names must be distinct after Swift identifier normalization, even in different folders.

For example, `Base.theme.json` and `Night.theme.json` can give `spacing/medium` different values. Moving that key to `radius/medium` in just one file breaks the contract. Gamma reports the reference and variant paths and lists missing and extra aliases by family.

SwiftPM can process a file and copy a folder in the same target.

```swift
resources: [
  .process("Base.theme.json"),
  .copy("Themes"),
]
```

With `Themes/Variants/Night.theme.json` inside the copied folder, the generated references are `ThemeResource.base` and `ThemeResource.night`. Each captures its bundle-relative path and the bundle of the target that compiles the generated file. Include the theme files as resources of that target.

```swift
AppRoot()
  .theme(useNightTheme ? ThemeResource.night : .base)
```

## Standalone CLI

Use the executable for checked-in Swift files or another build system. Run this from the Gamma package directory, adjusting the paths to your project. Pass every variant in the same invocation so Gamma can check the contract.

```sh
swift run gamma-codegen \
  --input /path/to/Base.theme.json \
  --input /path/to/Themes/Variants/Night.theme.json \
  --bundle-root /path/to/Themes \
  --output-file /path/to/Generated/Gamma+Tokens.generated.swift \
  --template tokens
```

A bundle root describes a folder copied intact. Supply each theme file explicitly, including files inside that folder. Omit the root for files processed into the top level of the bundle.

To generate tokens for two variants and assets from their shared catalogue, pass the catalogue once.

```sh
swift run gamma-codegen -i Base.theme.json -i Night.theme.json -i Assets.xcassets -t both -o Generated
```

The CLI accepts explicitly named `.json` files. Use `.theme.json` for files the build plugin should discover. Prefix a relative path that starts with a dash with `./`.

The CLI validates and renders all requested templates before writing. It rejects outputs that would replace an input or write inside an input catalogue, including through symlinks. A validation failure leaves existing outputs in place. Successful runs replace the requested files, including edits. Remove obsolete outputs from the target when you stop generating them.

| Option | Meaning |
| --- | --- |
| `--input`, `-i` | A theme JSON file or `.xcassets` catalogue. Repeat for a theme family or mixed inputs. |
| `--bundle-root` | Directory copied intact into the bundle. Repeat for multiple folders. |
| `--output`, `-o` | Directory for `Theme+Tokens.generated.swift` or `Theme+Assets.generated.swift`. |
| `--output-file` | Exact output path for a single template. |
| `--template`, `-t` | Choose `tokens` (default), `assets`, or `both` once. |

Specify exactly one output option. The `tokens` template requires JSON and `assets` requires a catalogue. With `both`, use an output directory. Gamma routes each input to its template. If you supply only one kind of input, Gamma warns and skips the other template, leaving any previous output for it untouched.

## Generated declarations

| Input | Declaration |
| --- | --- |
| File `Brand Default.theme.json` | `ThemeResource.brandDefault` |
| Color group `text` | `Theme.Colors.TextAlias` |
| Color key `text/primary` | `.textPrimary` on both `Theme.Alias<Theme.Colors>` and `Theme.Colors.TextAlias` |
| Font group `typography` | `Theme.Fonts.TypographyAlias` |
| Font key `typography/body` | `.typographyBody` on both `Theme.Alias<Theme.Fonts>` and `Theme.Fonts.TypographyAlias` |
| Unit group `spacing` | `Theme.Units.SpacingAlias` |
| Unit key `spacing/medium` | `.spacingMedium` on both `Theme.Alias<Theme.Units>` and `Theme.Units.SpacingAlias` |
| Image set `close.imageset` | Icon asset alias `.close` |

Names are normalized into Swift identifiers, leading digits receive an underscore, reserved words are escaped, and raw values are emitted as escaped Swift string literals.

The group becomes the nested alias type name and the complete key becomes the accessor. Grouped tokens generate the same accessor on two scopes: use the family scope for properties and collections that compose tokens from different groups, and use the group scope to restrict a component parameter to one semantic group.

Keeping the group in the member name disambiguates direct family resolution: `theme.unit(.spacingMedium)` and `theme.unit(.sizeMedium)` can coexist. Normalization keeps ASCII letters and digits and treats other characters as separators. For example, `scale/1x-large` in group `scale` becomes `.scale1xLarge`. A name with no ASCII identifier content fails generation.

Generation fails when distinct source names normalize to the same declaration—for example, `foo-bar` and `foo_bar` within one family and group. Accessor and group names may repeat in different family namespaces. Consumer-defined roots also generate typed declarations; see [Theme extensions](theme-extensions.md#generated-api).

A token with an empty `group` is available only through its family scope, such as `Theme.Alias<Theme.Fonts>`. Its single-component key becomes the accessor directly, so key `body` generates `.body`. It does not generate an `UngroupedAlias`, because there is no semantic group for a component parameter to require.

Grouped keys must contain exactly two non-empty components and begin with the exact `group` value. An empty group requires a single-component key. Generation fails instead of silently deriving a different group from the key.

## Asset catalogue rules

The plugin and the CLI generate public members on [local asset types](tokens.md#assets). Each member wraps an `ImageResource` from the target that compiles the generated file. Swift packages use `Bundle.module`. Apps and frameworks use the bundle containing the generated class. Include the catalogue in that target's resources.

- The generator discovers image sets recursively and skips subtrees whose names start with `!`.
- A folder named `Illustration` or `Illustrations`, ignoring case, selects `LocalIllustration`. Other image sets produce `LocalIcon` members.
- Folders with **Provides Namespace** enabled contribute to both the lookup path and the Swift member name. For example, `Actions/close.imageset` becomes `.actionsClose` with the resource name `Actions/close`. Without that setting it becomes `.close` with the name `close`.
- Two image sets with the same qualified resource name conflict even across categories. Enable a folder namespace or rename a set. Distinct resource names must also produce unique Swift members within their category.

Both generation methods use only `.xcassets` catalogues for bundled assets. Gamma ignores the reserved JSON keys `assets` and `illustrations`, so several theme variants can reference the same images without generating duplicate declarations. Create URL references at runtime.

## Troubleshooting Xcode

If aliases are unavailable, verify these in order:

1. The theme filename ends in `.theme.json` and belongs to the consuming target.
2. The JSON belongs to the target’s bundled resources.
3. `GammaBuildPlugin` is attached to that target and Xcode has permission to run it.
4. The build log contains both `Apply build tool plug-in “GammaBuildPlugin”` and `Generated Gamma+Tokens.generated.swift`.
5. If several themes are present, read the generator's contract-drift error before looking for missing Swift members.
6. After changing package-plugin sources while Xcode is open, use **Product → Clean Build Folder** and reopen the project if Xcode kept an old package build plan.

The absence of generated files from the navigator is expected. The absence of the apply or generated lines from the build log is not.

Next: [Diagnostics](diagnostics.md)
