#!/usr/bin/env swift
import Foundation

let files = FileManager.default
let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let bundleName = "agent-guidelines-sha256.bundle"

/// A failed dual-format regression test.
struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// Requires the expected case and includes its diagnostic on failure.
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Failure(description: message) }
}

/// Runs a test command with isolated Git settings and an optional expected error.
@discardableResult
func run(
    _ arguments: [String], at root: URL, environment: [String: String] = [:], error: String? = nil,
    input: FileHandle? = nil, output: FileHandle? = nil
) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.currentDirectoryURL = root
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    var configuration = ProcessInfo.processInfo.environment
    configuration.merge([
        "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_AUTHOR_NAME": "Guideline Test", "GIT_AUTHOR_EMAIL": "test@example.invalid",
        "GIT_COMMITTER_NAME": "Guideline Test", "GIT_COMMITTER_EMAIL": "test@example.invalid",
        "GIT_DEFAULT_HASH": "sha256",
    ]) { _, fixture in fixture }
    configuration.merge(environment) { _, fixture in fixture }
    process.environment = configuration
    process.standardInput = input
    process.standardOutput = output ?? pipe.fileHandleForWriting
    process.standardError = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    if let error {
        try require(process.terminationStatus != 0 && text.contains(error), "Expected \(error), got: \(text)")
    } else {
        try require(process.terminationStatus == 0, "\(arguments.joined(separator: " ")): \(text)")
    }
    return text
}

/// Runs Git in a fixture repository.
@discardableResult
func git(_ directory: URL, _ arguments: String...) throws -> String {
    try run(["git"] + arguments, at: directory)
}

/// Writes a tracked fixture file without changing unrelated paths.
func write(_ value: String, _ path: String, at root: URL) throws {
    try value.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
}

/// Provides a deterministic GitHub boundary for hosted-format and asset-verification tests.
func fixtureGitHub(_ fixture: URL) throws {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let environment = ProcessInfo.processInfo.environment
    if arguments == [
        "api", "--hostname", "github.com", "repos/example/consumer/hash-algorithm", "--jq", ".hash_algorithm",
    ] {
        if let result = environment["GUIDELINES_TEST_HOST_FORMAT"] {
            print(result)
            return
        }
        throw Failure(description: "Hosted format unavailable")
    }
    guard arguments.count >= 4, Array(arguments.prefix(1)) == ["release"],
        arguments.contains("github.com/thatfactory/agent-guidelines")
    else {
        throw Failure(description: "Unexpected GitHub command")
    }
    let original = fixture.appendingPathComponent(arguments[2]).appendingPathComponent(bundleName)
    switch arguments[1] {
    case "download":
        guard let directory = arguments.last else { throw Failure(description: "Missing bundle destination") }
        let destination = URL(fileURLWithPath: directory).appendingPathComponent(bundleName)
        if environment["GUIDELINES_TEST_TAMPER"] == "1" {
            try "altered".write(to: destination, atomically: true, encoding: .utf8)
        } else {
            guard files.fileExists(atPath: original.path) else { throw Failure(description: "Release asset missing") }
            try files.copyItem(at: original, to: destination)
        }
    case "verify-asset":
        let downloaded = URL(fileURLWithPath: arguments[3])
        guard try Data(contentsOf: downloaded) == Data(contentsOf: original) else {
            throw Failure(description: "Asset attestation mismatch")
        }
    default:
        throw Failure(description: "Unexpected release command")
    }
}

/// Creates two independent published bundles and exercises their normal consumer entry points.
func testFormats(in temporary: URL) throws {
    let canonical = temporary.appendingPathComponent("canonical")
    try run(["git", "init", "--quiet", "--object-format=sha1", canonical.path], at: temporary)
    let verifier = source.appendingPathComponent("Scripts/verify_consumer_git.swift").path
    let builder = source.appendingPathComponent("Scripts/build_sha256_bundle.swift").path
    let versions = ["0.0.54", "0.0.55"]
    var previous: URL?
    var bundles: [URL] = []
    for version in versions {
        try write(version + "\n", "VERSION", at: canonical)
        try write("Release \(version)\n", "README.md", at: canonical)
        try git(canonical, "add", ".")
        try git(canonical, "commit", "--quiet", "-m", version)
        try git(canonical, "tag", "-a", version, "-m", version)
        let directory = temporary.appendingPathComponent(version)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        let bundle = directory.appendingPathComponent(bundleName)
        try run([builder, "build", version, bundle.path] + (previous.map { [$0.path] } ?? []), at: canonical)
        previous = bundle
        bundles.append(bundle)
    }
    let bin = temporary.appendingPathComponent("bin")
    try files.createDirectory(at: bin, withIntermediateDirectories: false)
    try files.createSymbolicLink(
        at: bin.appendingPathComponent("gh"), withDestinationURL: URL(fileURLWithPath: #filePath))
    let environment = [
        "GUIDELINES_TEST_GH_FIXTURE": temporary.path,
        "PATH": bin.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"),
        "GIT_CONFIG_COUNT": "1",
        "GIT_CONFIG_KEY_0": "url.\(canonical.path).insteadOf",
        "GIT_CONFIG_VALUE_0": "https://github.com/thatfactory/agent-guidelines.git",
    ]
    for format in ["sha1", "sha256"] {
        let consumer = temporary.appendingPathComponent(format)
        try run(["git", "init", "--quiet", "--object-format=\(format)", consumer.path], at: temporary)
        let formatCheck = [verifier, "format", consumer.path]
        if format == "sha1" {
            try run(formatCheck, at: consumer, error: "Expected sha256")
            try run(formatCheck + ["sha1"], at: consumer)
        } else {
            try run(formatCheck, at: consumer)
        }
        try git(consumer, "remote", "add", "origin", "git@github.com:example/consumer.git")
        let hosted = environment.merging(["GUIDELINES_TEST_HOST_FORMAT": format]) { _, format in format }
        try run(formatCheck + [format], at: consumer, environment: hosted)
        try run(formatCheck + [format], at: consumer, environment: environment, error: "Hosted format unavailable")
        let otherFormat = format == "sha1" ? "sha256" : "sha1"
        let mismatch = environment.merging(["GUIDELINES_TEST_HOST_FORMAT": otherFormat]) { _, format in format }
        try run(formatCheck + [format], at: consumer, environment: mismatch, error: "but the local Git format is")
        try git(consumer, "remote", "remove", "origin")

        try write("AgentGuidelines/** linguist-generated\n", ".gitattributes", at: consumer)
        try git(consumer, "add", ".gitattributes")
        try git(consumer, "commit", "--quiet", "-m", "Create consumer")
        let base = try git(consumer, "rev-parse", "HEAD")
        let oldSource = format == "sha1" ? canonical.path : bundles[0].path
        let newSource = format == "sha1" ? canonical.path : bundles[1].path
        try git(
            consumer, "subtree", "add", "--prefix=AgentGuidelines", oldSource, "refs/tags/\(versions[0])", "--squash")
        let fresh = temporary.appendingPathComponent("\(format)-fresh")
        try git(temporary, "clone", "--quiet", "--no-local", consumer.path, fresh.path)
        let provenance = [verifier, "provenance", fresh.path, "HEAD"]
        try run(provenance, at: fresh, environment: environment)
        try git(fresh, "subtree", "pull", "--prefix=AgentGuidelines", newSource, "refs/tags/\(versions[1])", "--squash")
        try run(provenance, at: fresh, environment: environment)
        if format == "sha256" {
            let tampered = environment.merging(["GUIDELINES_TEST_TAMPER": "1"]) { _, value in value }
            try run(provenance, at: fresh, environment: tampered, error: "Asset attestation mismatch")
            try run(provenance + ["0.0.56"], at: fresh, environment: environment, error: "Release asset missing")
            try run(provenance + ["0.0.54"], at: fresh, environment: environment, error: "couldn't find remote ref")
        }
        try write("Changed consumer file\n", "AgentGuidelines/README.md", at: fresh)
        try run(provenance, at: fresh, environment: environment)
        try git(fresh, "commit", "--quiet", "-am", "Diverge from release")
        try run(provenance, at: fresh, environment: environment, error: "differs from release")
        try write("*.md text\n", ".gitattributes", at: fresh)
        try git(fresh, "commit", "--quiet", "-am", "Remove required rule")
        try run(provenance, at: fresh, environment: environment, error: "Missing committed")

        let squashed = temporary.appendingPathComponent("\(format)-squashed")
        try git(temporary, "clone", "--quiet", "--no-local", consumer.path, squashed.path)
        let imported = try git(squashed, "rev-parse", "HEAD")
        try git(squashed, "checkout", "--quiet", "--detach", base)
        try git(squashed, "merge", "--squash", imported)
        try git(squashed, "commit", "--quiet", "-m", "Squash the subtree PR")
        let squashedProvenance = [verifier, "provenance", squashed.path, "HEAD"]
        try run(squashedProvenance, at: squashed, environment: environment)
        try run(
            ["git", "subtree", "pull", "--prefix=AgentGuidelines", newSource, "refs/tags/\(versions[1])", "--squash"],
            at: squashed, error: "was never added")
        try git(squashed, "rm", "-rq", "--", "AgentGuidelines")
        try git(squashed, "commit", "--quiet", "-m", "Remove previous subtree")
        try git(
            squashed, "subtree", "add", "--prefix=AgentGuidelines", newSource, "refs/tags/\(versions[1])", "--squash")
        try run(squashedProvenance, at: squashed, environment: environment)
    }

    let original = temporary.appendingPathComponent("sha1")
    let migrated = temporary.appendingPathComponent("migrated")
    let transfer = temporary.appendingPathComponent("consumer.export")
    try require(files.createFile(atPath: transfer.path, contents: nil), "Cannot create fixture export")
    let writer = try FileHandle(forWritingTo: transfer)
    defer { try? writer.close() }
    try run(["git", "fast-export", "--all"], at: original, output: writer)
    try git(temporary, "init", "--quiet", "--object-format=sha256", migrated.path)
    let reader = try FileHandle(forReadingFrom: transfer)
    defer { try? reader.close() }
    try run(["git", "fast-import", "--quiet"], at: migrated, input: reader)
    let branch = try git(original, "branch", "--show-current")
    try git(migrated, "checkout", "--quiet", branch)
    let provenance = [verifier, "provenance", migrated.path, "HEAD"]
    try run(provenance + [versions[1]], at: migrated, environment: environment)
    try run(
        [
            "git", "subtree", "pull", "--prefix=AgentGuidelines", bundles[1].path, "refs/tags/\(versions[1])",
            "--squash",
        ],
        at: migrated, error: "could not rev-parse split hash")
    try git(migrated, "rm", "-rq", "--", "AgentGuidelines")
    try git(migrated, "commit", "--quiet", "-m", "Remove previous subtree")
    try git(
        migrated, "subtree", "add", "--prefix=AgentGuidelines", bundles[1].path, "refs/tags/\(versions[0])", "--squash")
    let fresh = temporary.appendingPathComponent("migrated-fresh")
    try git(temporary, "clone", "--quiet", "--no-local", migrated.path, fresh.path)
    try git(
        fresh, "subtree", "pull", "--prefix=AgentGuidelines", bundles[1].path, "refs/tags/\(versions[1])", "--squash")
    try run([verifier, "provenance", fresh.path, "HEAD"], at: fresh, environment: environment)
}

/// Runs the tests or the isolated GitHub fixture process.
func main() throws {
    if let fixture = ProcessInfo.processInfo.environment["GUIDELINES_TEST_GH_FIXTURE"] {
        try fixtureGitHub(URL(fileURLWithPath: fixture))
        return
    }
    let temporary = files.temporaryDirectory.appendingPathComponent("guidelines-format-tests-\(UUID().uuidString)")
    try files.createDirectory(at: temporary, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: temporary) }
    try testFormats(in: temporary)
    print("Passed dual-format release, provenance, repository audit, and migration tests")
}

do {
    try main()
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
