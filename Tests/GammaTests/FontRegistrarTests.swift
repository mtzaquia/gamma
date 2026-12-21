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

import os
import Foundation
import SwiftUI
import Testing
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
@testable import Gamma

@Suite("Font registrar")
struct FontRegistrarTests {
    private let file = URL(fileURLWithPath: "/tmp/Brand-Regular.ttf")

    @Test("Concurrent installations inspect a successful URL once")
    func recurringURL() async {
        let backend = RecordingBackend()
        let registrar = Registrar(backend: backend)
        let url = file
        async let first = registrar.register([url])
        async let second = registrar.register([url, url])
        let results = await (first, second)
        #expect(results.0.isEmpty && results.1.isEmpty)
        #expect(backend.counts.reads == 1)
        #expect(backend.counts.installs == 1)
    }

    @Test("Different URLs with the same faces register only once")
    func duplicateFaces() async {
        let backend = RecordingBackend()
        let registrar = Registrar(backend: backend)
        let issues = await registrar.register([file, URL(fileURLWithPath: "/tmp/second.ttf")])
        #expect(issues.isEmpty)
        #expect(backend.counts.reads == 2)
        #expect(backend.counts.installs == 1)
    }

    @Test("An already available file needs no registration")
    func available() async {
        let backend = RecordingBackend(available: true)
        let issues = await Registrar(backend: backend).register([file])
        #expect(issues.isEmpty)
        #expect(backend.counts.installs == 0)
    }

    @Test("A registration race succeeds only when every required face is now available")
    func race() async {
        let backend = RecordingBackend(outcome: .alreadyRegistered)
        let issues = await Registrar(backend: backend).register([file])
        #expect(issues.isEmpty)
        #expect(backend.counts.installs == 1)
    }

    @Test("A failed collection registration reports the filename and can be retried")
    func failedCollection() async {
        let backend = RecordingBackend(outcome: .partial)
        let registrar = Registrar(backend: backend)
        for _ in 0..<2 {
            let issues = await registrar.register([file])
            #expect(issues.map(\.fileName) == [file.lastPathComponent])
            #expect(issues.first?.reason == "rejected")
        }
        #expect(backend.counts.installs == 2)
    }

    @Test("Unreadable font files are diagnosed")
    func unreadable() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ttf")
        let failures = await Registrar().register([missing])
        #expect(failures.map(\.fileName) == [missing.lastPathComponent])
    }

#if os(macOS)
    @Test("Cancellation cannot leave a registered face behind a cached fallback")
    func cancelledRegistration() async throws {
        let name = "NotoSansArabic-Regular"
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"))
        let token = ThemeFont(
            fontName: name, cascadeFontNames: [], fontSize: 17,
            lineHeight: 22, letterSpacing: 0, textCase: nil, textStyle: .body
        )
        let alreadyAvailable = NSFont(name: name, size: 17) != nil
        let before = token.font(for: .large)
        let task = Task { @MainActor in
            await Registrar.registerFonts(at: [url])
        }
        task.cancel()
        await task.value

        let platform = token.nsFont(for: .large)
        #expect(platform.fontName == name)
        #expect(token.font(for: .large) == Font(platform as CTFont))
        if !alreadyAvailable { #expect(before != token.font(for: .large)) }
    }
#endif

    @Test("The platform backend recognizes installed and unavailable PostScript names")
    func platformAvailabilityUsesNativeFontLookup() {
#if canImport(UIKit)
        let installedName = UIFont.systemFont(ofSize: 12).fontName
#elseif canImport(AppKit)
        let installedName = NSFont.systemFont(ofSize: 12).fontName
#endif
        #expect(ThemeFont.face(named: installedName, size: 12) != nil)
        #expect(ThemeFont.face(named: "Gamma-Definitely-Not-Installed", size: 12) == nil)
        #expect(ThemeFont.face(named: "system", size: 12) == .systemFont(ofSize: 12))
    }

    @Test("Both native and named faces use the same event document")
    func sharedJSON() throws {
        let event = try ThemeResource(fileName: "Event.theme.json", bundle: .module).load()
        let reference = try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
        try event.validate(against: reference, modes: ThemeModes(fonts: .init(primary: "native")))
        try event.validate(against: reference, validatesFontAvailability: false)
    }

#if canImport(UIKit)
    @Test("System body follows the requested size and retains the native family")
    func body() {
        for (size, category) in [(DynamicTypeSize.large, UIContentSizeCategory.large),
                                 (.accessibility3, .accessibilityExtraLarge)] {
            let actual = ThemeFont.fallback.uiFont(for: size)
            let expected = UIFont.preferredFont(forTextStyle: .body, compatibleWith:
                UITraitCollection(preferredContentSizeCategory: category))
            #expect(actual.familyName == expected.familyName)
            #expect(actual.pointSize == expected.pointSize)
        }
    }
#endif
}

nonisolated private final class RecordingBackend: FontRegistrationBackend {
    enum Outcome { case success, alreadyRegistered, partial }
    enum Failure: Error { case rejected }

    private struct State {
        var reads = 0
        var installs = 0
        var available: Set<String> = []
    }

    private let names: Set<String> = ["Brand-Regular", "Brand-Bold"]
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let outcome: Outcome

    var counts: (reads: Int, installs: Int) { state.withLock { ($0.reads, $0.installs) } }

    init(available: Bool = false, outcome: Outcome = .success) {
        self.outcome = outcome
        if available { state.withLock { $0.available = names } }
    }

    func names(in url: URL) throws -> Set<String> {
        state.withLock { $0.reads += 1 }
        return names
    }

    func isAvailable(_ name: String) -> Bool {
        state.withLock { $0.available.contains(name) }
    }

    func install(_ url: URL) throws {
        state.withLock {
            $0.installs += 1
            $0.available = outcome == .partial ? ["Brand-Regular"] : names
        }
        if outcome != .success { throw Failure.rejected }
    }
}
