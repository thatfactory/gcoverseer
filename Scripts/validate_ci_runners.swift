#!/usr/bin/env swift
import Foundation

let runnerSelector = try NSRegularExpression(
    pattern: #"(?m)^([ \t]*)(?:runs-on|'runs-on'|"runs-on")[ \t]*:[ \t]*([^\n]*(?:\n(?:[ \t]*\n)*\1[ \t]+[^\n]*)*)"#)
let hostedMacLabel = try NSRegularExpression(
    pattern: #"(?i)(?<![\w.-])(?:macos-(?:latest|[0-9]+)(?:-[\w.-]+)?|xcode-[0-9]+(?:[.-][\w.-]+)?)(?![\w.-])"#)
let blockScalar = try NSRegularExpression(pattern: #":[ \t]*[|>](?:[+-][1-9]?|[1-9][+-]?)?[ \t]*$"#)

/// Masks comments and embedded scripts while retaining workflow line numbers.
func selectorSource(_ contents: String) -> String {
    var scalarIndent: Int?
    return contents.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map { line in
        let value = line.components(separatedBy: "#")[0]
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "" }
        let indentation = value.prefix { $0 == " " || $0 == "\t" }.count
        if let scalarIndent, indentation > scalarIndent { return "" }
        scalarIndent = nil
        let range = NSRange(value.startIndex..., in: value)
        if blockScalar.firstMatch(in: value, range: range) != nil,
            runnerSelector.firstMatch(in: value, range: range) == nil
        {
            scalarIndent = indentation
        }
        return value
    }.joined(separator: "\n")
}

/// Reports literal hosted macOS labels. The completion audit resolves matrix and reusable workflow expressions.
func violations(in workflow: URL) throws -> [String] {
    let source = selectorSource(try String(contentsOf: workflow, encoding: .utf8))
    return runnerSelector.matches(in: source, range: NSRange(source.startIndex..., in: source)).flatMap { selector in
        hostedMacLabel.matches(in: source, range: selector.range(at: 2)).compactMap { match in
            guard let label = Range(match.range, in: source) else { return nil }
            let line = source[..<label.lowerBound].count(where: { $0 == "\n" }) + 1
            return
                "\(workflow.lastPathComponent):\(line): hosted macOS runner label '\(source[label])'. Use approved self-hosted macOS capacity."
        }
    }
}

/// Validates the checked-in GitHub Actions workflow files at the supplied repository root.
func validate(root: URL) throws -> [String] {
    let workflows = root.appendingPathComponent(".github/workflows", isDirectory: true)
    guard FileManager.default.fileExists(atPath: workflows.path) else { return [] }
    let files = try FileManager.default.contentsOfDirectory(at: workflows, includingPropertiesForKeys: nil)
    return try files.filter { ["yml", "yaml"].contains($0.pathExtension) }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { try violations(in: $0) }
}

if CommandLine.arguments.count > 2 || CommandLine.arguments.last == "--help" {
    print("Usage: validate_ci_runners.swift [repository-root]")
    exit(CommandLine.arguments.count > 2 ? 2 : 0)
}

do {
    let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
    let findings = try validate(root: root)
    if !findings.isEmpty {
        for finding in findings { FileHandle.standardError.write(Data((finding + "\n").utf8)) }
        exit(1)
    }
    print("Validated workflow runner selectors. No literal hosted macOS runner labels found.")
} catch {
    FileHandle.standardError.write(Data("CI runner validation failed: \(error.localizedDescription)\n".utf8))
    exit(2)
}
