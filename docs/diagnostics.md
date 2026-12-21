# Diagnostics

Start with the point of failure. A build checks the shared alias contract. A download must pass the selected modes and app-defined types. A running view can still request something the active theme cannot supply.

## Missing generated members

1. Confirm the file ends exactly in `.theme.json`, belongs to the target, and is bundled as a resource. In a package, check `resources` in addition to the plugin declaration.
2. Check that `GammaBuildPlugin` runs on the target owning the JSON. Look for `Generated Gamma+Tokens.generated.swift` in the build log. A compiled plugin alone does not confirm generation.
3. Read the first generator error. For a contract mismatch, compare the two paths and the list of missing and extra keys. For a Swift name collision, rename one of the source keys.
4. If the file exists but a client cannot see members, import both `Gamma` and the module compiling those declarations. For a new family, define its nested [Value](theme-extensions.md#describe-and-select-a-mode) in that module.
5. For duplicate declarations, check for old generated Swift files compiled alongside plugin output. After changing plugin sources, clean the build folder and reopen Xcode if it kept an old build plan.

Use the [standalone CLI](code-generation.md#standalone-cli) with the same inputs to isolate generation from target configuration.

## Which operation failed?

| Operation | Failure and recovery |
| --- | --- |
| `try ThemeResource.app.load()` | `ThemeResourceError.notFound` identifies the bundle. `.invalidTheme` carries the underlying error. A failed load can be retried. |
| `.theme(.app)` | A missing or invalid bundled resource triggers a precondition failure. Use the throwing loader to handle errors before installation. |
| `JSONDecoder().decode(RawTheme.self, from: data)` | `DecodingError` covers document structure and built-in value validation. Use the [variant API](variants.md#download-a-complete-event-theme) before installing server data. |
| `decodeVariant` or `validate(against:)` | Inspect `ThemeValidationError.issues`. Keep the last accepted theme. Check all selections, including custom families and cascade modes. |
| `try parent.applying(changes)` | The batch is rejected as a whole. Supply every inherited mode. `.themeOverrides` warns and leaves the parent in place on failure. |
| A reader or font registration | Gamma warns in Debug and Release. The view keeps rendering with the available values. |
| `LocalIcon(rawValue:bundle:)` returns `nil` | Check the [catalogue name and namespace](code-generation.md#asset-catalogue-rules), then the owning bundle. Use a [fallback](tokens.md#look-up-an-image-by-name) for names the installed app lacks. |

For example, `colors.brand/accent.modes.dark.hex` points to the hex string in one mode. `resolver.fonts.cascades[1]` refers to the second entry in the resolver. A path ending in `stops[0]` identifies the first item of a custom array.

## Rendering fallbacks

| Symptom | Check |
| --- | --- |
| Black in light appearance or white in dark | The alias, group and mode for that side. The other side keeps its own value. |
| Preferred system body font | The font token or its selected primary mode is missing. |
| System face at the token’s size | Check the PostScript name, local file URL and registration. The token’s metrics and text case still apply. |
| Missing script coverage | Check cascade order and availability. Gamma uses the remaining faces in order. |
| Zero spacing | Check the unit key, group and selected mode, including when there is no horizontal size class. |
| A custom accessor receives `nil` | Check the family type, selected name, alias and decoded mode. Provide a visual fallback in the accessor. |

If every read falls back, confirm the view is below the installation point. A reader on the view applying `.theme` to its children sees the surrounding environment. Move the read into a child.

## Inspect logs

Set `Gamma.debug = .trace` during app startup in a Debug build. In Console filter by subsystem `eu.lelfe.gamma` and category `Gamma`.

| Level | Extra messages |
| --- | --- |
| `.off` (default) | Warnings only |
| `.normal` | Applied override counts by family |
| `.trace` | Successful validation and registered filenames with PostScript names |

Warning headings are public. Dynamic details and successful operations are private. Gamma remembers up to 128 recent validation selections and 128 warning fingerprints. A repeated warning may reappear after eviction. Explicit validation always runs.

Continue to the [sample scenarios](../SampleApp/README.md) or [implementation map](../CONTEXT.md).
