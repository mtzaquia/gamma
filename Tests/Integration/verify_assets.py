#!/usr/bin/env python3
"""Verify public asset access from a separate SwiftPM client on macOS."""

import json
from pathlib import Path
import shutil
import tempfile

from verify_theme_variants import swift


def verify(package):
    gamma = Path(__file__).resolve().parents[2]
    artwork = package / "Sources/Artwork"
    client = package / "Sources/Client"
    client.mkdir(parents=True)
    source = gamma / "SampleApp/SampleApp/Assets.xcassets"
    catalogue = artwork / "Images.xcassets"
    shutil.copytree(source, catalogue, ignore=shutil.ignore_patterns("*.appiconset", "*.colorset"))
    metadata = catalogue / "Icons/Contents.json"
    original = metadata.read_text()
    metadata.write_text(json.dumps({**json.loads(original), "properties": {"provides-namespace": True}}))
    base = artwork / "Base.theme.json"
    night = artwork / "Night.theme.json"
    document = json.loads((gamma / "Tests/GammaTests/Resources/Modifier.theme.json").read_text())
    # Legacy names can coincide with a real image or have no catalogue entry.
    document["assets"] = {"Icons/theme-spark": {}, "json-only": {}}
    document["illustrations"] = {"token-flow": {}}
    base.write_text(json.dumps(document))
    night.write_text(json.dumps({**document, "id": "night"}))
    (artwork / "Artwork.swift").write_text("import Gamma\n")
    (package / "Package.swift").write_text('''// swift-tools-version: 6.3
import PackageDescription
let gamma = Target.Dependency.product(name: "Gamma", package: "Gamma")
let package = Package(
    name: "AssetProbe", platforms: [.macOS(.v14)],
    dependencies: [.package(name: "Gamma", path: GAMMA_PATH)],
    targets: [
        .target(
            name: "Artwork", dependencies: [gamma],
            resources: [.process("Images.xcassets"), .process("Base.theme.json"), .process("Night.theme.json")],
            swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("MemberImportVisibility")],
            plugins: [.plugin(name: "GammaBuildPlugin", package: "Gamma")]
        ),
        .executableTarget(name: "Client", dependencies: ["Artwork", gamma])
    ]
)
'''.replace("GAMMA_PATH", json.dumps(str(gamma))))
    main = client / "main.swift"
    main.write_text('''import AppKit
import Artwork
import Gamma

nonisolated func packagedTheme() throws -> RawTheme { try ThemeResource.base.load() }
let loaded = try await Task.detached { try packagedTheme() }.value
let installed = try ThemeResource.base.load()
precondition(loaded.id == "modifier-resource" && loaded == installed)
nonisolated func badge(_ icon: LocalIcon) -> NSImage { NSImage(resource: icon.resource) }
nonisolated func avatar(_ icon: RemoteIcon) -> URL { icon.url }
let url = URL(string: "https://example.com/avatar.png")!
let icons: [Icon] = [.local(.iconsThemeSpark), .remote(url), .remote(.init(url: url))]
for icon in icons {
    switch icon {
    case .local(let local): precondition(badge(local).size.width == 64)
    case .remote(let remote): precondition(avatar(remote) == url)
    }
}
precondition(NSImage(resource: LocalIllustration.tokenFlow.resource).size.width == 640)
print("Loaded artwork")
''')
    assert "Loaded artwork" in swift(package, "run", "Client")
    generated, = (package / ".build/plugins").rglob("Gamma+Assets.generated.swift")
    output = package / "Assets.swift"
    swift(gamma, "run", "gamma-codegen", "--input", catalogue, "--template", "assets", "--output-file", output)
    assert generated.read_bytes() == output.read_bytes()
    print("PASS: plugin and CLI agree and a separate client loads the packaged theme and both images", flush=True)

    tokens, = (package / ".build/plugins").rglob("Gamma+Tokens.generated.swift")
    swift(gamma, "run", "gamma-codegen", "-i", base, "-i", catalogue, "-i", night, "-t", "both", "-o", package)
    assert (package / "Theme+Tokens.generated.swift").read_bytes() == tokens.read_bytes()
    assert (package / "Theme+Assets.generated.swift").read_bytes() == generated.read_bytes()
    assert "jsonOnly" not in generated.read_text()
    print("PASS: mixed inputs use both theme contracts and only catalogue assets", flush=True)

    valid = main.read_text()
    for call in ["badge(RemoteIcon(url: url))", "avatar(LocalIcon.iconsThemeSpark)",
                 "badge(.tokenFlow)", "Icon.local(LocalIllustration.tokenFlow)",
                 "Icon.remote(RemoteIllustration(url: url))"]:
        main.write_text(valid + f"_ = {call}\n")
        diagnostic = swift(package, "build", fails=True)
        assert call in diagnostic, diagnostic
    print("PASS: component parameters reject incorrect origins and categories", flush=True)

    metadata.write_text(original)
    main.write_text(valid.replace("iconsThemeSpark", "themeSpark"))
    assert "Loaded artwork" in swift(package, "run", "Client")
    assert "iconsThemeSpark" not in generated.read_text()
    print("PASS: changing a namespace regenerates aliases and preserves image loading")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="gamma-assets-") as directory:
        verify(Path(directory).resolve())
