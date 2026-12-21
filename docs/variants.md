# Variants and overrides

Choose the smallest change that describes the screen. A different event can replace the whole theme. A highlighted ticket inside that event usually needs only a few token replacements.

| Change | Use | What stays shared |
| --- | --- | --- |
| Appearance, script or width | [Mode resolver](themes.md#choose-modes-in-swift) | One theme with named modes |
| A bundled brand | `.theme(ThemeResource.night)` | One generated alias contract |
| A complete event payload | `reference.decodeVariant(from:)` | The same aliases as the bundled reference |
| A campaign inside one subtree | `.themeOverrides(_:)` | Parent defaults and untouched tokens |

## Switch bundled themes

Bundle [two compatible files](code-generation.md#multiple-themes) and install the chosen resource at a common ancestor.

```swift
import Gamma
import SwiftUI

struct BrandedTicket: View {
  let useNightBrand: Bool

  var body: some View {
    Ticket().theme(useNightBrand ? ThemeResource.night : .app)
  }
}
```

The modifier loads the selected resource synchronously, including on the first render. A missing or malformed bundled file is a configuration error that stops installation. To handle failure yourself, call `try ThemeResource.app.load()` and install the resulting `RawTheme`. You can preload off the main actor. Copies of the resource share the first successful load.

## Download a complete event theme

Keep one bundled reference for the aliases compiled into your app. The server may change the ID, defaults, descriptions and values. It must preserve every family and full key in the contract. Decoding `RawTheme` with `JSONDecoder` alone omits the comparison and selected-mode checks.

This example uses the [starter](App.theme.json) and standard modes. Initialize `reference` with `try ThemeResource.app.load()` at the app boundary. Supply an async loader that returns JSON data for an event. Increment `revision` to refresh the same event.

```swift
import Foundation
import Gamma
import SwiftUI

struct EventTickets: View {
  let reference: RawTheme
  let eventID: String
  let revision: Int
  let fetch: @Sendable (String) async throws -> Data

  @State private var accepted: (eventID: String, theme: RawTheme)?
  @State private var failedEvent: String?

  private struct Request: Equatable {
    let eventID: String
    let revision: Int
  }

  var body: some View {
    let active = accepted.flatMap { $0.eventID == eventID ? $0.theme : nil } ?? reference
    VStack {
      Ticket()
      if failedEvent == eventID {
        Text("Couldn’t refresh the event theme.")
      }
    }
    .theme(active)
    .task(id: Request(eventID: eventID, revision: revision)) {
      failedEvent = nil
      do {
        let data = try await fetch(eventID)
        try Task.checkCancellation()
        let candidate = try reference.decodeVariant(from: data)
        try Task.checkCancellation()
        accepted = (eventID, candidate)
      } catch {
        guard !Task.isCancelled else { return }
        failedEvent = eventID
      }
    }
  }
}
```

A new event shows the bundled theme until its own data passes validation. A failed refresh keeps that event’s last accepted theme. Changing the request cancels the previous task. Check cancellation before publishing even if the network client ignores cancellation. The app’s event ID identifies the request. A new successful decode has a fresh runtime identity even if the JSON `id` stays the same.

For large payloads, move the synchronous decode into a background loader and return the validated `RawTheme`. It is `Sendable`. Display a useful fallback and inspect `ThemeValidationError.issues` for specific failures.

## Validate every selection

For the [responsive example](themes.md#choose-modes-in-swift), both the reference and the download need compact and regular unit values. Validate every selection the resolver can return before publishing.

```swift
func responsiveVariant(_ data: Data, reference: RawTheme) throws -> RawTheme {
  try reference.decodeVariant(
    from: data,
    modes: [ThemeModes(units: "compact"), ThemeModes(units: "regular")]
  )
}
```

Supply at least one selection. Each must include every nonempty [custom family](theme-extensions.md). Include both color names, every primary font and its cascades, and every unit mode the app uses across those selections. For an already decoded candidate, `try candidate.validate(against: reference, modes: selection)` checks one selection per call.

If the event supplies new fonts, download them to stable local files. Pass `validatesFontAvailability: false` to `decodeVariant` while registration is pending. This defers only face availability. Keep the candidate and URLs together in the accepted state and install them with `.theme(candidate, fontURLs: urls)`. Gamma checks selected faces after registration and uses [fallbacks](diagnostics.md#rendering-fallbacks) for any missing faces.

## Override one subtree

Use the original starter’s `default` units here. This batch changes two tokens inside the second ticket. Its sibling continues to read the parent values.

```swift
func campaign() throws -> ThemeOverrides {
  var changes = ThemeOverrides()
  try changes.set(.brandAccent, modes: [
    "light": .init(hex: "#A12649"),
    "dark": .init(hex: "#FF91B7"),
  ])
  try changes.set(.radiusCard, modes: ["default": 20])
  return changes
}

struct TicketPair: View {
  let changes: ThemeOverrides

  var body: some View {
    VStack {
      Ticket()
      Ticket().themeOverrides(changes)
    }
    .theme(.app)
  }
}
```

A batch changes token reads. It leaves inherited text styling in place. Apply the affected alias inside the subtree to see the replacement. The last `set` for an alias wins. Each replacement must supply **all inherited modes**, including extra modes added by a parent override. A group mismatch can throw at `set`. The parent validates token existence, coverage and values when applying the batch.

The equivalent JSON uses family → alias → mode. It omits the token’s name, group and description.

```json
{
  "colors": {
    "brand/accent": {
      "light": { "hex": "#A12649", "alpha": 1 },
      "dark": { "hex": "#FF91B7", "alpha": 1 }
    }
  },
  "units": { "radius/card": { "default": 20 } }
}
```

Decode with `try JSONDecoder().decode(ThemeOverrides.self, from: data)`. A rejected modifier batch warns and leaves the parent intact. To keep the last valid batch on a failed refresh, call `try parent.applying(changes, modes: selection)` before changing state. The result is a derived theme. Include any changed custom families in the selection.

Continue to [custom families](theme-extensions.md) or [diagnostics](diagnostics.md).
