# CI/CD

## Workflow principles

- Keep CI deterministic and reproducible through declared inputs, compiler settings, and validation, using the [runner toolchain policy](#runner-toolchain).
- Treat warnings introduced by a change as failures even when the compiler does not.
- Prefer the smallest permissions required by each workflow and job.
- For a new workflow, use the latest stable major version of every GitHub Action available at the time of creation.
- Do not copy an older major version into a fresh workflow unless a documented compatibility constraint requires it.
- For existing workflows, review action release notes and update deliberately rather than allowing runtime deprecation warnings to accumulate.
- Pin third-party actions to an intentional version and review updates.
- Do not place secrets in workflow files, logs, fixtures, or command arguments that may be echoed.
- Keep release workflows separate from pull-request validation when their permissions differ.

## GitHub repository maintenance

For active organization repositories, enable automatic deletion of merged head branches and keep scheduled workflows available. Automatically re-enable workflows disabled for inactivity. Preserve deliberate disables and report unfamiliar states for inspection.

Set the organization's public-fork workflow approval policy and each active public repository's policy to `all_external_contributors`. Repository administrators can override this organization default. For private repositories, keep fork PR workflows disabled at the organization level. Verify these distinct policies using the [GitHub Actions permissions API](https://docs.github.com/en/rest/actions/permissions).

Where an owner requests all-activity notifications, verify that owner's repository subscription. Watching is a user preference. Only use a credential for the intended account.

Run organization-wide maintenance on trusted self-hosted macOS from the protected default branch of a private operations repository. Enumerate the full repository inventory with pagination, report archived repositories separately, and identify any inaccessible or unverified scope. Before enabling repairs, run the complete job in report-only mode. Change only observed drift in authorized settings, verify each write by reading it back, and report errors even when the other checks succeed. Keep private repository names and results in the private operations repository.

## macOS runner selection

Run repository-defined GitHub Actions jobs on approved self-hosted capacity by default. Every job that can run on macOS uses approved self-hosted macOS unless it has a documented job-specific exception. This covers CI, validators, reporting and aggregate jobs, maintenance, and releases. An existing Ubuntu selector, ordinary queue delay, or offline runner does not justify moving work to GitHub-hosted capacity.

Permit a GitHub-hosted job only for a demonstrated requirement that approved self-hosted capacity cannot meet. Examples include an OS-specific build, a provider that requires a hosted runner for its publishing identity, and a read-only wait job that would otherwise occupy the only runner needed to produce the result it awaits. Scope the exception to the affected job. For [npm trusted publishing](https://docs.npmjs.com/trusted-publishers/#supported-cicd-providers), keep independent preflight and tests self-hosted. For a single-runner dependency, keep validation, signing, and deployment self-hosted.

Record each exception in the consumer's `.github/hosted-runner-exceptions.json`, keyed by the exact workflow filename and job ID. Give the concrete reason and a condition for revisiting or removing it. Omit the file when every job has verifiable self-hosted placement. For example:

```json
{
  "publish.yml": {
    "publish": {
      "reason": "npm requires GitHub-hosted execution for this OIDC publishing job.",
      "revisitWhen": "npm supports trusted publishing from our self-hosted runner."
    },
    "wait-for-candidate": {
      "reason": "This read-only job waits for candidate CI that needs our only Mac.",
      "revisitWhen": "Candidate completion can trigger the next job directly or independent runner capacity is available."
    }
  }
}
```

Select the repository's documented self-hosted macOS labels, verify the runner group grants access to the repository and workflow, and reuse a compatible job when practical. Busy or offline runners remain the configured target. If a job lacks approved compatible capacity, keep the affected validation blocked until the runner is available or the trust boundary is resolved.

Allow only trusted code and workflow definitions onto persistent runners. For public repositories that use persistent runners, confirm GitHub requires approval for all external contributors and never approve untrusted fork workflows for that runner. Use trusted pushes to maintainer-controlled branches to validate reviewed changes, or use an approved disposable or ephemeral self-hosted macOS runner isolated from the persistent pool. A reviewed fork contribution can move to a trusted branch after a maintainer verifies the exact changes and workflow definitions. Preserve the [runner trust boundary](#private-repository-dependencies) and keep the required check pending until an eligible run passes.

Run `Scripts/validate_ci_runners.swift` from a trusted guidelines checkout against the repository root before opening a PR and in CI. It verifies self-hosted placement or requires a matching exception for each job, including jobs reached through reusable workflows. A local call uses the checked-in definition. For an external call, pin the full Git commit so the audited jobs match what GitHub runs. The validator uses read-only GitHub CLI access to inspect that revision and nested calls. Key any external exception by the full `owner/repo/.github/workflows/file.yml@commit` reference and the executing job ID. An unreadable callee blocks validation. It rejects stale records and missing reasons or revisit conditions. Use explicit block mappings for workflow and job definitions. Selectors whose effective placement is variable or opaque require a job record and an [audit of every possible placement](../.agents/skills/agent-guidelines-audit/SKILL.md#audit-macos-runner-placement). Give self-hosted groups and matrices a literal `self-hosted` label where possible. GitHub-managed services without a repository-defined workflow selector are outside this check.

## Runner toolchain

Use the active Xcode and Swift toolchain supplied by the self-hosted runner. Log the selected developer directory, Xcode version/build, and Swift version so failures identify the actual environment. Let dependency resolution, compilation, tests, and required validation expose real incompatibilities after an update; a different version string alone must not fail a job.

Do not pin an exact Xcode release, build number, or bundled Swift compiler version by default. This applies to workflow conditions, equality or text checks, setup-action inputs, versioned installation paths, runner labels, and scripts invoked by CI. Do not replace an exact check with an allowlist or upper bound that still rejects a compatible newer toolchain. Preserve legitimate minimum tools versions, Swift language modes, SDK/deployment requirements, simulator destinations, and capability or first-launch checks. These express supported capabilities rather than the last environment an agent happened to validate.

A version pin is permitted only for a concrete repository-specific reason documented in that repository's `AGENTS.md` or linked durable build/CI documentation. Record the affected workflows and scripts, exact constraint, demonstrated incompatibility or external requirement, evidence, and the condition for revisiting or removing it. A historical upgrade target or a generic claim of reproducibility is not sufficient justification. Keep the exception as narrow as the demonstrated requirement, and report it during the completion audit.

Respect the runner's configured selection, including an inherited `DEVELOPER_DIR`. A process-scoped override for an explicitly requested toolchain investigation or upgrade is appropriate; it does not authorize adding a permanent CI pin or changing machine-global `xcode-select`. Record historical validation versions as evidence without turning them into future acceptance conditions.

For example, a workflow can report its environment without comparing version strings:

```yaml
- name: Log active toolchain
  run: |
    xcode-select -p
    xcodebuild -version
    xcrun swiftc --version
```

## Tooling and automation

Fastlane is forbidden in every ThatFactory project and has no exception path. Build repository-owned CI/CD and delivery automation with focused ThatFactory tooling such as `xcode-cloud-mcp` and `app-store-connect-mcp`, plus Swift scripts where repository-specific orchestration is needed.

Use Swift for new repository-owned executable scripts in Swift-focused applications, games, and packages. Prefer the Swift standard library and Foundation so automation uses the same native toolchain and dependency policy as the codebase. Convenience, familiarity, shorter code, or an existing interpreter is not a reason to choose another language.

Fall back to Python or a POSIX shell script only when the required behavior cannot be implemented with the repository's supported Swift toolchain and Foundation APIs. Document the exception in durable repository documentation in the same change, including the missing Swift capability, exact script and task scope, runtime and dependency requirements, security and maintenance impact, validation method, and condition for revisiting or removing the exception. Keep the fallback narrow; an existing non-Swift script does not authorize another one. The central `Scripts/swift_format.sh` command wrapper is the retained documented exception for invoking Xcode's `swift-format` modes.

## Private repository dependencies

The workflow repository's `GITHUB_TOKEN` does not grant access to private dependencies in sibling repositories. When Swift Package Manager or another build tool must clone private ThatFactory repositories, use a GitHub App installed on every required dependency repository. The app does not need access to the workflow repository unless that repository is also an intended token target. Grant the app only read access to repository contents, mint a short-lived installation token with `actions/create-github-app-token`, and list the exact dependency repositories in the action's `repositories` input. Do not use a personal access token, a long-lived machine credential, or an organization-wide token when the GitHub App can provide the required scope.

Expose the installation token only to steps that resolve or build the private dependencies. Supply HTTPS authentication through Git's process-level `GIT_CONFIG_COUNT`, `GIT_CONFIG_KEY_0`, and `GIT_CONFIG_VALUE_0` environment variables so the credential is not persisted in repository or global Git configuration. Keep the existing dependency URLs as `https://github.com/<owner>/<repository>` URLs. For example:

```yaml
- name: Create private dependency token
  id: private-dependencies
  uses: actions/create-github-app-token@v3
  with:
    client-id: ${{ vars.PRIVATE_DEPENDENCIES_APP_CLIENT_ID }}
    private-key: ${{ secrets.PRIVATE_DEPENDENCIES_APP_PRIVATE_KEY }}
    owner: ${{ github.repository_owner }}
    repositories: |
      first-private-package
      second-private-package
    permission-contents: read

- name: Test
  env:
    GIT_CONFIG_COUNT: 1
    GIT_CONFIG_KEY_0: url.https://x-access-token:${{ steps.private-dependencies.outputs.token }}@github.com/.insteadOf
    GIT_CONFIG_VALUE_0: https://github.com/
  run: swift test
```

The GitHub App's installation and repository selection are part of the security boundary. Consumer documentation must name the app variable and secret, list the private repositories the workflow requires, record the required `Contents: read` permission, and identify the jobs or steps that receive the token. Keep pull-request and protected-branch workflows consistent unless a documented trust boundary requires otherwise. Because `GIT_CONFIG_*` values are ordinary inherited environment variables, treat the credential-bearing resolve or build step and its complete subprocess tree as privileged. Tests, build scripts, SwiftPM plugins, and other code executed beneath that step must be trusted to receive read access to every repository in the token scope.

Repository secrets are unavailable to workflows triggered by pull requests from forks under the standard fork restrictions. A repository that accepts fork-originated or otherwise untrusted pull requests must keep a secretless validation path or deliberately skip private-dependency jobs with an explicit, documented condition. Untrusted code must not execute on a persistent self-hosted runner that is later reused for credential-bearing work. Follow [macOS runner selection](#macos-runner-selection) and use an isolated disposable or ephemeral self-hosted runner for untrusted macOS-capable code. For other operating systems, use an appropriately isolated runner. Keep affected required validation blocked when isolated execution is unavailable.

This trust rule is event-independent. Do not combine credentials with code that is not trusted at that privilege level under `pull_request`, `pull_request_target`, `issue_comment`, `workflow_run`, or another trigger. On self-hosted runners, do not expose the token to unrelated steps, caches, artifacts, logs, or persistent configuration; retain the action's default post-job token revocation.

## `ci-pr.yml`

Projects using GitHub Actions should keep pull-request validation in `.github/workflows/ci-pr.yml`, triggered by `pull_request` events for `opened`, `synchronize`, and `reopened` where the runner can safely execute those events. When the [runner trust boundary](#macos-runner-selection) requires trusted branch pushes, document how the push workflow supplies the required check for the PR head.

Apply [macOS runner selection](#macos-runner-selection) to all jobs and document self-hosted selectors under the repository's `Runner labels:`.

### Runner labels:

When a workflow uses self-hosted runners, document the labels required by each job in this section of the consumer's CI/CD guide. Always include `self-hosted` and add only stable capability or environment labels needed to select the runner, such as an operating system, architecture, toolchain, or signing capability. Keep machine names and changing fleet details out of shared guidance.

A typical Swift package validates:

- package resolution;
- build;
- Swift Testing tests;
- DocC generation when the package publishes documentation;
- repository-specific lint or validation scripts.

An Xcode application validates its declared scheme and test plan. Use the same project/workspace, configuration, and platform assumptions documented for local development.

Xcode projects and Swift packages must run on self-hosted macOS runners with the required Xcode, Swift toolchains, simulators, certificates, and signing environment. For Xcode projects, test with `xcodebuild test` and explicit simulators, then validate compilation with `xcodebuild build CODE_SIGNING_ALLOWED=NO` across the supported platforms. For Swift packages, use Swift Package Manager commands such as `swift test` and `swift build`. Packages may require the self-hosted signing environment for packaging or collection workflows. CI validates tests and compile health, not app-store distribution.

## `ci.yml`

Validation of merges to `main` should live in `.github/workflows/ci.yml`, triggered by `push` on `main`. Use the same build, test, lint, and platform coverage as pull-request validation unless the repository documents a deliberate difference.

## Required Review policy check

Publish one GitHub Actions check named `Review policy` for each eligible PR head and every push to the default branch. A trusted branch push can publish the check for the PR head when the workflow uses that event for runner isolation. Keep workflow-level path filters off the workflow that reports it so documentation-only and other small changes still receive the required check.

Run the [published policy validator](../ReviewPolicy/README.md#ci-and-freshness) alongside the repository's existing lint, test, and build jobs. A repository whose only validation is the policy validator can name that job `Review policy`. For workflows with multiple CI jobs, give the aggregate job this name and list every prerequisite by job ID, including the job that runs the policy validator. Keep the individual jobs visible in CI.

### Review policy runners

Apply [macOS runner selection](#macos-runner-selection) to the validator, the job that reports `Review policy`, and every job it depends on through `needs`, including reusable workflows and matrix jobs. The Swift validator and the shell-only aggregate both run on self-hosted macOS. This applies to policy-only repositories and to both pull-request and default-branch runs.

For example, when the required jobs use an approved macOS runner, the aggregate job also uses that runner pool:

```yaml
jobs:
  # Define validate-policy and test above this job.
  review-policy:
    name: Review policy
    needs: [validate-policy, test]
    if: ${{ always() }}
    runs-on: [self-hosted, macOS]
    permissions: {}
    steps:
      - name: Require CI to pass
        env:
          CI_PASSED: ${{ !contains(needs.*.result, 'failure') && !contains(needs.*.result, 'cancelled') && !contains(needs.*.result, 'skipped') }}
        run: test "$CI_PASSED" = true
```

Use `always()` so a failed prerequisite produces a failed check instead of a skipped check that GitHub can accept. Keep repository-specific fork handling explicit and follow the [runner trust boundary](#private-repository-dependencies) for any job that executes pull-request code. Publish the check from both workflows if pull-request and default-branch CI use separate files.

### New repository checklist

For repository creation and initial setup, apply the [Git object format default and verification](Git/Repositories.md#git-object-format-for-new-repositories) before enrolling in the review-policy ruleset.

1. Configure the review-policy validator and the `Review policy` check in CI. Verify the exact check name, GitHub Actions source, and runner assignment on the pull-request and default-branch runs that establish adoption.
2. In the organization settings, open Repository → Custom properties → Set values and set `review_policy_enabled` to `true` for the repository. The property defaults to `false`, and organization actors with permission manage its values. The `Codex review policy` ruleset requires the GitHub Actions `Review policy` check when this property is enabled. The `Default branch policy` provides the shared branch and pull-request protections.
3. Verify the default branch shows the inherited `Review policy` requirement in the repository’s rules settings. When migrating an existing repository, retire its old repository-level review rule only after the organization rule is effective and the replacement check is green on the default branch.

## Failure investigation

1. Use GitHub MCP connector tools to inspect check runs and logs for the failing commit or pull request.
2. Use `gh` for fast local triage when needed.
3. Reproduce locally with the exact build or test command shown in the failing job logs.

Useful commands:

```bash
gh run list --limit 10
gh run view <run-id>
gh run view <run-id> --log
```

Distinguish compiler errors from lint violations, test failures from simulator or runtime infrastructure failures, and single-job failures from cross-platform matrix failures. Identify the first meaningful failing step, fix the narrowest root cause, and re-run affected validation.

## Xcode Cloud delivery to TestFlight

Apple-platform projects can opt in to automatic internal delivery from the protected default branch and promote selected builds externally on explicit request. GitHub CI and the [Review policy check](#required-review-policy-check) continue to govern validation before merge. Keep workflow and tester-group identities, app and build IDs, and rollout evidence in consumer documentation. Use [App Store metadata](AppStore.md) for version-controlled `AppStore/` inputs and supply any required credentials through the tools' supported secret references.

1. **Trigger from the protected default branch.** Set **Branch Changes** to the exact default branch, commonly `main`. GitHub's merge rules govern what lands there. The condition responds to branch updates, including any permitted direct push. **Pull Request Changes** runs when a PR opens or updates. When every merge should build, leave file exclusions off, disable **Auto-cancel** to retain each run, and keep skip directives out of merge commits. A **Manual Start** condition can support recovery. [Apple's start conditions](https://developer.apple.com/documentation/xcode/configuring-start-conditions)
2. **Set archive eligibility for each platform.** Add an archive action with the appropriate scheme for each platform being delivered. Under **Deployment Preparation**, choose **TestFlight and App Store** (`APP_STORE_ELIGIBLE`) if the same binary may go to external testers. Choose **TestFlight (Internal Testing Only)** (`INTERNAL_ONLY`) for a binary that must stay internal. External testing of an internal-only upload requires a new eligible archive. Follow Apple's role requirements and restrict workflow editing where Apple requires it for App Review or notarization eligibility. [Apple's archive actions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-cloud-workflow-s-actions) · [Apple's distribution workflow requirements](https://developer.apple.com/documentation/xcode/creating-a-workflow-that-builds-your-app-for-distribution)
3. **Route each archive to internal testers.** Create or select an intended internal group and verify its membership. In the workflow editor in Xcode or App Store Connect, add a **TestFlight Internal Testing** post-action for each archive artifact and select its destination group. The archive setting controls eligibility, and the post-action controls delivery. Use Xcode Cloud MCP's `get_workflow_details` to verify supported fields such as the branch condition and archive actions. Verify saved post-actions in Apple's editor because the public workflow API omits that configuration. An empty or missing post-action array does not establish saved routing. [Apple's internal delivery workflow](https://developer.apple.com/documentation/xcode/distributing-your-xcode-cloud-builds-through-testflight) · [Internal tester groups](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/) · [Public workflow API fields](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-ciworkflows-_id_)
4. **Promote selected builds on explicit request.** Resolve the per-platform App Store Connect build IDs with `get_build_run_testflight_builds`. Pass the exact run, workflow, app, and platforms, plus the expected source ref and full commit SHA. Use the IDs of the verified eligible builds in App Store Connect MCP's plan and apply workflow to attach them to the intended external group. Attachment can advance review or testing. Read back each exact build and use a separate beta review submission plan if Apple's state calls for one. Verify review status and tester availability separately for each platform. An enabled public link supports enrollment when the group has an available, compatible build that meets the link criteria. [MCP TestFlight promotion procedure](https://github.com/thatfactory/app-store-connect-mcp/blob/main/Documentation/TestFlight.md) · [Apple's external testing workflow](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)

### Verify dispatch and delivery

- Record the full GitHub merge commit SHA and query the workflow with Xcode Cloud MCP's `list_build_runs` using `sourceCommitSha`. Verify that the automatic run reports the exact SHA, the canonical source ref such as `refs/heads/main`, and start reason `GIT_REF_CHANGE`. If there is no match, check the scan coverage and whether source provenance was missing. A `MANUAL` run can verify signing and upload while automatic dispatch remains unverified. GitHub CI reports its own results independently. [Xcode Cloud MCP run lookup](https://github.com/thatfactory/xcode-cloud-mcp)
- For each platform, confirm the archive succeeded, the exact App Store Connect build finished processing, and the internal post-action delivered it to the intended group. Verify group membership and availability to the intended testers. A successful upload can coexist with a queued or failed post-action. Saved routing alone verifies configuration.
- If a merge has no matching automatic run, verify that the saved workflow is enabled and check the primary GitHub repository connection, exact branch, file-change rule, and Auto-cancel setting. If the default all-files rule appears correct, try re-saving the native custom condition as **Start a Build → Any File → Any Folder**. The saved API rule uses `START_IF_ANY_FILE_MATCHES` with an all-files matcher. Verify recovery on the next real reviewed merge. A successful run after re-saving establishes observed recovery and leaves the cause of the missed dispatch unconfirmed. [Apple's file and folder conditions](https://developer.apple.com/documentation/xcode/configuring-start-conditions#Monitor-or-ignore-specific-files-and-folders)

## Releases

- A release tag and GitHub release must match the intended semantic version.
- Release notes summarize user- or integrator-relevant changes since the previous release.
- Use a notes file for multiline CLI release descriptions.
- Do not publish a release from an unverified or dirty worktree.
- Follow the consumer's local instructions for deployment, signing, notarization, App Store, or documentation publishing steps.
