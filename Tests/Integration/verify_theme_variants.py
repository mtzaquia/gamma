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


def verify_text(package):
    # Compile a separate client using the same string extraction as Xcode.
    products = Path(swift(package, "build", "--show-bin-path").strip())
    source = package / "TextClient.swift"
    source.write_text(r'''import SwiftUI
import Gamma

@MainActor func reset(_ view: some View) -> some View { view.font(nil) }

@MainActor func labels(_ name: String, _ token: ThemeFont) -> some View {
    VStack {
        DSText("Title")
        DSText("Hello \(name)")
        DSText("Details", tableName: "Cards", comment: "Card title")
        DSText(verbatim: "Not a key")
        DSText(name)
        DSText(Text(verbatim: name).bold()).font(token)
        Text(verbatim: name).font(.body)
    }.font(nil)
}
''')
    subprocess.run([
        "swiftc", "-swift-version", "6", "-enable-upcoming-feature", "MemberImportVisibility",
        "-I", products, "-I", products / "Modules", "-c", source, "-o", package / "TextClient.o",
        "-emit-localized-strings", "-emit-localized-strings-path", package,
    ], check=True, cwd=package, timeout=120)
    tables = json.loads((package / "TextClient.stringsdata").read_text())["tables"]
    assert {item["key"] for item in tables["Localizable"]} == {"Title", "Hello %@"}, tables
    assert [(item["key"], item["comment"]) for item in tables["Cards"]] == [("Details", "Card title")], tables
    print("PASS: native font resets compile and DSText preserves localized keys, tables and comments", flush=True)


def verify_cli(gamma, package, theme):
    executable = Path(swift(gamma, "build", "--show-bin-path").strip()) / "gamma-codegen"
    catalogue = package / "Protected.xcassets"
    catalogue.mkdir()
    metadata = catalogue / "Contents.json"
    metadata.write_text("{}")
    original = theme.read_bytes()
    link = package / "Alias.swift"
    link.symlink_to(theme)

    def run(*arguments, fails=False):
        result = subprocess.run(
            [executable, "-i", theme, *arguments], cwd=package, text=True, capture_output=True, timeout=15
        )
        assert (result.returncode != 0) == fails, result
        return result.stderr

    for output in (theme, link, metadata, catalogue / "New" / "Output.swift"):
        assert "would overwrite input" in run("-i", catalogue, "--output-file", output, fails=True)
    assert theme.read_bytes() == original and link.is_symlink()
    assert metadata.read_text() == "{}" and not (catalogue / "New").exists()
    print("PASS: CLI rejects source collisions before writing anything", flush=True)

    output = package / "Invalid.swift"
    assert "Missing value" in run("--output-file", "--template", fails=True)
    assert "Unknown template" in run("-t", ",", "--output-file", output, fails=True)
    assert ".xcassets" in run("-t", "assets", "--output-file", output, fails=True)
    assert not output.exists() and not (package / "--template").exists()
    print("PASS: malformed arguments and JSON-only asset requests leave no output", flush=True)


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
        swiftSettings: [.defaultIsolation(MainActor.self), .enableUpcomingFeature("MemberImportVisibility")],
        plugins: [.plugin(name: "GammaBuildPlugin", package: "Gamma")]
    )]
)
'''.replace("GAMMA_PATH", json.dumps(str(gamma))))
    (target / "Views.swift").write_text('''import Gamma
import SwiftUI

public extension Theme.Gradients {
    nonisolated struct Value: Codable, Sendable {
        public let stops: [Theme.Alias<Theme.Colors>]
    }
}

public extension Theme.Motion {
    typealias Value = Double
}

nonisolated func makeGradient() -> Theme.Gradients.Value {
    .init(stops: [.contentText])
}

extension ThemeProxy {
    nonisolated func gradient(_ alias: Theme.Alias<Theme.Gradients>) -> Theme.Gradients.Value? {
        resolve(alias)
    }

    nonisolated func gradient(_ alias: some ThemeTokenAlias<Theme.Gradients>) -> Theme.Gradients.Value? {
        resolve(alias.themeAlias)
    }
}

struct Card: View {
    @ThemeReader private var theme

    var body: some View {
        Text("Card").foregroundStyle(theme.color(.contentText))
            .padding(theme.unit(.spacingDefault))
    }

    func snapshot() -> @Sendable () -> CGFloat {
        { [theme] in theme.unit(.spacingDefault) }
    }
}

nonisolated func readTokens(_ theme: ThemeProxy) {
    // Each family has a brand/hero token. Check both direct and stored forms.
    _ = theme.font(.brandHero)
    _ = theme.unit(.brandHero)
    _ = theme.gradient(.brandHero)
    _ = theme.gradient(.background)
    _ = theme.color(.brandHero)
    let brand: Theme.Gradients.BrandAlias = .brandHero
    _ = theme.gradient(brand)
    let color: Theme.Colors.BrandAlias = .brandHero
    let font: Theme.Fonts.BrandAlias = .brandHero
    let spacing: Theme.Units.SpacingAlias = .spacingDefault
    _ = theme.color(color)
    _ = theme.font(font)
    _ = theme.unit(spacing)
    _ = [color].map(theme.color)
    _ = [font].map(theme.font)
    _ = [spacing].map(theme.unit)
}
''')
    (target / "ThemeValues.swift").write_text('''import Gamma

nonisolated func checkFailure(_ failure: ThemeValidationError, reference: RawTheme) {
    precondition(reference.id == "base")
    precondition(failure.issues.contains { $0.contains("brand/hero.modes.day.stops[0]") })
    precondition(failure.description.contains("missing/colour"))
}

nonisolated func changes() throws -> ThemeOverrides {
    var overrides = ThemeOverrides()
    let accent = Theme.Colors.Value(hex: "#113355")
    let body = Theme.Fonts.Value(fontSize: 16, fontName: "system", lineHeight: 20)
    let gap: Theme.Units.Value = 12
    precondition(accent.hex == "#113355" && accent.alpha == 1)
    precondition(Theme.Colors.Value(hexa: "#113355FF") == accent)
    precondition(body.fontSize == 16 && body.textCase == .original)
    try overrides.set(.contentText, modes: ["light": accent, "dark": .init(hex: "#EEEEEE")])
    try overrides.set(.typographyBody, modes: ["default": body])
    try overrides.set(.brandHero, modes: ["light": .init(hex: "#000000"), "dark": accent])
    try overrides.set(.brandHero, modes: [
        "default": .init(fontSize: 18, fontName: "system", lineHeight: 24, textCase: .upper)
    ])
    try overrides.set(.brandHero, modes: ["default": gap])
    try overrides.set(Theme.Gradients.BrandAlias.brandHero, modes: ["day": makeGradient()])
    try overrides.set(Theme.Alias<Theme.Motion>.duration, modes: ["normal": 0.3])
    return overrides
}
''')
    (target / "main.swift").write_text('''import Foundation
import Gamma

var modes = ThemeModes()
modes[Theme.Gradients.self] = "day"
modes[Theme.Motion.self] = "normal"
let themes: [ThemeResource] = [.base, .light, .night]
let variants = try themes.map { try $0.load() }
precondition(variants.map { $0.id } == ["base", "light", "night"])
let spacing: Theme.Units.SpacingAlias = .spacingDefault
var overrides = try changes()
try overrides.set(spacing, modes: ["default": 24])
for variant in variants {
    try variant.validate(against: variants[0], modes: modes)
    let derived = try variant.applying(overrides, modes: modes)
    precondition(derived != variant)
}
let url = Bundle.module.url(forResource: "Base.theme", withExtension: "json")!
let source = try String(contentsOf: url, encoding: .utf8)
let broken = source.replacingOccurrences(of: #"["content/text"]"#, with: #"["missing/colour"]"#)
do {
    _ = try variants[0].decodeVariant(from: Data(broken.utf8), modes: [modes])
    fatalError("Accepted an unknown gradient stop")
} catch {
    checkFailure(error, reference: variants[0])
}
print("Loaded all variants", spacing.rawValue)
''')
    inputs = [target / "Base.theme.json", themes / "Light.theme.json", themes / "Variants/Night.theme.json"]
    document = json.loads((gamma / "Tests/GammaTests/Resources/Modifier.theme.json").read_text())
    document["colors"]["brand/hero"] = {**document["colors"]["content/text"], "group": "brand"}
    document["fonts"]["brand/hero"] = {**document["fonts"]["typography/body"], "group": "brand"}
    document["units"]["brand/hero"] = {**document["units"]["spacing/default"], "group": "brand"}
    document["gradients"] = {
        "brand/hero": {"name": "Hero", "group": "brand", "modes": {"day": {"stops": ["content/text"]}}},
        "background": {"name": "Background", "group": "", "modes": {"day": {"stops": ["brand/hero"]}}},
    }
    document["motion"] = {"duration": {"name": "Duration", "group": "", "modes": {"normal": 0.2}}}
    for index, path in enumerate(inputs):
        document["id"] = path.name.split(".")[0].lower()
        document["units"]["spacing/default"]["modes"]["default"] = 8 + index
        path.write_text(json.dumps(document))

    output = swift(package, "run", "Probe")
    assert "Loaded all variants spacing/default" in output, output
    print("PASS: import Gamma alone exposes theme values and errors with member visibility enabled", flush=True)
    print("PASS: generated families reject downloaded references to missing colours", flush=True)
    verify_text(package)
    wrong_family = target / "WrongFamily.swift"
    for call in [
        "gradient(.contentText)", "color(.typographyBody)", "font(.spacingDefault)",
        "unit(.contentText)", "unit(Theme.Colors.BrandAlias.brandHero)",
    ]:
        wrong_family.write_text(f"import Gamma\nfunc invalid(_ theme: ThemeProxy) {{ _ = theme.{call} }}\n")
        diagnostic = swift(package, "build", fails=True)
        assert call in diagnostic, diagnostic
    wrong_family.unlink()
    print("PASS: direct and stored aliases retain family restrictions across shared names", flush=True)
    for call in [
        'set(Theme.Colors.BrandAlias.brandHero, modes: ["day": 12])',
        'set(.spacingDefault, modes: ["default": Theme.Colors.Value(hex: "#123456")])',
        'set(Theme.Fonts.BrandAlias.brandHero, modes: ["day": makeGradient()])',
    ]:
        wrong_family.write_text(
            "import Gamma\nfunc invalid(_ batch: inout ThemeOverrides) throws {\n"
            f"    try batch.{call}\n}}\n"
        )
        diagnostic = swift(package, "build", fails=True)
        assert call in diagnostic, diagnostic
    wrong_family.unlink()
    print("PASS: overrides infer mode values and reject mismatched families", flush=True)
    invalid_reader = target / "InvalidReader.swift"
    for statement in ["_ = ThemeProxy()", "_ = ThemeReader(wrappedValue: proxy)", "reader.wrappedValue = proxy"]:
        invalid_reader.write_text(
            "import Gamma\nfunc invalid(_ proxy: ThemeProxy, _ reader: inout ThemeReader) {\n"
            f"    {statement}\n}}\n"
        )
        diagnostic = swift(package, "build", fails=True)
        assert statement in diagnostic, diagnostic
    invalid_reader.unlink()
    print("PASS: views can capture a Sendable snapshot but cannot construct or replace it", flush=True)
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
    verify_cli(gamma, package, inputs[0])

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
