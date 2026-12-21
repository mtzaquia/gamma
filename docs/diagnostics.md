# Diagnostics

## Validate before publication

For [full server themes](tokens.md#server-provided-themes-and-fonts), keep a bundled reference that matches your generated aliases. Start each event with that reference or a known good theme for that event.

```swift
do {
  active = try reference.decodeVariant(from: data)
} catch {
  // A failed refresh leaves active unchanged.
  report(error.issues)
}
```

The example uses the standard modes. Pass every selection your resolver can return in `modes:`, including each custom family in every selection. The call throws `ThemeValidationError` before publication if the JSON, schema, aliases, custom tokens, modes or selected fonts fail validation. Treat the details as developer diagnostics. They can contain values from the payload.

Direct `JSONDecoder` use still throws `DecodingError` for structural failures and invalid built-in values. A structural failure identifies its coding path. Semantic checks collect broken defaults, metadata, colour values, font metrics and units in one report. For an already decoded theme, `try candidate.validate(against: reference)` checks compatibility with one selection.

For [scoped overrides](overrides.md), `try parent.applying(changes)` checks the whole batch. A failed batch passed directly to `.themeOverrides(_:)` logs an `[override] rejected` warning and leaves the inherited theme intact.

## Font registration

`.theme(..., fontURLs:)` checks supplied files asynchronously after mounting the content. Gamma consolidates unreadable files, missing PostScript names and Core Text registration errors into one warning. If another registration finishes concurrently, Gamma accepts the result only when all required faces are available.

At `.trace`, successful registration logs include both the filename and the discovered PostScript name. This makes it possible to compare the file with the theme's `fontName` without introducing a separate font manifest.

Use `"fontName": "system"` for the platform default at the token's size. A named face already installed or registered by the app needs no entry in `fontURLs`. Use the face's PostScript name, which can differ from the filename.

When new files need registration, pass `validatesFontAvailability: false` to defer only the face check. Gamma applies the theme immediately and checks primary and cascade faces once registration finishes. A failed registration leaves the new colours and layout in place and uses font fallbacks.

## Resolver validation

The root `.theme(...)` modifier checks the selected modes during installation. A reader can later encounter a selection the app omitted from its download checks. Gamma logs a warning and keeps rendering in Debug and Release.

Gamma remembers the 128 most recent validation keys, including the theme instance, overrides, selected modes, selected families and font readiness. It separately remembers 128 recent warning fingerprints. Repeated reads refresh recency. An evicted warning can appear again. Explicit download checks always run.

## Resolution fallbacks

| Failure | Fallback |
| --- | --- |
| Missing or invalid color side | Black in light appearance, white in dark appearance. |
| Missing font token or primary mode | Preferred system body font. |
| Unavailable named primary face | System face at the token's scaled size, retaining the token's line height, spacing and text case. |
| Unavailable cascade face | The remaining available cascades in their original order. |
| Missing unit token or mode | `0`. |

These fallbacks keep the screen usable while you correct the reported problem.

Consumer-defined families have additional installation checks and app-owned fallbacks; see [Theme extensions](theme-extensions.md#validation-and-failures).

## Optional debug logs

Set `Gamma.debug` during app startup to inspect successful operations in debug builds.

```swift
@main
struct ExampleApp: App {
  init() {
    Gamma.debug = .trace
  }

  var body: some Scene {
    WindowGroup { ContentView() }
  }
}
```

| Level | Output |
| --- | --- |
| `.off` | No optional success logs. Validation warnings still appear. |
| `.normal` | Theme override activity. |
| `.trace` | Normal logs plus successful theme validation and font registration. |

Logs use the `eu.lelfe.gamma` subsystem and `Gamma` category. Warning headings are public. Dynamic details and optional success messages use private logging.
Override success logs contain family token counts, including one combined count
for extension tokens. They do not include token keys or mode payload values.
At `.trace`, a validated override subtree is logged as `[override] ✓ validated`
so it is distinct from base-theme validation.

Next: [Getting started](getting-started.md)
