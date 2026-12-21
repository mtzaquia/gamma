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
import Testing

@testable import Gamma

@Suite("Server themes")
struct RemoteThemeTests {
    private let source: String
    private let reference: RawTheme

    init() throws {
        let url = try #require(Bundle.module.url(forResource: "Modifier.theme", withExtension: "json"))
        source = try String(contentsOf: url, encoding: .utf8)
        reference = try ThemeResource(fileName: "Modifier.theme.json", bundle: .module).load()
    }

    @Test("Invalid refreshes preserve the last accepted payload and report useful paths")
    func rejectedRefresh() throws {
        let good = source.replacingOccurrences(of: #""default": 12"#, with: #""default": 42"#)
        let previous = try reference.decodeVariant(from: Data(good.utf8))
        var active = previous
        let broken = source.replacingOccurrences(of: "#111111", with: "invalid")
            .replacingOccurrences(of: #""lineHeight": 20"#, with: #""lineHeight": -8"#)
        let cases: [(String, [String])] = [
            ("{", []),
            (source.replacingOccurrences(of: #""fontSize": 16"#, with: #""fontSize": []"#), ["fontSize"]),
            (broken, ["colors.content/text.modes.light.hex", "fonts.typography/body.modes.default.lineHeight"]),
            (source.replacingOccurrences(of: "spacing/default", with: "spacing/other"), ["spacing/default", "spacing/other"]),
            (source.replacingOccurrences(of: "Helvetica", with: "GammaMissingFace"), ["fontName"]),
        ]
        for (invalid, paths) in cases {
            do {
                active = try reference.decodeVariant(from: Data(invalid.utf8))
                Issue.record("Accepted an invalid theme")
            } catch {
                #expect(!error.issues.isEmpty)
                #expect(error.localizedDescription == error.description)
                for path in paths {
                    #expect(error.issues.contains { $0.contains(path) })
                }
                if invalid == broken { #expect(error.issues.count == 2) }
            }
            #expect(active == previous)
        }
    }

    @Test("All required selections are checked before publication")
    func selections() throws {
        let data = Data(source.utf8)
        let regular = ThemeModes(units: "regular")
        #expect(throws: ThemeValidationError.self) { try reference.decodeVariant(from: data, modes: []) }
        do {
            _ = try reference.decodeVariant(from: data, modes: [.init(), regular, regular])
            Issue.record("Accepted a missing regular mode")
        } catch {
            #expect(error.issues.count == 1)
            #expect(error.description.contains("units.spacing/default.modes.regular"))
        }
        let complete = source.replacingOccurrences(of: #""default": 12"#, with: #""default": 12, "regular": 24"#)
        _ = try reference.decodeVariant(from: Data(complete.utf8), modes: [.init(), regular])
    }

    @Test("Failed deferred registration remains recoverable in debug and release")
    func deferredFace() async throws {
        let data = Data(source.replacingOccurrences(of: "Helvetica", with: "GammaMissingFace").utf8)
        let event = try reference.decodeVariant(from: data, validatesFontAvailability: false)
        ThemeDiagnostics.validate(event, modes: .init(), validatesFontAvailability: false)
        await Registrar.registerFonts(at: [URL(fileURLWithPath: "/missing/GammaMissingFace.ttf")])
        ThemeDiagnostics.validate(event, modes: .init())
        #expect(throws: ThemeValidationError.self) { try event.validate(against: reference) }
        #expect(event.units["spacing/default"]?.modes["default"] == 12)
    }

    @Test("Fresh event identities cannot fill diagnostic storage indefinitely")
    func boundedHistory() throws {
        let data = Data(source.utf8)
        for _ in 0..<300 {
            let theme = try reference.decodeVariant(from: data)
            ThemeDiagnostics.validate(theme, modes: .init())
        }
        #expect(ThemeDiagnostics.recordCounts.checks == 128)
        #expect(ThemeDiagnostics.recordCounts.warnings <= 128)
    }

    @Test("Only one concurrent caller claims a key until it is evicted")
    func atomicInsert() async {
        let cache = BoundedCache<Int, Bool>(countLimit: 2)
        let claims = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 { group.addTask { cache.insert(1) } }
            var count = 0
            for await result in group where result { count += 1 }
            return count
        }
        #expect(claims == 1)
        #expect(cache.insert(2))
        #expect(!cache.insert(1))
        #expect(cache.insert(3))
        #expect(cache.insert(2))
        #expect(cache.count == 2)
    }
}
