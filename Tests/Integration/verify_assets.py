#!/usr/bin/env python3
"""Verify SwiftPM asset access and, with --simulator-id, incremental SampleApp builds."""

import argparse
import json
from pathlib import Path
import shutil
import subprocess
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
let generated = LocalIcon.iconsThemeSpark
precondition(generated.rawValue == "Icons/theme-spark")
precondition(generated.bundle != .main)
guard let dynamic = LocalIcon(rawValue: generated.rawValue, bundle: generated.bundle) else {
    fatalError("Missing packaged icon")
}
precondition(dynamic == generated && badge(dynamic).size.width == 64)
precondition(LocalIcon(rawValue: generated.rawValue) == nil)
let fallback = LocalIcon(rawValue: "unknown-from-server", bundle: generated.bundle) ?? generated
precondition(badge(fallback).size.width == 64)
precondition(LocalIllustration.tokenFlow.rawValue == "token-flow")
precondition(LocalIllustration.tokenFlow.bundle == generated.bundle)
precondition(LocalIllustration(rawValue: "token-flow", bundle: generated.bundle) == .tokenFlow)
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
    main.write_text(valid.replace("iconsThemeSpark", "themeSpark").replace("Icons/theme-spark", "theme-spark"))
    assert "Loaded artwork" in swift(package, "run", "Client")
    assert "iconsThemeSpark" not in generated.read_text()
    print("PASS: changing a namespace regenerates aliases and preserves image loading", flush=True)


def verify_sample_app(root, simulator_id):
    gamma = Path(__file__).resolve().parents[2]
    # Preserve the project's ../../Gamma package reference without editing the checkout.
    (root / "Gamma").symlink_to(gamma, target_is_directory=True)
    sample = root / "Consumer/SampleApp"
    shutil.copytree(gamma / "SampleApp", sample, ignore=shutil.ignore_patterns("xcuserdata", "build", "DerivedData"))
    derived = root / "DerivedData"

    def build():
        result = subprocess.run([
            "xcodebuildmcp", "simulator", "build",
            "--project-path", sample / "SampleApp.xcodeproj", "--scheme", "SampleApp",
            "--simulator-id", simulator_id, "--derived-data-path", derived,
        ], cwd=sample, text=True, capture_output=True, timeout=300)
        if result.returncode:
            raise RuntimeError(result.stdout + result.stderr)

    icons = sample / "SampleApp/Assets.xcassets/Icons"
    before = icons / "Nested/gamma-before.imageset"
    after = before.with_name("gamma-after.imageset")
    shutil.copytree(icons / "theme-spark.imageset", before)
    build()
    outputs = derived / "Build/Intermediates.noindex/BuildToolPluginIntermediates"
    assets, = outputs.rglob("Gamma+Assets.generated.swift")
    tokens = assets.with_name("Gamma+Tokens.generated.swift")
    original_tokens = tokens.read_bytes()
    assert "gammaBefore" in assets.read_text() and "gammaAfter" not in assets.read_text()

    before.rename(after)
    build()
    renamed = assets.read_text()
    assert "gammaAfter" in renamed and "gammaBefore" not in renamed, "Nested rename left stale aliases"
    print("PASS: incremental SampleApp build replaces the renamed nested image alias", flush=True)

    assets.unlink()
    tokens.unlink()
    build()
    assert assets.read_text() == renamed, "Restored asset aliases differ after the rename"
    assert tokens.read_bytes() == original_tokens, "Restored token aliases differ from the original output"
    print("PASS: incremental SampleApp build restores both deleted plugin outputs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simulator-id", help="Also build SampleApp with xcodebuildmcp for this iOS simulator")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="gamma-assets-") as directory:
        root = Path(directory).resolve()
        verify(root / "SwiftPM")
        if args.simulator_id:
            verify_sample_app(root, args.simulator_id)
