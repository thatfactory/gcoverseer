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
