#!/usr/bin/env swift
import Foundation

struct ValidationError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

struct HostedException: Decodable {
    let reason: String
    let revisitWhen: String
}

// Keys are the workflow filename and the job ID within that workflow.
typealias Exceptions = [String: [String: HostedException]]
let exceptionsPath = ".github/hosted-runner-exceptions.json"

struct Line {
    let number: Int
    let indent: Int
    let text: String
}

/// Inspect the workflow mappings that own placement. Leave scripts and other job fields opaque.
struct Field {
    let value: String
    let line: Int
    var children: [Line]

    func mapping() throws -> [String: Field] {
        guard value.isEmpty, let first = children.first else {
            throw ValidationError("line \(line): expected a block mapping for runner validation")
        }
        var result: [String: Field] = [:]
        var key: String?
        for child in children {
            if child.indent > first.indent || child.text.hasPrefix("- ") {
                guard let key else { throw ValidationError("line \(child.number): expected a mapping key") }
                result[key]!.children.append(child)
                continue
            }
            guard child.indent == first.indent, let colon = child.text.firstIndex(of: ":") else {
                throw ValidationError("line \(child.number): use explicit workflow and job mappings")
            }
            let name = unquoted(String(child.text[..<colon]).trimmingCharacters(in: .whitespaces))
            guard name.wholeMatch(of: #/^[A-Za-z_][A-Za-z0-9_-]*$/#) != nil, result[name] == nil else {
                throw ValidationError("line \(child.number): unsupported or repeated workflow key '\(name)'")
            }
            key = name
            let value = child.text[child.text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            result[name] = Field(value: value, line: child.number, children: [])
        }
        return result
    }

    /// An inline or block sequence represents simultaneous required labels on runs-on,
    /// but alternative values when used as a matrix axis.
    func labels() -> [String] {
        if value.isEmpty {
            guard children.allSatisfy({ $0.text.hasPrefix("- ") }) else { return [] }
            return children.map { unquoted(String($0.text.dropFirst(2)).trimmingCharacters(in: .whitespaces)) }
        }
        if value.first == "[", value.last == "]", children.isEmpty {
            return value.dropFirst().dropLast().components(separatedBy: ",").map {
                unquoted($0.trimmingCharacters(in: .whitespaces))
            }
        }
        return children.isEmpty ? [unquoted(value)] : []
    }
}

func unquoted(_ value: String) -> String {
    if value.count >= 2, let first = value.first, first == "\"" || first == "'", value.last == first {
        return String(value.dropFirst().dropLast())
    }
    return value
}

func workflowLines(_ source: String) -> [Line] {
    source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").enumerated().compactMap {
        offset, raw in
        let indent = raw.prefix(while: { $0 == " " }).count
        let content = raw.dropFirst(indent)
        guard !content.isEmpty, content.first != "#" else { return nil }
        // Strip a trailing YAML comment only outside quoted scalars.
        var quote: Character?
        var escaped = false
        var whitespace = true
        var end = content.endIndex
        for index in content.indices {
            let ch = content[index]
            if escaped {
                escaped = false
            } else if let active = quote {
                if active == "\"", ch == "\\" { escaped = true } else if ch == active { quote = nil }
            } else if ch == "#", whitespace {
                end = index
                break
            } else if ch == "'" || ch == "\"" {
                quote = ch
            }
            whitespace = ch.isWhitespace
        }
        let text = content[..<end].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return Line(number: offset + 1, indent: indent, text: text)
    }
}

/// A fixed self-hosted label constrains every matrix leg. For a scalar matrix axis,
/// prove every value is self-hosted only when no include entry can override the axis.
func requiresException(_ selector: Field, job: [String: Field]) -> Bool {
    var labelsField = selector
    if selector.value.isEmpty, let first = selector.children.first, !first.text.hasPrefix("- ") {
        guard let labels = try? selector.mapping()["labels"] else { return true }
        labelsField = labels
    }
    let labels = labelsField.labels()
    // Complex scalars (including expressions with commas) cannot be split as literal label lists.
    if labels.allSatisfy({ label in
        label.wholeMatch(of: #/[A-Za-z0-9_.-]+/#) != nil
            || label.wholeMatch(of: #/\$\{\{\s*(?:matrix|inputs)\.[A-Za-z_][A-Za-z0-9_-]*\s*\}\}/#) != nil
    }),
        labels.contains(where: { $0.lowercased() == "self-hosted" })
    {
        return false
    }
    if labels.count == 1, let axis = labels[0].wholeMatch(of: #/^\$\{\{\s*matrix\.([A-Za-z_][A-Za-z0-9_-]*)\s*\}\}$/#),
        let strategy = job["strategy"], let matrix = try? strategy.mapping()["matrix"],
        let axes = try? matrix.mapping()
    {
        let values = axes[String(axis.1)]?.labels() ?? []
        return axes.keys.contains { $0.lowercased() == "include" } || values.isEmpty
            || !values.allSatisfy { $0.lowercased() == "self-hosted" }
    }
    return true
}

/// The key of a local workflow is its filename. External keys are exact, immutable uses references.
struct Workflow {
    let name: String
    var repository: String?
    var commit: String?

    var key: String {
        guard let repository, let commit else { return name }
        return "\(repository)/.github/workflows/\(name)@\(commit)"
    }

    func called(_ target: String) throws -> Workflow {
        if let local = target.wholeMatch(of: #/\./\.github/workflows/([^/@]+\.ya?ml)/#) {
            return Workflow(name: String(local.1), repository: repository, commit: commit)
        }
        guard
            let ref = target.wholeMatch(
                of:
                    #/([A-Za-z0-9_-]+\/[A-Za-z0-9_][A-Za-z0-9_.-]*)\/\.github\/workflows\/([\w.-]+\.ya?ml)@([0-9a-fA-F]{40}|[0-9a-fA-F]{64})/#
            )
        else {
            throw ValidationError(
                "cannot verify reusable workflow '\(target)'; use a local workflow or pin the full Git commit")
        }
        return Workflow(name: String(ref.2), repository: String(ref.1), commit: String(ref.3))
    }

    func read(from directory: URL) throws -> String {
        guard let repository, let commit else {
            return try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        }
        // Read workflow text only. Never check out or execute code from the callee.
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [
            "gh", "api", "--hostname", "github.com", "-H", "Accept: application/vnd.github.raw+json",
            "repos/\(repository)/contents/.github/workflows/\(name)?ref=\(commit)",
        ]
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw ValidationError("could not read pinned reusable workflow '\(key)' with gh")
        }
        return text
    }
}

func validate(source: String, workflow: Workflow, exceptions: [String: HostedException], calls: inout [Workflow]) throws
    -> [String]
{
    var lines = workflowLines(source)
    if lines.first?.text == "---" { lines.removeFirst() }
    if lines.last?.text == "..." { lines.removeLast() }
    let root = Field(value: "", line: 1, children: lines)
    guard let jobsField = try root.mapping()["jobs"] else { throw ValidationError("missing jobs mapping") }
    let jobs = try jobsField.mapping()
    var needed = Set<String>()
    var errors: [String] = []
    for (id, field) in jobs.sorted(by: { $0.key < $1.key }) {
        let job = try field.mapping()
        if let selector = job["runs-on"] {
            if requiresException(selector, job: job) {
                needed.insert(id)
                if exceptions[id] == nil {
                    errors.append(
                        "line \(selector.line): job '\(id)' needs a documented hosted-runner exception in \(exceptionsPath) or explicit self-hosted placement"
                    )
                }
            }
        } else if let call = job["uses"] {
            let target = unquoted(call.value)
            calls.append(try workflow.called(target))
        } else {
            errors.append("line \(field.line): job '\(id)' has no verifiable placement")
        }
    }
    for id in exceptions.keys.sorted() {
        let record = exceptions[id]!
        if !needed.contains(id) {
            errors.append("unused hosted-runner exception for job '\(id)'")
        }
        if [record.reason, record.revisitWhen].contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            errors.append("job '\(id)' needs a nonempty reason and revisitWhen")
        }
    }
    return errors
}

func validate(root: URL) throws -> [String] {
    let manager = FileManager.default
    let record = root.appendingPathComponent(exceptionsPath)
    let exceptions =
        manager.fileExists(atPath: record.path)
        ? try JSONDecoder().decode(Exceptions.self, from: Data(contentsOf: record)) : [:]
    let directory = root.appendingPathComponent(".github/workflows")
    let files =
        manager.fileExists(atPath: directory.path)
        ? try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { ["yml", "yaml"].contains($0.pathExtension) } : []
    var pending = files.map { Workflow(name: $0.lastPathComponent) }.sorted { $0.name > $1.name }
    var visited = Set<String>()
    var errors: [String] = []
    while let workflow = pending.popLast() {
        let key = workflow.key
        guard visited.insert(key).inserted else { continue }
        do {
            let findings = try validate(
                source: workflow.read(from: directory), workflow: workflow,
                exceptions: exceptions[key] ?? [:], calls: &pending)
            errors += findings.map { "\(key): \($0)" }
        } catch {
            errors.append("\(key): \(error)")
        }
    }
    errors += Set(exceptions.keys).subtracting(visited).sorted().map { "unused exception workflow '\($0)'" }
    return errors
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
    print("Validated workflow runner placement and documented hosted-job exceptions.")
} catch {
    FileHandle.standardError.write(Data("CI runner validation failed: \(error)\n".utf8))
    exit(2)
}
