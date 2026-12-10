#!/usr/bin/env swift
import Foundation

let canonicalRepository = "https://github.com/thatfactory/agent-guidelines.git"
let releaseRepository = "github.com/thatfactory/agent-guidelines"
let bundleName = "agent-guidelines-sha256.bundle"

/// An unmet audit requirement with the evidence needed to resolve it.
struct VerificationError: Error, CustomStringConvertible {
    let description: String
}

/// Invokes Git or GitHub CLI without evaluating arguments as shell syntax.
@discardableResult
func run(_ arguments: [String]) throws -> String {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard process.terminationStatus == 0 else {
        throw VerificationError(description: "\(arguments.joined(separator: " ")) failed: \(text)")
    }
    return text
}

/// Reads Git data from a named repository with replacement objects disabled.
@discardableResult
func git(_ directory: URL, _ arguments: String...) throws -> String {
    try run(["git", "--no-replace-objects", "-C", directory.path] + arguments)
}

/// Identifies the GitHub repository actually configured as origin.
func githubRepository(_ origin: String) throws -> String {
    let prefixes = ["git@github.com:", "ssh://git@github.com/", "https://github.com/"]
    guard let prefix = prefixes.first(where: { origin.hasPrefix($0) }) else {
        throw VerificationError(description: "Cannot verify a GitHub origin from the configured remote")
    }
    var name = String(origin.dropFirst(prefix.count))
    if name.hasSuffix(".git") { name.removeLast(4) }
    guard name.range(of: #"^[a-zA-Z0-9-]+/[a-zA-Z0-9._-]+$"#, options: .regularExpression) != nil else {
        throw VerificationError(description: "Expected a GitHub origin identifying one owner and repository")
    }
    return name
}

/// Checks the creation default and, for hosted repos, checks the actual origin against GitHub.
func verifyFormat(_ checkout: URL, expected: String) throws {
    let local = try git(checkout, "rev-parse", "--show-object-format")
    if try !git(checkout, "remote").isEmpty {
        let repository = try githubRepository(git(checkout, "config", "--get", "remote.origin.url"))
        let hosted = try run([
            "gh", "api", "--hostname", "github.com", "repos/\(repository)/hash-algorithm", "--jq", ".hash_algorithm",
        ])
        guard hosted == local else {
            throw VerificationError(
                description: "\(repository) reports \(hosted), but the local Git format is \(local)")
        }
        print("Verified GitHub origin \(repository) uses \(hosted)")
    }
    guard local == expected else {
        throw VerificationError(description: "Expected \(expected) for this repository, found \(local)")
    }
    print("Verified local Git object format \(local)")
}

/// Accepts only version tags in the published guidelines format.
func checkVersion(_ value: String) throws {
    guard
        value.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$"#, options: .regularExpression)
            != nil
    else {
        throw VerificationError(description: "Invalid guidelines release version: \(value)")
    }
}

/// Validates the committed subtree and generated-file rule against a verified same-format release.
func verifyProvenance(_ checkout: URL, revision: String, bundleRelease: String?) throws {
    let commit = try git(checkout, "rev-parse", "--verify", "--end-of-options", "\(revision)^{commit}")
    let format = try git(checkout, "rev-parse", "--show-object-format")
    let version = try git(checkout, "show", "\(commit):AgentGuidelines/VERSION")
    try checkVersion(version)
    let attributes = try git(checkout, "show", "\(commit):.gitattributes")
    guard
        attributes.split(whereSeparator: \.isNewline).contains(where: {
            $0.split(whereSeparator: \.isWhitespace) == ["AgentGuidelines/**", "linguist-generated"]
        })
    else {
        throw VerificationError(description: "Missing committed 'AgentGuidelines/** linguist-generated' rule")
    }
    let tree = try git(checkout, "rev-parse", "--verify", "\(commit):AgentGuidelines")
    let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(
        "guidelines-provenance-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: temporary) }
    try git(temporary, "init", "--quiet", "--bare", "--object-format=\(format)")
    let ref = "refs/tags/\(version)"
    switch format {
    case "sha1":
        guard bundleRelease == nil else {
            throw VerificationError(description: "A SHA-1 checkout uses its canonical Git tag")
        }
        try git(temporary, "fetch", "--quiet", "--no-tags", "--depth=1", canonicalRepository, ref)
    case "sha256":
        let release = bundleRelease ?? version
        try checkVersion(release)
        let bundle = temporary.appendingPathComponent(bundleName)
        try run([
            "gh", "release", "download", release, "--repo", releaseRepository, "--pattern", bundleName, "--dir",
            temporary.path,
        ])
        try run(["gh", "release", "verify-asset", release, bundle.path, "--repo", releaseRepository])
        try git(temporary, "bundle", "verify", bundle.path)
        try git(temporary, "fetch", "--quiet", "--no-tags", bundle.path, ref)
    default:
        throw VerificationError(description: "Unsupported Git object format: \(format)")
    }
    let expectedTree = try git(temporary, "rev-parse", "FETCH_HEAD^{tree}")
    guard tree == expectedTree else {
        throw VerificationError(
            description: "Committed subtree \(tree) differs from release \(version) tree \(expectedTree)")
    }
    print("Verified \(format) agent-guidelines \(version) tree \(tree) at consumer commit \(commit)")
}

/// Dispatches the two scoped Git audit checks.
func main() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    if (2...3).contains(arguments.count), arguments[0] == "format" {
        let expected = arguments.count == 3 ? arguments[2] : "sha256"
        if ["sha1", "sha256"].contains(expected) {
            try verifyFormat(URL(fileURLWithPath: arguments[1]), expected: expected)
            return
        }
    }
    if (3...4).contains(arguments.count), arguments[0] == "provenance" {
        try verifyProvenance(
            URL(fileURLWithPath: arguments[1]), revision: arguments[2],
            bundleRelease: arguments.count == 4 ? arguments[3] : nil)
        return
    }
    throw VerificationError(
        description: "Use format <checkout> [sha256|sha1] or provenance <checkout> <commit> [containing-bundle-release]"
    )
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data("Git verification failed: \(error)\n".utf8))
    exit(1)
}
