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

#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import Gamma

private struct Frame {
    let identity: UUID
    let name: String
    let size: CGFloat
    let lineHeight: CGFloat?
    let unit: CGFloat
    let pending: Bool
    let inherited: Font?
}

private struct Surface: View {
    @State private var identity = UUID()
    @ThemeReader private var reader
    @Environment(\.themeFontsPending) private var pending
    @Environment(\.themeFontLineHeight) private var lineHeight
    @Environment(\.font) private var inherited
    let capture: (Frame) -> Void

    var body: some View {
        let font = reader.font(Theme.Alias<Theme.Fonts>(rawValue: "typography/body")).uiFont(for: .large)
        capture(Frame(
            identity: identity, name: font.fontName, size: font.pointSize, lineHeight: lineHeight,
            unit: reader.unit(Theme.Alias<Theme.Units>(rawValue: "spacing/default")),
            pending: pending, inherited: inherited
        ))
        return Rectangle().fill(.foreground).ignoresSafeArea()
    }
}

@Suite("Event first frame", .serialized)
struct FontFirstFrameTests {
    private func pixel(_ view: UIView) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { bytes in
            let ctx = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            ctx.translateBy(x: -view.bounds.midX, y: -view.bounds.midY)
            view.layer.render(in: ctx)
        }
        return pixel
    }

    @Test("The first rendered pixel uses the event foreground even while the named face is missing")
    func firstFrame() async throws {
        let url = try #require(Bundle.module.url(forResource: "NotoSans-Regular", withExtension: "ttf", subdirectory: "Fonts"))
        try #require(UIFont(name: "NotoSans-Regular", size: 16) == nil)
        let event = try ThemeResource(fileName: "Event.theme.json", bundle: .module).load()
        var frames: [Frame] = []
        let root = Surface { frames.append($0) }
            .theme(event, fontURLs: [url])
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
        let controller = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        let first = try #require(frames.first)
        #expect(first.pending)
        #expect(first.name == UIFont.systemFont(ofSize: 16).fontName)
        #expect(first.inherited == Font(UIFont.systemFont(ofSize: 16)))
        #expect(pixel(controller.view) == [204, 34, 102, 255])
        for _ in 0..<200 where frames.last?.pending != false {
            try await Task.sleep(for: .milliseconds(10))
            window.layoutIfNeeded()
        }
        let last = try #require(frames.last)
        #expect(!last.pending)
        #expect(last.name == "NotoSans-Regular")
        #expect(last.inherited != first.inherited)
        #expect(pixel(controller.view) == [204, 34, 102, 255])
        #expect(frames.allSatisfy { $0.identity == first.identity && $0.lineHeight == 20 && $0.size == 16 && $0.unit == 12 })
        try event.validate(against: event)
    }

    @Test("Switching events applies the new palette and later completes a missing cascade")
    func switchEvent() async throws {
        let file = try #require(Bundle.module.url(forResource: "Event.theme", withExtension: "json"))
        let source = try String(contentsOf: file, encoding: .utf8)
        func decoded(_ face: String, _ color: String) throws -> RawTheme {
            let payload = source.replacingOccurrences(of: "NotoSans-Regular", with: face)
                .replacingOccurrences(of: "#CC2266", with: color)
            return try JSONDecoder().decode(RawTheme.self, from: Data(payload.utf8))
        }
        let name = "NotoSansArabic-Regular"
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts"))
        let first = try decoded("system", "#CC2266")
        let next = try decoded(name, "#00FF00")
        try next.validate(against: first, validatesFontAvailability: false)
        let token = ThemeFont(
            fontName: "Helvetica", cascadeFontNames: [name], fontSize: 16,
            lineHeight: 20, letterSpacing: 0, textCase: nil, textStyle: .body
        )
        func cascade() -> [String] {
            let descriptor = token.uiFont(for: .large).fontDescriptor
            let list = descriptor.object(forKey: .cascadeList) as? [UIFontDescriptor] ?? []
            return list.map(\.postscriptName)
        }
        #expect(!cascade().contains(name))
        var frames: [Frame] = []
        func root(_ theme: RawTheme, _ urls: [URL]) -> some View {
            Surface { frames.append($0) }.theme(theme, fontURLs: urls)
                .environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large)
        }
        let controller = UIHostingController(rootView: root(first, []))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        #expect(pixel(controller.view) == [204, 34, 102, 255])
        #expect(frames.last?.pending == false)
        controller.rootView = root(next, [url])
        controller.view.setNeedsLayout()
        window.layoutIfNeeded()
        #expect(frames.last?.pending == true)
        #expect(pixel(controller.view) == [0, 255, 0, 255])
        for _ in 0..<200 where frames.last?.pending != false {
            try await Task.sleep(for: .milliseconds(10))
            window.layoutIfNeeded()
        }
        #expect(frames.last?.pending == false)
        #expect(frames.last?.name == name)
        #expect(cascade().contains(name))
        #expect(pixel(controller.view) == [0, 255, 0, 255])
        #expect(Set(frames.map(\.identity)).count == 1)
    }
}
#endif
