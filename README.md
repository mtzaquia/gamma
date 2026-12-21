# 🌅 Gamma

[![Tests](https://github.com/mtzaquia/gamma/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/mtzaquia/gamma/actions/workflows/tests.yml)
[![Swift 6.3](https://img.shields.io/badge/Swift-6.3-orange.svg)](https://www.swift.org/)
[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-blue.svg)](https://github.com/mtzaquia/gamma/blob/main/Package.swift)
[![watchOS 26+](https://img.shields.io/badge/watchOS-26%2B-blue.svg)](https://github.com/mtzaquia/gamma/blob/main/Package.swift)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue.svg)](https://github.com/mtzaquia/gamma/blob/main/Package.swift)
![Class A](https://img.shields.io/badge/class-A-gold)

<a href="https://www.buymeacoffee.com/mtzaquia" target="_blank"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me a Coffee" style="height: 30px !important;" ></a>

Gamma turns JSON design tokens into a typed SwiftUI API. Give a view the name of a color, font or measurement. The installed theme supplies its value, and a resolver chooses the right mode for the view’s environment.

```swift
DSText("Doors open at 7")
  .font(theme.font(.typographyBody))
  .foregroundStyle(theme.color(.brandAccent))
  .padding(theme.unit(.spacingMedium))
```

- Share one set of components across bundled brands and downloaded event themes.
- Adapt typography to writing direction, spacing to size class and colors to appearance.
- Restrict a component to a token group, such as spacing, or an image source, such as local icons.
- Add a family like gradients and keep its aliases available in code completion.

## Install

**Gamma 3.0.0-beta.2** requires Swift tools 6.3 and supports iOS 17+, macOS 14+ and watchOS 26+. For an existing app, see the [2.1.2 guide](https://github.com/mtzaquia/gamma/tree/v2.1.2) or [migrate to Gamma 3](CHANGELOG.md#migration-notes).

In Xcode, add `https://github.com/mtzaquia/gamma.git` with the exact version `3.0.0-beta.2`. Link the `Gamma` product to the target that owns your design system. In Swift Package Manager, use this dependency and [configure the target](docs/code-generation.md#swift-package-targets).

```swift
dependencies: [
  .package(url: "https://github.com/mtzaquia/gamma.git", exact: "3.0.0-beta.2"),
]
```

## Five-minute start

1. Copy [App.theme.json](docs/App.theme.json) into the app. Keep the filename and enable target membership. It uses the system font and needs no additional resources.
2. On the same target, add `GammaBuildPlugin` under **Build Phases → Run Build Tool Plug-ins**. Build once. The plugin generates `ThemeResource.app` from the filename and Swift members from the token keys.
3. In a new SwiftUI app, replace the app entry point with this example. In an existing app, put `.theme(.app)` on the view that contains your screens.

```swift
import Gamma
import SwiftUI

@main
struct FestivalApp: App {
  var body: some Scene {
    WindowGroup {
      Ticket().theme(.app)
    }
  }
}

struct Ticket: View {
  @ThemeReader private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: theme.unit(.spacingMedium)) {
      DSText("Friday · Main stage")
      DSText("Doors open at 7")
        .foregroundStyle(theme.color(.brandAccent))
    }
    .padding(theme.unit(.spacingMedium))
    .background(.thinMaterial, in: .rect(cornerRadius: theme.unit(.radiusCard)))
  }
}
```

Switch appearance. The first line inherits the theme’s default text color and font. The second follows the two values of `brand/accent`. Change `spacing/medium` in the file and rebuild to change both the gap and padding.

## Documentation

| I want to… | Read |
| --- | --- |
| Define tokens and choose modes for a view | [Theme format and modes](docs/themes.md) |
| Configure a package, generate checked-in Swift or bundle several themes | [Code generation](docs/code-generation.md) |
| Build typed components or register fonts | [Using tokens and assets](docs/tokens.md) |
| Display local or remote images and handle unknown icon names | [Choosing an image source](docs/tokens.md#assets) |
| Switch brands, download a complete theme or override a subtree | [Variants and overrides](docs/variants.md) |
| Add gradients with typed color references | [Custom families](docs/theme-extensions.md) |
| Investigate missing aliases, validation errors or fallbacks | [Diagnostics](docs/diagnostics.md) |

For a map of the implementation, read [CONTEXT.md](CONTEXT.md). Coding assistants can start with [llms.txt](llms.txt).

## Sample app

Open [SampleApp.xcodeproj](SampleApp/SampleApp.xcodeproj) and run `SampleApp`. The [five scenarios](SampleApp/README.md) show how the same components respond to changes in appearance, writing direction, Dynamic Type, width, overrides and artwork.

## License

Copyright (c) 2026 @mtzaquia

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
