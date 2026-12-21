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

import GammaCodegenCore
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@main
struct GammaCodegenCommand {
    static func main() {
        do {
            let options = try CodeGenerationCommandOptions(
                arguments: Array(CommandLine.arguments.dropFirst())
            )
            if options.showsHelp {
                print(CodeGenerationCommandOptions.help)
                return
            }
            try generate(options: options)
        } catch {
            writeToStandardError("error: \(error.localizedDescription)\n")
            exit(EXIT_FAILURE)
        }
    }

    private static func generate(options: CodeGenerationCommandOptions) throws {
        let grouped = try Dictionary(grouping: options.inputURLs, by: GenerationTemplate.init(input:))
        var outputs: [(URL, String, [URL])] = []

        // Validate and render every requested template before replacing any existing output.
        for template in options.templates {
            guard let inputs = grouped[template] else {
                let required = template == .tokens ? "a JSON theme" : "an .xcassets catalogue"
                let message = "The \(template.rawValue) template requires \(required)"
                guard options.templates.count > 1 else { throw CodeGenerationCLIError(message) }
                writeToStandardError("warning: \(message). Skipping \(template.rawValue).\n")
                continue
            }
            let outputURL = try options.outputURL(for: template)
            let result = try GammaCodeGenerator.generate(
                inputURLs: inputs,
                template: template,
                bundleRoots: options.bundleRoots
            )
            outputs.append((outputURL, result.source, inputs))
        }

        for (outputURL, source, inputs) in outputs {
            try FileManager.default.createDirectory(
                at: outputURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try source.write(to: outputURL, atomically: true, encoding: .utf8)
            let inputDescription = inputs.map(\.path).joined(separator: ", ")
            print("✓ Generated \(outputURL.path) from \(inputDescription)")
        }
    }

    private static func writeToStandardError(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }
}
