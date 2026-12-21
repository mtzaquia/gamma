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
import PackagePlugin

@main
struct GammaBuildPlugin: BuildToolPlugin {
    func createBuildCommands(
        context: PluginContext,
        target: any Target
    ) async throws -> [Command] {
        guard let sourceTarget = target as? any SourceModuleTarget else { return [] }
        return try commands(
            inputURLs: sourceTarget.sourceFiles.map(\.url),
            workDirectoryURL: context.pluginWorkDirectoryURL,
            toolURL: context.tool(named: "gamma-codegen").url
        )
    }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension GammaBuildPlugin: XcodeBuildToolPlugin {
    func createBuildCommands(
        context: XcodePluginContext,
        target: XcodeTarget
    ) throws -> [Command] {
        try commands(
            inputURLs: target.inputFiles.map(\.url),
            workDirectoryURL: context.pluginWorkDirectoryURL,
            toolURL: try context.tool(named: "gamma-codegen").url
        )
    }
}
#endif

private func commands(
    inputURLs: [URL],
    workDirectoryURL: URL,
    toolURL: URL
) throws -> [Command] {
    var inputs = Inputs()
    for url in inputURLs { try inputs.visit(url.standardizedFileURL) }
    guard !inputs.themes.isEmpty else {
        Diagnostics.error(
            "GammaBuildPlugin found no *.theme.json input after searching the target's files "
                + "and folders recursively. Add a file ending exactly in .theme.json, then enable "
                + "its Xcode target membership or declare it as a target resource in Package.swift. "
                + "Otherwise, remove the plug-in from this target."
        )
        return []
    }

    // Keep multi-SDK Xcode outputs separate.
    let directory = toolURL.path.contains("${BUILD_DIR}")
        ? workDirectoryURL.appendingPathComponent("${CONFIGURATION}${EFFECTIVE_PLATFORM_NAME}")
        : workDirectoryURL
    func command(_ template: String, files: Set<URL>, roots: Set<URL> = []) -> Command {
        let output = directory.appendingPathComponent("Gamma+\(template.capitalized).generated.swift")
        let sorted = files.sorted { $0.path < $1.path }
        let arguments = sorted.flatMap { ["--input", $0.path] }
            + roots.sorted { $0.path < $1.path }.flatMap { ["--bundle-root", $0.path] }
            + ["--output-file", output.path, "--template", template]
        return .buildCommand(
            displayName: "Generate Gamma \(template) aliases",
            executable: toolURL,
            arguments: arguments,
            inputFiles: dependencyURLs(for: sorted),
            outputFiles: [output]
        )
    }

    // One invocation must see every theme in the target to validate their shared aliases.
    var commands = [command("tokens", files: inputs.themes, roots: inputs.copiedRoots)]
    if !inputs.catalogues.isEmpty {
        commands.append(command("assets", files: inputs.catalogues))
    }
    return commands
}

private struct Inputs {
    var themes = Set<URL>()
    var catalogues = Set<URL>()
    var copiedRoots = Set<URL>()

    mutating func visit(_ url: URL, root: URL? = nil) throws {
        if url.lastPathComponent.hasSuffix(".theme.json") {
            themes.insert(url)
            if let root { copiedRoots.insert(root) }
        } else if url.pathExtension.lowercased() == "xcassets" {
            catalogues.insert(url)
        } else if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let children = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: .skipsHiddenFiles
            )
            for child in children where try child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true {
                try visit(child, root: root ?? url)
            }
        }
    }
}

// Folder metadata controls the namespace of every image set below it.
// Track every directory so nested additions, removals, and renames invalidate
// the command without making image pixel changes regenerate unchanged aliases.
private func dependencyURLs(for inputs: [URL]) -> [URL] {
    var dependencies = Set(inputs)
    for input in inputs where input.pathExtension.caseInsensitiveCompare("xcassets") == .orderedSame {
        guard let enumerator = FileManager.default.enumerator(
            at: input,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { continue }

        for case let url as URL in enumerator {
            if url.lastPathComponent == "Contents.json" ||
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                dependencies.insert(url)
            }
        }
    }
    return dependencies.sorted { $0.path < $1.path }
}
