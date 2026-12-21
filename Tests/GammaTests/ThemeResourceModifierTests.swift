//
//  Copyright (c) 2026 @mtzaquia
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import Foundation
import SwiftUI
import Testing
#if canImport(UIKit)
import CoreText
import UIKit
#endif
@testable import Gamma

private extension ThemeResource {
    nonisolated static let modifier = Self(fileName: "Modifier.theme.json", bundle: .module)
    nonisolated static let alternate = Self(fileName: "Alternate.theme.json", bundle: .module)
}

@Suite("Theme resource modifier")
struct ThemeResourceModifierTests {
    @Test("Resource copies share a decode while fresh handles have independent caches")
    func cacheRetainsIdentity() throws {
        let resource = ThemeResource(fileName: "Modifier.theme.json", bundle: .module)
        let copy = resource
        let first = try resource.load()
        #expect(try copy.load() == first)
        #expect(try resource.load() == first)
        #expect(resource == ThemeResource.modifier)
        #expect(try ThemeResource.modifier.load() != first)
    }

    @Test("Concurrent first loads share one decoded identity off the main actor")
    func concurrentCacheAccess() async throws {
        let resource = ThemeResource(fileName: "Modifier.theme.json", bundle: .module)
        let themes = try await withThrowingTaskGroup(of: RawTheme.self) { group in
            for _ in 0..<64 {
                group.addTask { try resource.load() }
            }
            var results: [RawTheme] = []
            for try await theme in group {
                results.append(theme)
            }
            return results
        }

        let first = try #require(themes.first)
        #expect(themes.count == 64)
        #expect(themes.allSatisfy { $0 == first })
        #expect(try resource.load() == first)
    }

    @Test("The bundle participates in equality and a failed decode can be retried")
    func bundleOwnership() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copiedURL = directory.appendingPathComponent("Copy.bundle")
        try FileManager.default.copyItem(at: Bundle.module.bundleURL, to: copiedURL)
        let copiedBundle = try #require(Bundle(url: copiedURL))
        let equivalentBundle = try #require(Bundle(url: directory.appendingPathComponent("./Copy.bundle")))
        let resource = ThemeResource(fileName: "Modifier.theme.json", bundle: copiedBundle)
        let equivalent = ThemeResource(fileName: resource.fileName, bundle: equivalentBundle)
        #expect(resource == equivalent)
        #expect(Set([resource, equivalent, .modifier]).count == 2)

        let file = try #require(copiedBundle.url(forResource: resource.fileName, withExtension: nil))
        let valid = try Data(contentsOf: file)
        try Data("invalid".utf8).write(to: file)
        #expect(throws: ThemeResourceError.self) { try resource.load() }
        try valid.write(to: file)
        let first = try resource.load()
        #expect(first.id == "modifier-resource")
        #expect(try resource.load() == first)
        #expect(try ThemeResource.modifier.load() != first)
    }

    @Test("A missing bundled file produces a recoverable error")
    func missingResource() {
        let resource = ThemeResource(fileName: "Missing.theme.json", bundle: .module)
        #expect(throws: ThemeResourceError.self) { try resource.load() }
    }

#if canImport(UIKit)
    @Test("A bundled resource resolves real tokens on its first render without awaiting a task")
    func bundledResourceModifier() throws {
        let resource = ThemeResource(fileName: "Modifier.theme.json", bundle: .module)
        var observations: [ResourceObservation] = []
        let view = ResourceUnitProbe { observations.append($0) }
            .theme(resource)

        let window = makeWindow(view)
        defer { window.isHidden = true }
        let first = try #require(observations.first)
        #expect(first.unit == 12)
        #expect(first.colorAlpha == 1)
        #expect(try first.theme == resource.load())
        #expect(!first.fontsPending)
    }

    @Test("Separate installations share a cached RawTheme identity")
    func installationsShareIdentity() throws {
        let resource = ThemeResource(fileName: "Modifier.theme.json", bundle: .module)
        var observations: [ResourceObservation] = []
        let window = makeWindow(VStack {
            ResourceUnitProbe { observations.append($0) }.theme(resource)
            ResourceUnitProbe { observations.append($0) }.theme(resource)
        })
        defer { window.isHidden = true }
        #expect(Set(observations.map(\.identity)).count == 2)
        let first = try #require(observations.first)
        #expect(observations.allSatisfy { $0.theme == first.theme && $0.unit == 12 })
    }

    @Test("Nested resources install their own complete policy on the first render")
    func nestedResourceInstallsPolicyImmediately() throws {
        let inherited = try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
        var observations: [ResourceObservation] = []
        let view = ResourceUnitProbe { observations.append($0) }
            .theme(
                .alternate,
                modeResolver: ResourceModeResolver(alternate: true)
            )
            .environment(\.theme, inherited)
            .environment(\.themeFontsPending, true)
        let window = makeWindow(view)
        defer { window.isHidden = true }
        let first = try #require(observations.first)
        #expect(first.unit == 36)
        #expect(first.colorAlpha == 1)
        #expect(first.extra == 1)
        #expect(!first.fontsPending)
        #expect(observations.allSatisfy { $0.unit == 36 })
    }

    @Test("A scoped override follows same-ID event changes and rejects a bad batch without tearing down state")
    func remoteEventScope() throws {
        let baseline = try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
        let url = try #require(Bundle.module.url(forResource: "Modifier.theme", withExtension: "json"))
        let source = try String(contentsOf: url, encoding: .utf8)
        let replacement = source.replacingOccurrences(of: #""default": 12"#, with: #""default": 42"#)
        var event = try baseline.decodeVariant(from: Data(replacement.utf8))
        #expect(event.id == baseline.id)
        var patch = ThemeOverrides()
        try patch.set(Theme.Alias<Theme.Colors>(rawValue: "content/text"), modes: [
            "light": .init(hex: "#000000", alpha: 0.5),
            "dark": .init(hex: "#FFFFFF", alpha: 0.5),
        ])
        var observations: [ResourceObservation] = []
        func root(_ theme: RawTheme, _ changes: ThemeOverrides) -> some View {
            ResourceUnitProbe { observations.append($0) }.themeOverrides(changes).theme(theme)
        }
        let controller = UIHostingController(rootView: root(baseline, patch))
        let window = makeWindow(controller: controller)
        defer { window.isHidden = true }
        #expect(observations.last?.unit == 12)
        #expect(observations.last?.colorAlpha == 0.5)
        controller.rootView = root(event, patch)
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.last?.unit == 42)
        #expect(observations.last?.colorAlpha == 0.5)
        let invalid = source.replacingOccurrences(of: "spacing/default", with: "spacing/unknown")
        do {
            event = try baseline.decodeVariant(from: Data(invalid.utf8))
            Issue.record("Accepted a broken event refresh")
        } catch {
            #expect(error.description.contains("spacing/default"))
        }
        let count = observations.count
        controller.rootView = root(event, patch)
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.last?.unit == 42)
        #expect(observations.last?.colorAlpha == 0.5)
        #expect(observations.dropFirst(count).allSatisfy { $0.unit == 42 && $0.colorAlpha == 0.5 })

        try patch.set(Theme.Alias<Theme.Units>(rawValue: "spacing/unknown"), modes: ["default": 99])
        controller.rootView = root(event, patch)
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.last?.unit == 42)
        #expect(observations.last?.colorAlpha == 1)
        #expect(Set(observations.map(\.identity)).count == 1)
    }

    @Test("Resource and policy replacements activate in the same update and preserve state")
    func resourceReplacementInstallsPolicyImmediately() throws {
        let model = ResourceSelection()
        var observations: [ResourceObservation] = []
        let controller = UIHostingController(rootView: ResourceSwitchingView(model: model) { observations.append($0) })
        let window = makeWindow(controller: controller)
        defer { window.isHidden = true }
        let first = try #require(observations.first)
        #expect(first.unit == 12)
        let count = observations.count

        model.alternate = true
        controller.rootView = ResourceSwitchingView(model: model) { observations.append($0) }
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.count > count)
        #expect(observations.dropFirst(count).allSatisfy { $0.unit == 36 && $0.extra == 1 })
        #expect(observations.last?.theme != first.theme)
        #expect(Set(observations.map(\.identity)).count == 1)

        // A policy-only change also takes effect without a task or another decode.
        let replacementCount = observations.count
        model.otherUnitMode = true
        controller.rootView = ResourceSwitchingView(model: model) { observations.append($0) }
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.count > replacementCount)
        #expect(observations.dropFirst(replacementCount).allSatisfy { $0.unit == 48 })
        #expect(try observations.last?.theme == ThemeResource.alternate.load())
    }

    @Test("Bundled font registration refreshes once and preserves theme and descendant state")
    func fontRegistrationRefreshesInPlace() async throws {
        let font = UIFont.systemFont(ofSize: 12)
        let coreTextFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        let fontURL = try #require(CTFontCopyAttribute(coreTextFont, kCTFontURLAttribute) as? URL)
        let model = ResourceSelection()
        var observations: [ResourceObservation] = []
        let controller = UIHostingController(rootView: ResourceSwitchingView(
            model: model, fontURLs: [fontURL]
        ) { observations.append($0) })
        let window = makeWindow(controller: controller)
        defer { window.isHidden = true }
        let first = try #require(observations.first)
        #expect(first.unit == 12)
        #expect(first.fontsPending)

        for _ in 0..<100 where observations.last?.fontsPending != false {
            try await Task.sleep(for: .milliseconds(10))
            window.layoutIfNeeded()
        }
        #expect(observations.last?.fontsPending == false)

        // A subsequent body evaluation must not restart the completed task.
        model.renderPass += 1
        controller.rootView = ResourceSwitchingView(model: model, fontURLs: [fontURL]) { observations.append($0) }
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(30))
        window.layoutIfNeeded()
        #expect(observations.last?.renderPass == 1)
        #expect(observations.last?.fontsPending == false)
        #expect(observations.allSatisfy { $0.unit == 12 && $0.theme == first.theme })
        #expect(Set(observations.map(\.identity)).count == 1)
    }

    @Test("Resolver state updates without an explicit cache identity")
    func implicitIdentityChanges() throws {
        var observations: [ResourceObservation] = []
        func root(other: Bool) -> some View {
            ResourceUnitProbe { observations.append($0) }
                .theme(
                    .alternate,
                    modeResolver: ResourceModeResolver(alternate: true, otherUnitMode: other)
                )
        }
        let controller = UIHostingController(rootView: root(other: false))
        let window = makeWindow(controller: controller)
        defer { window.isHidden = true }
        #expect(observations.last?.unit == 36)
        controller.rootView = root(other: true)
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(observations.last?.unit == 48)
        #expect(Set(observations.map(\.identity)).count == 1)
    }

    @Test("Changing only the unit mode keeps registered fonts ready")
    func policyChangesLeaveFontsReady() async throws {
        let font = UIFont.systemFont(ofSize: 12)
        let coreTextFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        let fontURL = try #require(CTFontCopyAttribute(coreTextFont, kCTFontURLAttribute) as? URL)
        let model = ResourceSelection()
        model.alternate = true
        var observations: [ResourceObservation] = []
        func root() -> ResourceSwitchingView {
            ResourceSwitchingView(model: model, fontURLs: [fontURL]) { observations.append($0) }
        }
        let controller = UIHostingController(rootView: root())
        let window = makeWindow(controller: controller)
        defer { window.isHidden = true }
        for _ in 0..<100 where observations.last?.fontsPending != false {
            try await Task.sleep(for: .milliseconds(10))
            window.layoutIfNeeded()
        }
        let first = try #require(observations.last)
        #expect(first.unit == 36)
        #expect(!first.fontsPending)
        let count = observations.count
        model.otherUnitMode = true
        controller.rootView = root()
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        window.layoutIfNeeded()
        #expect(observations.last?.unit == 48)
        #expect(observations.dropFirst(count).allSatisfy { !$0.fontsPending })
        #expect(observations.last?.fontsPending == false)
    }

    private func makeWindow(_ view: some View) -> UIWindow {
        makeWindow(controller: UIHostingController(rootView: view))
    }

    private func makeWindow(controller: UIViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }
#endif
}

#if canImport(UIKit)
private struct ResourceObservation {
    let unit: CGFloat
    let colorAlpha: CGFloat
    let extra: Int?
    let theme: RawTheme
    let identity: UUID
    let fontsPending: Bool
    let renderPass: Int
}

nonisolated private enum ResourceUnitGroup: ThemeTokenGroup {
    typealias Family = Theme.Units
    static let name = "spacing"
}

private typealias ResourceUnitAlias = Theme.Alias<ResourceUnitGroup>

private struct ResourceUnitProbe: View {
    @ThemeReader private var theme
    @State private var identity = UUID()
    @Environment(\.theme) private var rawTheme: RawTheme
    @Environment(\.themeFontsPending) private var fontsPending

    var renderPass = 0
    let onResolve: (ResourceObservation) -> Void

    var body: some View {
        let value = theme.unit(ResourceUnitAlias(rawValue: "spacing/default"))
        let color = UIColor(theme.color(Theme.Alias<Theme.Colors>(rawValue: "content/text")))
        let extra = rawTheme.extensionPayloads[ResourceExtras.key] == nil
            ? nil : theme.resolve(Theme.Alias<ResourceExtras>(rawValue: "extra"))
        onResolve(ResourceObservation(
            unit: value,
            colorAlpha: color.cgColor.alpha,
            extra: extra,
            theme: rawTheme,
            identity: identity,
            fontsPending: fontsPending,
            renderPass: renderPass
        ))
        return Color.clear
    }
}

@Observable private final class ResourceSelection {
    var alternate = false
    var otherUnitMode = false
    var renderPass = 0
}

private struct ResourceSwitchingView: View {
    let model: ResourceSelection
    var fontURLs: [URL] = []
    let onResolve: (ResourceObservation) -> Void

    var body: some View {
        ResourceUnitProbe(renderPass: model.renderPass, onResolve: onResolve)
            .theme(
                model.alternate ? ThemeResource.alternate : .modifier,
                modeResolver: ResourceModeResolver(alternate: model.alternate, otherUnitMode: model.otherUnitMode),
                fontURLs: fontURLs
            )
    }
}

private struct ResourceModeResolver: ThemeModeResolving {
    let alternate: Bool
    var otherUnitMode = false

    func modes(for _: ThemeModeContext) -> ThemeModes {
        guard alternate else { return ThemeModes() }
        var modes = ThemeModes(
            colors: .init(light: "alternate", dark: "alternate"),
            fonts: .init(primary: "alternate"),
            units: otherUnitMode ? "other" : "alternate"
        )
        modes[ResourceExtras.self] = "alternate"
        return modes
    }
}

nonisolated private enum ResourceExtras: ThemeExtension {
    static let key = "resourceExtras"
    typealias Value = Int
}
#endif
