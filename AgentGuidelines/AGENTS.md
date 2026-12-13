# Agent Guidelines

<!-- BEGIN THATFACTORY TASK CHECKOUT CONTRACT v1 -->
## Task checkout

Before starting a new implementation task, inspect the existing checkout for staged, unstaged, and untracked changes. By default, use that same checkout once it is clean. Create and switch to a task branch based on the current default-branch tip (for example, up-to-date `main` or freshly fetched `origin/main`). Create a linked Git worktree only when the owner explicitly requests one for this task. In that case, create the task branch in the requested worktree and preserve the original checkout.

If the checkout where the work must happen is dirty or another obstruction prevents a clean start, stop work on the task or goal before switching branches or editing files. Identify the affected paths or blocker and ask the owner how to proceed, including whether specific changes may be discarded. Preserve the checkout until the owner answers. Do not stash, commit, carry over, or discard existing changes, or create another checkout to bypass the decision.
<!-- END THATFACTORY TASK CHECKOUT CONTRACT v1 -->

## Purpose

This public repository is the versioned source of truth for reusable ThatFactory agent guidance. Keep it generic enough to apply to multiple applications and Swift packages. Product decisions, concrete project paths, and exceptions belong in each consumer repository.

## Sources of truth

- Use official Apple documentation for Apple APIs and Xcode behavior.
- Distill durable policy from Xcode-provided skills; do not copy exported Apple skills into this repository.
- Do not include private company information, credentials, personal absolute paths, or consumer-specific implementation details.
- When shared and consumer guidance differ, the consumer's nearest applicable `AGENTS.md` is the explicit specialization.
- Before changing this repository, verify that the consumer's checked-in guidelines version is current where applicable.

## Documentation changes

- Keep each rule in the narrowest relevant guide and link to it rather than duplicating it.
- Use physical folder terminology for Xcode projects. Do not call filesystem folders Xcode groups.
- Keep examples generic and concise.
- Use relative Markdown links inside this repository.
- Update `README.md` when adding, moving, or removing a guide.
- Keep the README guideline catalog sorted alphabetically by link label.
- Update `CHANGELOG.md` and `VERSION` for a release.
- When releasing a new version, update the version in both the README installation command and the README consumer-update command. Keep both commands aligned with the new release, for example:

  ```sh
  git subtree add \
    --prefix=AgentGuidelines \
    https://github.com/thatfactory/agent-guidelines.git \
    <version> \
    --squash

  git subtree pull \
    --prefix=AgentGuidelines \
    https://github.com/thatfactory/agent-guidelines.git \
    <version> \
    --squash
  ```

## Repository scripts

- Write new repository-owned executable scripts in Swift using the standard library and Foundation.
- `Scripts/swift_format.sh` is the sole retained shell-script exception because it is the existing command wrapper around Xcode's `swift-format`; do not use it as precedent for new shell automation.
- Do not add Python, Ruby, JavaScript, or other scripting-language runtimes for repository automation.

## Implementation flow

1. Read the applicable repository instructions and inspect the working tree. Make a focused change, review the diff, and run the relevant local checks.
2. For pull requests, follow the managed Pull Request Lifecycle below. Merge and publish only within the task or standing repository authorization and after the applicable checks pass.
3. After a merge, verify the merge commit and post-merge CI. For a direct push, verify that the intended commit reached the remote default branch. When the task includes a release, verify publication on the applicable registry or release channel.
4. Before closing the task, return the original checkout to the default branch, fast-forward it from its upstream, and prune stale remote-tracking refs. Remove only task branches confirmed merged. For a squash merge, verify that the local branch tip matches the final head of the merged PR. Confirm remote branch removal when GitHub is configured to delete merged branches. Preserve unrelated work. If the checkout is dirty, another worktree uses the branch, or the default branch cannot fast-forward, stop the affected cleanup and report the blocker.

<!-- THATFACTORY CODEX REVIEW POLICY profile=central revision=4 source=local -->
<!-- BEGIN THATFACTORY CODE REVIEW CONTRACT v3 -->
## Code Review Rules

Report only substantiated P0/P1 defects introduced or materially exposed by this change. Require a concrete, reachable failure in a supported use case or documented threat model, with serious impact such as a security-boundary bypass, durable data loss or corruption, a crash or deadlock in an important workflow, loss of availability, or a serious compatibility regression. An acceptance-criterion violation alone does not establish P1 severity.

For each finding, state severity, preconditions, execution path, impact, evidence, and actionable remediation. Group manifestations of one root cause. Report substantiated blockers together. Omit unsolicited P2/P3 observations, style preferences, speculative hardening, optional tests, and refactors. A clean review means no unresolved P0/P1 blockers, not perfect software.

A follow-up review covers unresolved P0/P1 findings, changes since the previous reviewed commit, and directly affected code. Do not restart a full review of unchanged code. New follow-up findings must be P0/P1 defects introduced by remediation or genuinely hidden by the previous blocker.
<!-- END THATFACTORY CODE REVIEW CONTRACT v3 -->

<!-- BEGIN THATFACTORY PR LIFECYCLE CONTRACT v4 -->
## Pull Request Lifecycle

Finish implementation, inspect the diff, and run relevant local validation before opening a ready-for-review PR. Use drafts for incomplete preparation. Keep the review head stable while the initial review runs. Select the initial Codex review method using `git rev-parse --show-object-format`. Use local Codex `/review` for SHA-256 repositories and the hosted review workflow for SHA-1 repositories.

Before each local review, verify that the executable running it matches the latest stable Codex CLI release from `openai/codex`. Record the installed version, upstream release tag, and check time in the PR. If the versions differ or freshness cannot be verified, keep the review pending until the check passes.

For local review, use a clean checkout at the exact PR head. Fetch the target branch from the base repository and verify its tip against the PR base. Explicitly select `gpt-6.2-sol` with `high` reasoning effort by default or `xhigh` when warranted. Set the session model, `review_model`, and effort for the review invocation. Run `/review` against the verified branch or use `codex review` with `--base <fetched-base-ref>` to cover the full PR diff. Record the observed model and effort, method, full base and head commit IDs, outcome, and P0/P1 dispositions in the PR. If the required settings are unavailable or unverified, leave the review pending without substituting a model. A completed, verified local review satisfies the Codex review step. Missing, failed, or stale evidence leaves it pending. Apply the existing remediation rules when the base or head changes.

For hosted review, establish configuration from repository-specific evidence and mark the PR ready before waiting. Use one automatic review as the initial review. Avoid duplicate manual requests or repeated draft/ready toggles. Verify the bot, PR, review round, and reviewed commit using PR/request-comment reactions, review submissions, inline threads, and checks. Eyes means processing. A thumbs-up means no suggestions only for its verified review round. Historical reactions, missing comments, and elapsed time never certify a newer head. Monitor at most five minutes total with bounded, non-accelerating polls. Timeout leaves a required gate unresolved.

Batch accepted P0/P1 fixes, verify them locally, rerun affected checks, and disposition and resolve every review thread. A completed initial review plus an explicitly recorded, locally verified remediation-only delta can satisfy the review gate. Keep the review record tied to the actual reviewed head. New unrelated scope belongs in another PR. Request at most one delta-scoped verification only when the owner explicitly authorizes it. Do not request reviews after every fix or casually mention the bot to start extra work. Separate Security Review is manual and requires explicit owner instruction.

Before merge, rerun the latest published review-policy check, confirm no required review is pending, no unresolved P0/P1 blocker remains, every thread is dispositioned and resolved, required checks pass on the current head, and existing human approval or merge authorization is satisfied. A bot thumbs-up is not a substitute for required GitHub approval. Opening a PR does not authorize merging it.
<!-- END THATFACTORY PR LIFECYCLE CONTRACT v4 -->

## Validation

Run:

```sh
Scripts/validate_ci_runners.swift
Scripts/validate_guidelines.swift
Tests/run_tests.swift
Tests/run_review_policy_tests.swift
Tests/run_git_format_tests.swift
Scripts/sync_codex_review_policy.swift check --local-source . --profile central
```

Fix every validation failure before releasing a version.

## Consumer pull-request review scope

When reviewing a consumer pull request, exclude `AgentGuidelines/**` from substantive review after verifying exact tagged-tree provenance at the PR head. Follow the [same-format release verification](Guidelines/GitHub/PullRequests.md#consumer-subtree-review-scope) for the committed `VERSION`, subtree tree, and `.gitattributes` rule. If provenance cannot be verified, review the subtree contents and stop the merge. Report substantive guideline feedback against the central `agent-guidelines` pull request.

## Releases

- Use semantic versioning.
- Create a Git tag and GitHub release matching `VERSION`.
- Consumer repositories adopt releases deliberately through Git subtree updates.
- Follow [the pull-request review workflow](Guidelines/GitHub/PullRequests.md) before merging any release change.

## Repository review configuration

Automatic Codex PR review is enabled. Use all PR authors and the opening/ready trigger, keep exhaustive review off, and keep separate Security Review manual. Apply the managed lifecycle and [review-policy integration](ReviewPolicy/README.md).

## CI runner trust boundary

Trusted pushes to this repository's branches produce the `Review policy` check for the exact PR head and for `main`. Release validation runs on trusted tag pushes. Use `[self-hosted, macOS, ARM64]` for these jobs. Keep GitHub approval required for all external contributors. Review a proposed fork change before bringing it onto a maintainer-controlled branch for validation. Never approve execution of fork workflows on persistent runners.
