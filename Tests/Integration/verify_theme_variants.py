#!/usr/bin/env python3
"""Exercise the build plugin and standalone CLI against the same SwiftPM consumer."""

import json
from pathlib import Path
import subprocess
import tempfile


def swift(directory, *arguments, fails=False):
    result = subprocess.run(
        ["swift", *arguments], cwd=directory, text=True, capture_output=True, timeout=240
    )
    output = result.stdout + result.stderr
    if (result.returncode != 0) != fails:
        raise RuntimeError(output)
    return output


def verify(package):
    gamma = Path(__file__).resolve().parents[2]
    target = package / "Sources/Probe"
    themes = target / "Themes"
    (themes / "Variants").mkdir(parents=True)
    (package / "Package.swift").write_text('''// swift-tools-version: 6.3
import PackageDescription
let package = Package(
    name: "Consumer",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "Gamma", path: GAMMA_PATH)],
    targets: [.executableTarget(
        name: "Probe",
        dependencies: [.product(name: "Gamma", package: "Gamma")],
        resources: [.process("Base.theme.json"), .copy("Themes")],
        plugins: [.plugin(name: "GammaBuildPlugin", package: "Gamma")]
    )]
)
'''.replace("GAMMA_PATH", json.dumps(str(gamma))))
    (target / "main.swift").write_text('''import Foundation
import Gamma

let themes: [ThemeResource] = [.base, .light, .night]
let variants = try themes.map { try $0.load(from: .module) }
precondition(variants.map { $0.id } == ["base", "light", "night"])
let spacing: Theme.Units.SpacingAlias = .spacingDefault
var overrides = ThemeOverrides()
try overrides.set(spacing, modes: ["default": 24])
for variant in variants {
    try variant.validate(against: variants[0])
    let derived = try variant.applying(overrides)
    precondition(derived != variant)
}
print("Loaded all variants", spacing.rawValue)
''')
    inputs = [target / "Base.theme.json", themes / "Light.theme.json", themes / "Variants/Night.theme.json"]
    document = json.loads((gamma / "Tests/GammaTests/Resources/Modifier.theme.json").read_text())
    for index, path in enumerate(inputs):
        document["id"] = path.name.split(".")[0].lower()
        document["units"]["spacing/default"]["modes"]["default"] = 8 + index
        path.write_text(json.dumps(document))

    output = swift(package, "run", "Probe")
    assert "Loaded all variants spacing/default" in output, output
    generated, = (package / ".build").rglob("Gamma+Tokens.generated.swift")
    source = generated.read_bytes()
    destination = package / "Tokens.swift"
    destination.write_text("// Previous output with user edits\n")
    cli = ["run", "gamma-codegen", "--output-file", destination, "--bundle-root", themes]
    for path in reversed(inputs):
        cli.extend(["--input", path])
    swift(gamma, *cli)
    assert destination.read_bytes() == source, "CLI and build plugin produced different declarations"
    print("PASS: plugin and CLI agree and all three bundled themes load", flush=True)

    # Drift in the last file must invalidate an incremental build.
    night = inputs[-1]
    original = night.read_bytes()
    document["units"]["spacing/nightOnly"] = document["units"]["spacing/default"]
    night.write_text(json.dumps(document))
    for diagnostic in (swift(package, "build", fails=True), swift(gamma, *cli, fails=True)):
        for fragment in ("Base.theme.json", "Night.theme.json", "spacing/nightOnly"):
            assert fragment in diagnostic, diagnostic
    assert destination.read_bytes() == source, "Invalid variants replaced valid output"
    print("PASS: plugin and CLI reject drift in the third theme", flush=True)

    night.write_bytes(original)
    swift(package, "build")
    extra = night.with_name("Extra.theme.json")
    extra.write_bytes(original)
    swift(package, "build")
    assert "static let extra" in generated.read_text(), "Missing newly copied variant"
    extra.unlink()
    swift(package, "build")
    assert generated.read_bytes() == source, "Stale resource after removing a variant"
    print("PASS: adding and removing a copied variant updates the generated resources")

    # An asset error must leave the preceding token template untouched.
    catalogue = package / "Assets.xcassets"
    for group in ("One", "Two"):
        (catalogue / group / "Same.imageset").mkdir(parents=True)
    tokens = package / "Theme+Tokens.generated.swift"
    tokens.write_text("// Previous token output\n")
    diagnostic = swift(
        gamma, "run", "gamma-codegen", "--input", inputs[0], "--input", catalogue,
        "--template", "both", "--output", package, fails=True,
    )
    assert "Duplicate asset basename" in diagnostic, diagnostic
    assert tokens.read_text() == "// Previous token output\n"
    print("PASS: a failed second template preserves the previous token output")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="gamma-variants-") as directory:
        verify(Path(directory).resolve())
