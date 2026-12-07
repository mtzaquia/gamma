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

import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

nonisolated struct FontRegistrationIssue: Hashable, Sendable {
    let fileName: String
    let reason: String

    var description: String {
        "\(fileName): \(reason)"
    }
}

nonisolated struct RegisteredFont: Hashable, Sendable {
    let fileName: String
    let postScriptName: String
}

nonisolated struct FontRegistrationReport: Equatable, Sendable {
    var availablePostScriptNames: Set<String> = []
    var newlyRegistered: [RegisteredFont] = []
    var issues: [FontRegistrationIssue] = []
}

nonisolated enum FontRegistrationAttempt: Equatable, Sendable {
    case registered
    case alreadyRegistered
    case failed(String)
}

nonisolated protocol FontRegistrationBackend {
    func loadFont(at url: URL) -> CGFont?
    func isFontAvailable(named postScriptName: String) -> Bool
    func register(_ font: CGFont) -> FontRegistrationAttempt
}

nonisolated final class FontRegistrar {
    private let backend: any FontRegistrationBackend
    private var postScriptNameByURL: [URL: String] = [:]
    private var availablePostScriptNames: Set<String> = []

    init(backend: any FontRegistrationBackend) {
        self.backend = backend
    }

    func registerFonts(at urls: [URL]) -> FontRegistrationReport {
        var report = FontRegistrationReport()

        for suppliedURL in urls {
            let url = suppliedURL.standardizedFileURL

            if let postScriptName = postScriptNameByURL[url],
               availablePostScriptNames.contains(postScriptName) {
                report.availablePostScriptNames.insert(postScriptName)
                continue
            }

            guard let font = backend.loadFont(at: url) else {
                report.issues.append(.init(
                    fileName: url.lastPathComponent,
                    reason: "could not read a font from this file"
                ))
                continue
            }

            guard let rawPostScriptName = font.postScriptName else {
                report.issues.append(.init(
                    fileName: url.lastPathComponent,
                    reason: "font does not expose a PostScript name"
                ))
                continue
            }

            let postScriptName = rawPostScriptName as String
            postScriptNameByURL[url] = postScriptName
            report.availablePostScriptNames.insert(postScriptName)

            if availablePostScriptNames.contains(postScriptName)
                || backend.isFontAvailable(named: postScriptName) {
                availablePostScriptNames.insert(postScriptName)
                continue
            }

            switch backend.register(font) {
            case .registered:
                availablePostScriptNames.insert(postScriptName)
                report.newlyRegistered.append(.init(
                    fileName: url.lastPathComponent,
                    postScriptName: postScriptName
                ))
            case .alreadyRegistered:
                availablePostScriptNames.insert(postScriptName)
            case let .failed(reason):
                report.availablePostScriptNames.remove(postScriptName)
                report.issues.append(.init(fileName: url.lastPathComponent, reason: reason))
            }
        }

        return report
    }
}

enum Registrar {
    private static let worker = FontRegistrationWorker()

    @discardableResult
    static func registerFonts(at urls: [URL]) async -> Set<String> {
        let report = await worker.registerFonts(at: urls)

        for font in report.newlyRegistered {
            gammaLog.gammaDebug(.fontRegistered(
                fileName: font.fileName,
                postScriptName: font.postScriptName
            ))
        }

        ThemeDiagnostics.fontRegistrationFailed(report.issues)
        return report.availablePostScriptNames
    }
}

private actor FontRegistrationWorker {
    private let registrar = FontRegistrar(backend: CoreTextFontRegistrationBackend())

    func registerFonts(at urls: [URL]) -> FontRegistrationReport {
        registrar.registerFonts(at: urls)
    }
}

nonisolated private struct CoreTextFontRegistrationBackend: FontRegistrationBackend {
    private let availabilityBackend = PlatformFontAvailabilityBackend()

    func loadFont(at url: URL) -> CGFont? {
        guard let dataProvider = CGDataProvider(url: url as CFURL) else { return nil }
        return CGFont(dataProvider)
    }

    func isFontAvailable(named postScriptName: String) -> Bool {
        availabilityBackend.isFontAvailable(named: postScriptName, size: 12)
    }

    func register(_ font: CGFont) -> FontRegistrationAttempt {
        var unmanagedError: Unmanaged<CFError>?
        guard !CTFontManagerRegisterGraphicsFont(font, &unmanagedError) else {
            return .registered
        }

        guard let error = unmanagedError?.takeRetainedValue() else {
            return .failed("Core Text rejected the font without an error")
        }

        if CFErrorGetCode(error) == CTFontManagerError.alreadyRegistered.rawValue {
            return .alreadyRegistered
        }

        return .failed(CFErrorCopyDescription(error) as String)
    }
}

nonisolated protocol FontAvailabilityBackend {
    func isFontAvailable(named postScriptName: String, size: CGFloat) -> Bool
}

nonisolated struct PlatformFontAvailabilityBackend: FontAvailabilityBackend {
    // The platform font lookups can run on a background rendering thread.
    func isFontAvailable(named postScriptName: String, size: CGFloat) -> Bool {
#if canImport(UIKit)
        UIFont(name: postScriptName, size: size) != nil
#elseif canImport(AppKit)
        NSFont(name: postScriptName, size: size) != nil
#endif
    }
}
