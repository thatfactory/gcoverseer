#!/usr/bin/env swift
import Foundation

let files = FileManager.default
let bundleName = "agent-guidelines-sha256.bundle"
let releaseRepository = "github.com/thatfactory/agent-guidelines"
let firstBundleVersion = "0.0.55"

/// A failed release precondition or external command.
struct ReleaseError: Error, CustomStringConvertible {
    let description: String
}

/// The metadata needed to resume a release after an interrupted run.
struct Release: Decodable {
    /// One uploaded file listed by GitHub.
    struct Asset: Decodable {
        let name: String
    }

    let isDraft: Bool
    let isImmutable: Bool
    let assets: [Asset]
}

// MARK: - Commands

/// Runs a command with checked status. Large Git export streams go through a temporary file.
@discardableResult
func run(
    _ arguments: [String], input: FileHandle? = nil, output: FileHandle? = nil,
    missingReleaseIsAllowed: Bool = false
) throws -> String {
    let process = Process()
    let result = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.standardInput = input
    process.standardOutput = output ?? result.fileHandleForWriting
    process.standardError = result
    try process.run()
    let data = result.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    if missingReleaseIsAllowed, process.terminationStatus != 0, text == "release not found" { return "" }
    guard process.terminationStatus == 0 else {
        throw ReleaseError(description: "\(arguments.joined(separator: " ")) failed: \(text)")
    }
    return text
}

/// Invokes Git against the named repository with replacement objects disabled.
@discardableResult
func git(_ directory: URL, _ arguments: String...) throws -> String {
    try run(["git", "--no-replace-objects", "-C", directory.path] + arguments)
}

/// Invokes GitHub CLI against the canonical release repository.
@discardableResult
func release(_ arguments: String..., missingIsAllowed: Bool = false) throws -> String {
    try run(["gh", "release"] + arguments + ["--repo", releaseRepository], missingReleaseIsAllowed: missingIsAllowed)
}

/// Creates an isolated Git object database in the required format.
func initialize(_ directory: URL, format: String) throws {
    try run(["git", "init", "--quiet", "--bare", "--object-format=\(format)", directory.path])
}

/// Orders numeric release tags independently of Git's configurable version sort.
func precedes(_ left: String, _ right: String) -> Bool {
    left.split(separator: ".").compactMap { Int($0) }
        .lexicographicallyPrecedes(right.split(separator: ".").compactMap { Int($0) })
}

/// Selects numeric release tags reachable from the target release.
func releaseTags(_ source: URL, version: String) throws -> [String] {
    let target = try git(source, "rev-parse", "--verify", "refs/tags/\(version)^{commit}")
    let refs = try git(source, "for-each-ref", "--merged=\(target)", "--format=%(refname:strip=2)", "refs/tags")
    return refs.split(separator: "\n").map(String.init).filter {
        $0.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$"#, options: .regularExpression)
            != nil && !precedes(version, $0)
    }.sorted(by: precedes)
}

// MARK: - Bundle

/// Recreates Git objects from their contents, using an unsigned export across hash formats.
func convert(_ refs: [String], from source: URL, to destination: URL, stream: URL) throws {
    guard files.createFile(atPath: stream.path, contents: nil) else {
        throw ReleaseError(description: "Cannot create temporary Git export")
    }
    defer { try? files.removeItem(at: stream) }
    let writer = try FileHandle(forWritingTo: stream)
    defer { try? writer.close() }
    try run(
        [
            "git", "--no-replace-objects", "-C", source.path, "fast-export", "--use-done-feature",
            "--signed-tags=strip", "--signed-commits=strip", "--reencode=no",
        ] + refs, output: writer)
    let reader = try FileHandle(forReadingFrom: stream)
    defer { try? reader.close() }
    try run(["git", "-C", destination.path, "fast-import", "--quiet"], input: reader)
}

/// Returns the exact object IDs and names advertised by a bundle.
func bundleRefs(_ bundle: URL, at directory: URL) throws -> Set<Substring> {
    Set(try git(directory, "bundle", "list-heads", bundle.path).split(separator: "\n"))
}

/// Builds a standalone bundle and verifies its trees before exposing it as an output.
func build(_ source: URL, tags: [String], output: URL, previous: URL?, temporary: URL) throws {
    guard try git(source, "rev-parse", "--show-object-format") == "sha1" else {
        throw ReleaseError(description: "Canonical release checkout must use SHA-1")
    }
    let converted = temporary.appendingPathComponent("converted")
    let roundTrip = temporary.appendingPathComponent("round-trip")
    let empty = temporary.appendingPathComponent("bundle-check")
    let stream = temporary.appendingPathComponent("export")
    let candidate = temporary.appendingPathComponent("candidate.bundle")
    let refs = tags.map { "refs/tags/\($0)" }
    try initialize(converted, format: "sha256")
    try initialize(roundTrip, format: "sha1")
    try initialize(empty, format: "sha256")
    try convert(refs, from: source, to: converted, stream: stream)
    try convert(refs, from: converted, to: roundTrip, stream: stream)
    for ref in refs {
        let expression = "\(ref)^{tree}"
        guard try git(source, "rev-parse", expression) == git(roundTrip, "rev-parse", expression) else {
            throw ReleaseError(description: "Converted tree diverges from canonical \(ref)")
        }
    }
    try run(["git", "-C", converted.path, "bundle", "create", "--version=3", candidate.path] + refs)
    try git(empty, "bundle", "verify", candidate.path)
    if let previous {
        try git(empty, "bundle", "verify", previous.path)
        guard try bundleRefs(previous, at: empty).isSubset(of: bundleRefs(candidate, at: empty)) else {
            throw ReleaseError(description: "Converted IDs differ from the previous release bundle")
        }
    }
    try files.moveItem(at: candidate, to: output)
    print("Verified \(tags.count) converted release trees")
}

// MARK: - Publication

/// Downloads exactly one named asset into an empty directory.
func download(_ version: String, into directory: URL) throws -> URL {
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    try release("download", version, "--pattern", bundleName, "--dir", directory.path)
    return directory.appendingPathComponent(bundleName)
}

/// Reads the draft or published release and rejects ambiguous lookup failures.
func lookup(_ version: String) throws -> Release? {
    let json = try release("view", version, "--json", "isDraft,isImmutable,assets", missingIsAllowed: true)
    return json.isEmpty ? nil : try JSONDecoder().decode(Release.self, from: Data(json.utf8))
}

/// Confirms the checked-out tag is the canonical tag associated with the GitHub release.
func verifyCanonicalTag(_ version: String, source: URL) throws {
    let ref = "refs/tags/\(version)"
    let local = try git(source, "rev-parse", "--verify", ref)
    let remote = try git(source, "ls-remote", "--refs", "https://\(releaseRepository).git", ref)
    guard remote == "\(local)\t\(ref)" else {
        throw ReleaseError(description: "Canonical \(ref) does not match the release checkout")
    }
}

/// Publishes only a matching draft and verifies the immutable release on every run.
func publish(_ version: String, notes: String, source: URL, tags: [String], temporary: URL) throws {
    try verifyCanonicalTag(version, source: source)
    let previousVersion = tags.dropLast().last
    var previous: URL?
    if let previousVersion, !precedes(previousVersion, firstBundleVersion) {
        let asset = try download(previousVersion, into: temporary.appendingPathComponent("previous"))
        try release("verify-asset", previousVersion, asset.path)
        previous = asset
    }
    let bundle = temporary.appendingPathComponent(bundleName)
    try build(source, tags: tags, output: bundle, previous: previous, temporary: temporary)
    let existing = try lookup(version)
    if existing == nil {
        try release("create", version, "--draft", "--verify-tag", "--title", version, "--notes-file", notes)
    }
    if existing?.isDraft != false {
        if existing?.assets.contains(where: { $0.name == bundleName }) == true {
            let draft = try download(version, into: temporary.appendingPathComponent("draft"))
            guard try Data(contentsOf: draft) == Data(contentsOf: bundle) else {
                throw ReleaseError(description: "Draft asset differs from the verified bundle")
            }
        } else {
            try release("upload", version, bundle.path)
        }
        try release("edit", version, "--draft=false", "--verify-tag", "--title", version, "--notes-file", notes)
    }
    guard try lookup(version)?.isImmutable == true else {
        throw ReleaseError(description: "Release \(version) must be immutable")
    }
    try verifyCanonicalTag(version, source: source)
    let published = try download(version, into: temporary.appendingPathComponent("published"))
    try release("verify-asset", version, published.path)
    guard try bundleRefs(published, at: source) == bundleRefs(bundle, at: source) else {
        throw ReleaseError(description: "Published bundle refs differ from the verified bundle")
    }
    print("Verified the published \(version) bundle and release attestation")
}

/// Validates the requested tag and runs the local or publishing workflow.
func main() throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard [3, 4].contains(arguments.count), ["build", "publish"].contains(arguments[0]),
        arguments.count == 3 || arguments[0] == "build"
    else {
        throw ReleaseError(
            description: "Use build <version> <output> [previous-bundle] or publish <version> <notes-file>")
    }
    let version = arguments[1]
    let source = URL(fileURLWithPath: files.currentDirectoryPath)
    guard try git(source, "rev-parse", "--is-shallow-repository") == "false" else {
        throw ReleaseError(description: "Bundle generation requires the full canonical release history")
    }
    let tags = try releaseTags(source, version: version)
    let expected = try git(source, "show", "refs/tags/\(version):VERSION")
    guard tags.last == version, version == expected else {
        throw ReleaseError(description: "Requested tag must match its committed VERSION")
    }
    let temporary = files.temporaryDirectory.appendingPathComponent("guidelines-release-\(UUID().uuidString)")
    try files.createDirectory(at: temporary, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: temporary) }
    if arguments[0] == "publish" {
        try publish(version, notes: arguments[2], source: source, tags: tags, temporary: temporary)
    } else {
        let previous = arguments.count == 4 ? URL(fileURLWithPath: arguments[3]) : nil
        try build(
            source, tags: tags, output: URL(fileURLWithPath: arguments[2]), previous: previous, temporary: temporary)
    }
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data("Release failed: \(error)\n".utf8))
    exit(1)
}
