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

nonisolated struct FontRegistrationIssue: Hashable, Sendable {
    let fileName: String
    let reason: String

    var description: String {
        "\(fileName): \(reason)"
    }
}

nonisolated protocol FontRegistrationBackend: Sendable {
    func names(in url: URL) throws -> Set<String>
    func isAvailable(_ name: String) -> Bool
    func install(_ url: URL) throws
}

/// Serializes registration across installations. Only successful, immutable URLs
/// are remembered. Core Text remains the authority on which faces are available.
actor Registrar {
    private static let shared = Registrar()
    private let completed = BoundedCache<URL, Bool>(countLimit: 128)
    private let backend: any FontRegistrationBackend

    init(backend: any FontRegistrationBackend = CoreTextBackend()) {
        self.backend = backend
    }

    static func registerFonts(at urls: [URL]) async {
        let issues = await shared.register(urls)
        ThemeDiagnostics.warn("[font] registration failed", issues.map(\.description))
    }

    func register(_ urls: [URL]) -> [FontRegistrationIssue] {
        var issues = [FontRegistrationIssue]()
        for input in urls {
            let url = input.standardizedFileURL
            if completed[url] != nil { continue }
            do {
                let names = try backend.names(in: url)
                let missing = names.filter { !backend.isAvailable($0) }
                if !missing.isEmpty {
                    try install(url, missing: missing)
                }
                completed[url] = true
            } catch {
                issues.append(.init(fileName: url.lastPathComponent, reason: String(describing: error)))
            }
        }
        return issues
    }

    private func install(_ url: URL, missing: Set<String>) throws {
        do {
            try backend.install(url)
        } catch {
            // Another framework may have registered the same faces in the meantime.
            guard missing.allSatisfy(backend.isAvailable) else { throw error }
            return
        }
        for name in missing {
            gammaLog.gammaDebug(.fontRegistered(fileName: url.lastPathComponent, postScriptName: name))
        }
    }
}

nonisolated private struct CoreTextBackend: FontRegistrationBackend {
    func names(in url: URL) throws -> Set<String> {
        guard url.isFileURL,
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else { throw Failure.unreadable }
        return try Set(descriptors.map { descriptor -> String in
            guard let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
                  !name.isEmpty else { throw Failure.missingName }
            return name
        })
    }

    func isAvailable(_ name: String) -> Bool {
        ThemeFont.face(named: name, size: 12) != nil
    }

    func install(_ url: URL) throws {
        var error: Unmanaged<CFError>?
        guard CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) else {
            if let error { throw error.takeRetainedValue() }
            throw Failure.rejected
        }
    }

    private enum Failure: String, Error, CustomStringConvertible {
        case unreadable = "could not read a font from this file"
        case missingName = "font does not expose a PostScript name"
        case rejected = "Core Text rejected the font without an error"
        var description: String { rawValue }
    }
}
