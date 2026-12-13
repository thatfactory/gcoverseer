# Codex Review Policy

The [canonical policy](Policy.md) contains the only authored reviewer and PR-lifecycle contracts. [VERSION](VERSION) is its independent positive integer revision. Full consumers adopt engineering guides through `AgentGuidelines/`; review-only consumers install the two managed sections directly in root `AGENTS.md` and a small CI integration. The central root, global review instructions, and full consumer template mirror this canonical text and are validated together. A Markdown link is navigation, not an instruction include.

## Profiles and synchronization

Start a review-only repository with a root `AGENTS.md` describing its actual purpose and local constraints. Do not install unrelated Apple development guidance. Run the central synchronizer against the consumer:

```sh
Scripts/sync_codex_review_policy.swift update --consumer-root <repository> --profile review-only
Scripts/sync_codex_review_policy.swift check --consumer-root <repository> --profile review-only
```

Use `--profile full` for a repository with an `AgentGuidelines/` subtree. Repeated `--consumer-root` options synchronize several repositories against one source resolution. The synchronizer updates only the provenance comment and complete managed contracts; it preserves local instructions, removes obsolete/duplicate complete contracts, and refuses malformed marker pairs. `check` never writes files. Review-only consumers need no vendored directory, formatter setup, or completion-audit symlink.

For either profile, check the consumer's Git object format during setup. In a SHA-256 GitHub repository, complete the [repository-specific Codex Cloud setup](../Guidelines/GitHub/PullRequests.md#configure-automatic-review-for-sha-256-repositories) and record the result. A successful policy sync or CI check supplies no evidence about the cloud setting.

The provenance comment records profile, policy revision, and the exact published source commit. Latest-policy verification always uses `thatfactory/agent-guidelines`. `--policy-repository` exists for isolated test fixtures; production CI never accepts a consumer-controlled repository override. Source documents are data and are never executed. `--local-source` is restricted to central/template development, whose source is `local` because a commit cannot contain its own hash; it cannot satisfy a consumer's published-provenance check.

## CI and freshness

Run the shared `.github/actions/codex-review-policy` composite action from an immutable full commit SHA, with `profile: full` or `profile: review-only`. Run it after checkout on an existing Swift-capable job or a dedicated job, following the [review policy runner rules](../Guidelines/CICD.md#review-policy-runners) for the entire required check. The caller's workflow controls runner placement. The action fails on any runner outside self-hosted macOS and validates each checked-in job against the [runner placement and exception policy](../Guidelines/CICD.md#macos-runner-selection). Include the validator among the prerequisites of the required `Review policy` check and report failure if any prerequisite fails, is cancelled, or is unexpectedly skipped. A repository whose only validation is the policy action can give that job the required check name. The action executes Swift validators from the pinned commit. It reads canonical policy text and, when needed, the pinned definitions of external reusable workflows. Do not run consumer scripts to validate policy text.

The validator resolves the highest published `codex-review-vN` tag once per invocation, fetches it into a temporary SHA-1 repository for either consumer format, verifies the fetched tag object, peels its commit, checks that `ReviewPolicy/VERSION` agrees, and compares the exact managed contracts and provenance. Missing, modified, obsolete, or duplicated sections, incorrect profile or source, older policy revisions, unavailable sources, and uncertain tag identity fail closed. To adopt per-job exception enforcement, pin the full commit SHA of release 0.0.61 or later. Commit any required exception records and workflow adjustments together with the pin. Earlier pins retain their original validation behavior. Guidelines releases that keep the review-policy revision intact do not force a managed-contract sync.

A green CI run cannot invalidate itself when a later policy tag appears. The executor must rerun the latest-policy check immediately before merge. Publishing a policy revision includes a coordinated consumer rollout; CI never edits files, opens PRs, or merges updates itself. Keep consumer inventories and private repository names in the authorized local task, not in this public repository.

The required `Review policy` check validates the checked-in contracts and their provenance. The [PR review workflow](../Guidelines/GitHub/PullRequests.md#select-the-review-method) supplies review evidence separately. The merger checks the local review record on SHA-256 PRs. When adopting a policy-text revision, the existing compatible action pin will discover the new tag on its next run.

Follow the [CI/CD setup checklist](../Guidelines/CICD.md#required-review-policy-check) to enroll a new repository in the organization ruleset through `review_policy_enabled`.

## Publishing and bootstrapping

Change the canonical contracts, increment the independent policy revision, synchronize mirrors, and validate through the central PR. Prepare the regular guidelines release metadata as usual. After the reviewed release commit is merged and validated, publish its normal guidelines tag/release, then create the immutable `codex-review-vN` tag at that same commit. Never move a published policy tag. Only policy changes need a new policy tag; all other guidelines releases retain the existing policy revision.

The central PR and release validation use owned local policy data, allowing a new revision to be tested before publication. The first consumer rollout starts only after the policy tag is public. Central development commands are:

```sh
Scripts/sync_codex_review_policy.swift update --local-source . --profile central
Scripts/sync_codex_review_policy.swift update --local-source . --profile template --agents-file Templates/AGENTS.md
Scripts/sync_codex_review_policy.swift check --local-source . --profile central
```

After the new tag is public, update full consumers through the [verified subtree update](../README.md#update-a-consumer) and synchronize their managed contracts and provenance. Review-only consumers synchronize the managed contracts and provenance directly. Prioritize consumers with active PRs whose review method changed. Bring the update into open PRs, rerun policy validation on the resulting heads, and follow the review rules for those heads before merge.

Synchronize the global template's review-only section from the same canonical reviewer block. Copy the global template into user-level Codex instructions and copy only its reviewer section into Settings → Code Review → Review Instructions for reviews started with Review with Codex. The repository's managed contracts govern the hosted workflow. Follow the [hosted setup guidance](../Guidelines/GitHub/PullRequests.md#hosted-codex-review) for SHA-1 and record repository-specific settings outside managed contracts.
