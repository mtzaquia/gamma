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

package struct CodeGenerationCommandOptions {
    package private(set) var inputURLs: [URL] = []
    package private(set) var bundleRoots: [URL] = []
    package private(set) var templates: [GenerationTemplate] = []
    package private(set) var showsHelp = false
    private var output: URL?
    private var exactFile = false

    package init(arguments: [String]) throws {
        var remaining = arguments[...]
        while let option = remaining.popFirst() {
            func value() throws -> String {
                guard let next = remaining.popFirst(), !next.hasPrefix("-"),
                      !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw CodeGenerationCLIError("Missing value for \(option)")
                }
                return next
            }

            switch option {
            case "-h", "--help":
                showsHelp = true
            case "-i", "--input":
                inputURLs.append(URL(fileURLWithPath: try value()))
            case "--bundle-root":
                bundleRoots.append(URL(fileURLWithPath: try value(), isDirectory: true).standardizedFileURL)
            case "-o", "--output", "--output-file":
                guard output == nil else {
                    throw CodeGenerationCLIError("Specify only one --output or --output-file")
                }
                exactFile = option == "--output-file"
                output = URL(fileURLWithPath: try value(), isDirectory: !exactFile)
            case "-t", "--template":
                guard templates.isEmpty else { throw CodeGenerationCLIError("Specify --template only once") }
                let name = try value()
                if name == "both" {
                    templates = [.tokens, .assets]
                } else if let template = GenerationTemplate(rawValue: name) {
                    templates = [template]
                } else {
                    throw CodeGenerationCLIError("Unknown template \(name.debugDescription). Use tokens, assets or both.")
                }
            default:
                throw CodeGenerationCLIError("Unknown argument: \(option)")
            }
        }

        guard !showsHelp else { return }
        guard !inputURLs.isEmpty else { throw CodeGenerationCLIError("--input is required") }
        guard output != nil else { throw CodeGenerationCLIError("--output or --output-file is required") }
        if templates.isEmpty { templates = [.tokens] }
        if exactFile && templates.count != 1 {
            throw CodeGenerationCLIError("--output-file requires exactly one template")
        }
    }

    package func outputURL(for template: GenerationTemplate) throws -> URL {
        guard let output else { throw CodeGenerationCLIError("--output or --output-file is required") }
        let destination = (exactFile ? output : output.appendingPathComponent(template.defaultOutputFileName))
            .standardizedFileURL

        // A new output can still be inside a catalogue via a symlinked folder.
        // Resolve its nearest existing ancestor before comparing paths.
        var existing = destination
        while existing.pathComponents.count > 1 && !FileManager.default.fileExists(atPath: existing.path) {
            existing.deleteLastPathComponent()
        }
        let resolved = existing.resolvingSymlinksInPath()
        let identity = try? resolved.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        for input in inputURLs {
            let source = input.resolvingSymlinksInPath()
            let sourceID = try? source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            if destination.pathComponents.starts(with: input.standardizedFileURL.pathComponents)
                || resolved.pathComponents.starts(with: source.pathComponents)
                || identity?.isEqual(sourceID) == true {
                throw CodeGenerationCLIError("Output \(destination.path) would overwrite input \(input.path)")
            }
        }
        return destination
    }

    package static let help = """
    Usage: gamma-codegen [options]

      -i, --input PATH          Theme JSON file or .xcassets catalogue; repeatable
          --bundle-root PATH    Folder copied into the resource bundle; repeatable
      -o, --output PATH         Output directory
          --output-file PATH    Exact output file; requires one template
      -t, --template TYPE       tokens (default), assets, or both
      -h, --help                Show this help
    """
}

package struct CodeGenerationCLIError: Error, LocalizedError {
    package let message: String

    package init(_ message: String) {
        self.message = message
    }

    package var errorDescription: String? { message }
}
