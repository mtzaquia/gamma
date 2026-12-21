# Code generation

The build plugin and `gamma-codegen` share a generator. Choose one per target. The plugin sends the generated Swift directly to the compiler. Use the CLI when you want to check in generated files or own the build step.

## Xcode targets

Link `Gamma`, add [App.theme.json](App.theme.json) to the target’s resources, and attach `GammaBuildPlugin` under **Build Phases → Run Build Tool Plug-ins**. Include any asset catalogues in the same target. In a shared design system, attach the plugin to the module that owns the resources. Clients import that module and `Gamma`.

The plugin searches target inputs and nested folders. It requires at least one file ending exactly in `.theme.json`, even when it finds a catalogue. It writes `Gamma+Tokens.generated.swift` and, for catalogues, `Gamma+Assets.generated.swift` into its work directory. Check the build log for `Generate Gamma tokens aliases` and the generated filename. The files stay out of the project navigator.

## Swift package targets

Use the [package dependency](../README.md#install) and add a target to the manifest. Put the theme at `Sources/Tickets/App.theme.json` alongside the Swift files. For an executable containing the starter’s `@main` app, use `.executableTarget` in place of `.target`.

```swift
.target(
  name: "Tickets",
  dependencies: [.product(name: "Gamma", package: "gamma")],
  resources: [.process("App.theme.json")],
  plugins: [.plugin(name: "GammaBuildPlugin", package: "gamma")]
)
```

Add `.process("Images.xcassets")` if the target has artwork. Generated references use `Bundle.module` in Swift packages and the bundle containing the generated class in apps and frameworks. Clients can use the public declarations without direct access to the owner’s bundle.

## Multiple themes

For a second brand, copy `App.theme.json` to `Night.theme.json` and change the ID and color values. In a package, add both to `resources`. For a copied folder, use `.process("App.theme.json")` and `.copy("Themes")`. A file at `Themes/Variants/Night.theme.json` keeps that relative path inside the bundle.

The plugin passes all variants to a single token generation step. It emits `ThemeResource.app` and `ThemeResource.night` alongside one set of aliases. The generated filename stems must yield distinct Swift members, even across folders.

- Every variant must expose the same full keys and groups in each built-in and nonempty custom family. An empty custom dictionary emits nothing.
- Values, descriptions, defaults and IDs may differ. The app must select modes present in the active theme.
- Moving `spacing/medium` to `radius/medium` in one file fails the build. The diagnostic names the reference, the variant and the missing and extra keys.

## Standalone CLI

From the Gamma package directory, try a single theme with an explicit destination.

```sh
swift run gamma-codegen --input docs/App.theme.json \
  --output-file Generated/Gamma+Tokens.generated.swift
```

For a design system, supply every variant together and each shared catalogue once. Adjust the paths to your project.

```sh
swift run gamma-codegen \
  -i /path/to/App.theme.json \
  -i /path/to/Themes/Variants/Night.theme.json \
  --bundle-root /path/to/Themes \
  -i /path/to/Images.xcassets \
  -t both -o /path/to/Generated
```

| Option | Meaning |
| --- | --- |
| `-i`, `--input` | Repeat for each explicit `.json` theme or `.xcassets` catalogue. Prefix relative paths starting with a dash with `./`. |
| `--bundle-root` | Repeat for each folder copied intact. Still pass each file. Omit for processed top-level resources. |
| `-t`, `--template` | Pick `tokens` (default), `assets` or `both` once. Tokens require JSON and assets require a catalogue. |
| `-o`, `--output` | Output directory for `Theme+Tokens.generated.swift` and/or `Theme+Assets.generated.swift`. Required for `both`. |
| `--output-file` | Exact destination for one template. Choose one output option. |

With `both` and only one kind of input, the CLI warns and skips the missing kind. Its old output stays in place. The CLI renders every requested template before writing, so validation failures preserve existing files. It rejects destinations that overwrite inputs or fall inside a supplied catalogue. Successful runs replace edits to generated files. Remove obsolete outputs yourself and compile the generated sources with the owning target.

## Asset catalogue rules

The generator walks `.imageset` folders recursively. It skips hidden entries and names beginning with `!`. A folder named `Illustration` or `Illustrations`, ignoring case, selects `LocalIllustration`. Other image sets produce `LocalIcon` members.

With **Provides Namespace** enabled on `Actions`, `Actions/close.imageset` becomes `.actionsClose` and looks up `Actions/close`. Without it, the member is `.close` and the lookup name is `close`. Qualified lookup names must be unique across categories. Swift members must be unique within a category.

On `main` after 3.0.0-beta.1, each generated member exposes the lookup name as `rawValue` and the owning `bundle`. Members stay nonoptional and creating them does not load the image. Use a [checked lookup](tokens.md#look-up-an-image-by-name) for names received at runtime. If you commit generated Swift, regenerate asset files with the matching CLI when upgrading from beta.1.

Token keys and asset names become Swift identifiers. Separators start a new word, leading digits gain an underscore and reserved words are escaped. A collision such as `check-in` and `check_in` in the same scope requires a rename.

Continue to [typed images](tokens.md#assets) or [troubleshoot a build](diagnostics.md#missing-generated-members).
