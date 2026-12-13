#!/usr/bin/env swift
import Foundation

/// One reviewed toolchain and the SHA-256 digest of each exported skill tree.
struct ImportRecord: Codable {
    let version: String
    let build: String
    let skills: [String: String]
}

/// A preparation failure that leaves the reviewed history untouched.
struct ImportError: Error, CustomStringConvertible {
    let description: String

    init(_ message: String) { description = message }
}

/// Runs a system utility with stderr visible and reads stdout before waiting.
func run(_ executable: String, _ arguments: [String], environment: [String: String]? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.environment = environment
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw ImportError("\(executable) \(arguments.joined(separator: " ")) exited \(process.terminationStatus).")
    }
    return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

/// Traverses the export without following links or silently accepting unreadable subtrees.
func files(in directory: URL) throws -> [String] {
    var result: [String] = []
    for entry in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
        let type = try entry.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard type.isSymbolicLink != true else { throw ImportError("Unexpected symbolic link: \(entry.path)") }
        if type.isDirectory == true {
            result += try files(in: entry).map { entry.lastPathComponent + "/" + $0 }
        } else if type.isRegularFile == true {
            result.append(entry.lastPathComponent)
        } else {
            throw ImportError("Unexpected export entry: \(entry.path)")
        }
    }
    return result
}

/// Xcode emits its top-level YAML fields in different orders across identical exports.
/// Sort whole fields, retaining their indented values, and preserve unfamiliar layouts verbatim.
func entryPointBytes(_ raw: Data) -> Data {
    guard let text = String(data: raw, encoding: .utf8), text.hasPrefix("---\n"),
        let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 4)..<text.endIndex)
    else { return raw }
    let header = text.dropFirst(4).prefix(upTo: end.lowerBound)
    var fields: [String: String] = [:]
    var currentKey: String?
    for line in header.split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix(" ") || line.isEmpty {
            guard let currentKey else { return raw }
            fields[currentKey, default: ""].append("\n" + line)
        } else {
            guard let colon = line.firstIndex(of: ":") else { return raw }
            let key = String(line[..<colon])
            guard key.range(of: #"^[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil,
                fields[key] == nil
            else { return raw }
            currentKey = key
            fields[key] = String(line)
        }
    }
    let sorted = fields.values.sorted().joined(separator: "\n")
    return Data(("---\n" + sorted + text[end.lowerBound...]).utf8)
}

/// Hashes sorted relative paths and length-delimited file contents, including references and scripts.
func digest(_ directory: URL, scratch: URL) throws -> String {
    let paths = try files(in: directory).sorted()
    guard paths.contains("SKILL.md") else {
        throw ImportError("Missing SKILL.md in \(directory.lastPathComponent).")
    }
    var payload = Data()
    for path in paths {
        let raw = try Data(contentsOf: directory.appendingPathComponent(path))
        let data = path == "SKILL.md" ? entryPointBytes(raw) : raw
        payload.append(contentsOf: "\(path)\0\(data.count)\0".utf8)
        payload.append(data)
    }
    try payload.write(to: scratch)
    let output = try run("/usr/bin/openssl", ["dgst", "-sha256", "-r", scratch.path])
    guard let hash = output.split(separator: " ").first, hash.count == 64, hash.allSatisfy(\.isHexDigit) else {
        throw ImportError("Could not read the skill digest.")
    }
    return String(hash)
}

/// Exports an eligible Xcode build and stages a candidate history outside the repository.
func prepare() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.count == 2, arguments[0] == "--fingerprint" {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        print(try digest(URL(fileURLWithPath: arguments[1], isDirectory: true).standardizedFileURL, scratch: scratch))
        return
    }
    guard arguments.isEmpty || (arguments.count == 2 && arguments[0] == "--newer-than-build") else {
        throw ImportError(
            "Expected no arguments, --newer-than-build <previous-build>, or --fingerprint <skill-directory>.")
    }
    let historyFile = URL(fileURLWithPath: "XcodeSkills/history.json")
    let history = try JSONDecoder().decode([ImportRecord].self, from: Data(contentsOf: historyFile))
    var environment = ProcessInfo.processInfo.environment
    if environment["DEVELOPER_DIR"] == nil {
        environment["DEVELOPER_DIR"] = try run("/usr/bin/xcode-select", ["-p"])
    }
    environment.removeValue(forKey: "MCP_XCODE_PID")
    environment.removeValue(forKey: "MCP_XCODE_SESSION_ID")
    let identity = try run("/usr/bin/xcrun", ["xcodebuild", "-version"], environment: environment)
    let lines = identity.components(separatedBy: "\n")
    guard lines.count == 2, lines[0].hasPrefix("Xcode "), lines[1].hasPrefix("Build version ") else {
        throw ImportError("Unrecognized Xcode identity: \(identity)")
    }
    let version = String(lines[0].dropFirst(6))
    let build = String(lines[1].dropFirst(14))
    guard version.range(of: #"^[0-9]+(\.[0-9]+)*$"#, options: .regularExpression) != nil,
        build.range(of: #"^[A-Za-z0-9]+$"#, options: .regularExpression) != nil
    else { throw ImportError("Unrecognized Xcode version or build: \(identity)") }
    if history.contains(where: { $0.version == version && $0.build == build }) {
        print("Already reviewed Xcode \(version) (\(build)).")
        return
    }
    if let previous = history.last {
        switch version.compare(previous.version, options: .numeric) {
        case .orderedAscending:
            print("Skipping older Xcode \(version) (latest reviewed: \(previous.version)).")
            return
        case .orderedSame where arguments.last != previous.build:
            throw ImportError(
                "Verify that \(build) supersedes \(previous.build), then pass --newer-than-build \(previous.build).")
        default: break
        }
    }

    let manager = FileManager.default
    let work = manager.temporaryDirectory.appendingPathComponent("xcode-skill-import-\(UUID().uuidString)")
    try manager.createDirectory(at: work, withIntermediateDirectories: false)
    let export = work.appendingPathComponent("skills")
    let scratch = work.appendingPathComponent("digest-input")
    defer { try? manager.removeItem(at: scratch) }
    print(
        try run("/usr/bin/xcrun", ["agent", "skills", "export", "--output-dir", export.path], environment: environment))
    let directories = try manager.contentsOfDirectory(at: export, includingPropertiesForKeys: nil)
    guard !directories.isEmpty else { throw ImportError("Xcode exported no skills.") }
    var skills: [String: String] = [:]
    for directory in directories {
        let type = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard type.isDirectory == true, type.isSymbolicLink != true else {
            throw ImportError("Unexpected top-level entry: \(directory.lastPathComponent)")
        }
        skills[directory.lastPathComponent] = try digest(directory, scratch: scratch)
    }
    let previous = history.last?.skills ?? [:]
    for name in Set(previous.keys).union(skills.keys).sorted() {
        let change: String
        switch (previous[name], skills[name]) {
        case (nil, _): change = "added"
        case (_, nil): change = "removed"
        case (let old, let new) where old == new: change = "unchanged"
        default: change = "changed"
        }
        print("\(change)  \(name)")
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(history + [ImportRecord(version: version, build: build, skills: skills)])
    data.append(0x0A)
    let candidate = work.appendingPathComponent("history.json")
    try data.write(to: candidate, options: .atomic)
    print("Review Xcode \(version) (\(build)) at \(export.path)\nCandidate history: \(candidate.path)")
}

do {
    try prepare()
} catch {
    FileHandle.standardError.write(Data("Import preparation failed: \(error)\n".utf8))
    exit(1)
}
