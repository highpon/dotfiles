---
name: pr-create
description: >-
  Drafts a GitHub Pull Request grounded in the actual git diff, commits, and repository PR template
  (if present), iteratively submits the PR title and body to a smarter/stronger independent model
  until passing quality gates (0 Critical/Major issues and score at least 85/100, up to 3 rounds),
  then pushes the branch, creates the PR via `gh pr create`, and opens the created PR in the
  browser. Trigger whenever the user asks to create, open, raise, or submit a Pull Request or PR —
  including phrases like "PRを作って", "PRを作成", "プルリク出して", "draft PR作って", "open a PR",
  "create a pull request", "raise a PR", or "submit this as a PR". Skip for read-only reviews of
  existing PRs or commenting on someone else's PR.
---

# Pull Request Creation Loop

A Pull Request description is the first interface a human reviewer sees. When the same agent that wrote the code drafts the PR in one pass, it tends to lean on stale memory instead of the actual diff, leave template placeholders half-filled, check unverified boxes, or skip critical context about risks and verification. Passing the drafted PR to a **smarter, independent reviewer model** catches those blind spots before the PR goes live on GitHub.

This skill runs a structured **Inspect & Template Discovery → Draft PR → Smarter-Model Review Loop → Push & `gh pr create` → Open in Browser** workflow.

## Workflow Overview

```
1. Pre-flight checks & context gathering
   → Verify gh auth, branch state, existing PR, git diff & PR template(s)
          │
          ▼
2. Draft complete PR title & body grounded in actual diff
   → Follow repository PR template faithfully (or clean default if none)
          │
          ▼
3. Select & invoke a smarter reviewer model (fresh context, read-only)
   using references/reviewer-prompt.md (with diff, template & PR draft)
          │
          ▼
4. Evaluate verdict:
   PASS = (Critical == 0) AND (Major == 0) AND (Score >= 85 / 100)
          │
     ┌────┴──────────────────────┐
     │ PASS                      │ FAIL
     ▼                           ▼
5. Push branch (if needed),   Round < 3?
   run `gh pr create`,        ├─ Yes: verify findings against git diff/template,
   & open PR in browser       │       revise title/body genuinely,
   + concise PR Summary       │       loop to Step 3 with a FRESH reviewer
                              └─ No (Round == 3): STOP and escalate to user
                                      (do NOT run `gh pr create`)
```

---

## Step 1: Pre-flight Checks & Context Gathering

Gather real repository state before writing a single word of the PR description so every statement is grounded in fact:

1. **Verify `gh` CLI and authentication**: Confirm `gh` is installed and authenticated (`gh auth status`) and the repository has a GitHub remote. If unavailable or unauthenticated, report clearly and stop before wasting review rounds.
2. **Inspect branch state and guardrails**:
   - Identify the current branch (`git branch --show-current`) and base branch (use the user's `--base` if given; otherwise resolve via `gh repo view --json defaultBranchRef --jq .defaultBranchRef.name` with fallback to `git symbolic-ref refs/remotes/origin/HEAD` or `main`/`master`).
   - **On default/base branch**: Do not try to open a PR from the base branch onto itself. Stop and ask the user whether to create a feature branch first.
   - **Uncommitted changes**: Check `git status --short`. If uncommitted changes exist that look related to the PR, ask the user before proceeding so work is neither silently omitted nor accidentally committed.
   - **No commits ahead**: Check `git rev-list --count <base>..HEAD` (or `origin/<base>..HEAD`). If there are 0 commits ahead of base, stop and inform the user.
   - **Existing open PR**: Check `gh pr list --head <current-branch> --state open --json url,title,number` (or `gh pr view`). If an open PR already exists for this branch, share its URL and ask whether to update it with `gh pr edit` rather than failing on duplicate creation.
3. **Discover PR template(s)** in GitHub's standard search locations (case-insensitive on GitHub):
   - Single-file templates: `.github/pull_request_template.md`, `.github/PULL_REQUEST_TEMPLATE.md`, `docs/pull_request_template.md`, `pull_request_template.md` (and uppercase variants).
   - Multi-template directories: `.github/PULL_REQUEST_TEMPLATE/*.md`, `docs/PULL_REQUEST_TEMPLATE/*.md`, `PULL_REQUEST_TEMPLATE/*.md`.
   - If multiple templates exist and the user didn't specify one, choose the template that best matches the change type (e.g., bugfix vs. feature) and note which one you selected — or ask if genuinely ambiguous.
   - If no template exists, use a clean default structure: `## Summary`, `## Motivation / Context`, `## Changes`, `## Testing / Verification`, and (when applicable) `## Risks / Notes`.
4. **Inspect the actual diff and repository conventions**:
   - Read `git log <base>..HEAD --oneline`, `git diff <base>...HEAD --stat`, and the actual `git diff <base>...HEAD` (or key changed files if the diff is very large).
   - Check recent merged PRs (`gh pr list --state merged --limit 5 --json title`) or recent commits to align with the repository's title conventions (such as Conventional Commits, ticket prefixes, and language).

---

## Step 2: Draft Complete PR Title & Body

Produce a complete, ready-to-publish PR title and body before starting Round 1 so the first review round isn't wasted on obvious gaps:

- **Honor the PR template**: Preserve the template's headings, section order, tables, and checklists. Remove instructional HTML comments (`<!-- ... -->`) once filled in, while keeping any CI/bot marker comments (such as release-note tags) intact. For sections that genuinely do not apply (e.g., "Screenshots" for a CLI-only change), write a brief `N/A (<reason>)` rather than leaving placeholder text or deleting expected headings.
- **Stay honest about verification**: Only check (`[x]`) checklist items that were genuinely verified on the current revision (e.g., tests or linters actually executed and observed passing). Leave unverified items unchecked (`[ ]`) with a brief note rather than fabricating test results.
- **Match language naturally**: Follow the language of the PR template and repository conventions; when no template/convention dictates otherwise, match the user's prompt language.
- **Write for the human reviewer**:
  - Keep the title concise (typically ≤ 72 characters) and specific to the change.
  - Explain *why* the change is needed, group *what* changed logically (rather than dumping raw file lists), note concrete verification performed, and call out reviewer focus points, breaking changes, or migration/rollout steps if any.
- **Save the draft body to a temporary file** (e.g., created with `mktemp /tmp/pr-body-XXXXXX.md`). Using a file prevents shell-escaping corruption with backticks or quotes when calling `gh pr create --body-file`, and lets the reviewer subagent read large drafts cleanly without inline prompt truncation.

---

## Step 3: Select and Invoke a Smarter Reviewer Model

Choose the strongest available independent reviewer for your current runtime environment. Always prefer a **read-only** reviewer that can inspect the repository, PR template, and git diff directly without modifying anything.

| Runtime Environment | How to Invoke the Smarter Reviewer |
|---|---|
| **Antigravity** | Call `invoke_subagent` with `TypeName: "research"`, `Model: "pro"`, `Role: "Senior PR Reviewer"`. |
| **Claude Code** | Call the subagent tool (`Agent` / `Task`) with `model: "opus"` (or the highest reasoning model above your own) in read-only mode. |
| **OpenCode / Copilot CLI / Other Harnesses** | Use the harness's subagent tool targeting the highest-tier reasoning model available (e.g., Opus, GPT-5 Pro, Gemini Pro). |
| **External CLI / Multi-Agent Fallback** | If native stronger-model subagents are unavailable, invoke an installed frontier CLI in non-interactive read-only mode (e.g., `claude -p --model opus`, `codex`, or an Orca worker via `orchestration`). |

### Important Nuances

- **If you are already running on the top-tier model**: Still invoke a **fresh** top-tier subagent (e.g., `Model: "pro"` or `model: "opus"`). A fresh context without drafting history eliminates author confirmation bias.
- **If no subagent or external stronger CLI is available**: Do not silently skip review or claim a smarter model approved the PR. Explicitly inform the user that a stronger reviewer could not be invoked in this environment, present the drafted title/body with a clearly labeled self-audit, and ask before running `gh pr create`.

### Building the Review Packet

Before calling the reviewer, read [`references/reviewer-prompt.md`](references/reviewer-prompt.md) and assemble the prompt with:
1. The **original user request** and PR options (base/head branch, Ready vs. Draft, any requested labels/reviewers).
2. **Workspace path, PR template path/contents** (or `None — default structure`), and **changed files list**.
3. **The git diff**: Include inline if small (≤ 150 lines / ≤ 10 KB); otherwise save to a scratch file and pass its file path (or direct the reviewer to inspect the changed files) so large prompts aren't silently truncated.
4. **The complete drafted PR title and body** (inline or via the temporary draft file path if large).
5. **Round number** (`Round N of 3`). For Round 2+, also include the **previous round's findings** and a concise **changelog of revisions**.

---

## Step 4: Evaluate the Verdict & Iterate

### Passing Criteria (Hybrid Gate)

A PR draft passes **only when all three conditions hold**:
1. **Critical issues = 0** (factual inaccuracies against the diff, fabricated test claims, leaked secrets, violated core template requirements, or major omissions of changed behavior)
2. **Major issues = 0** (unfilled template placeholders, misleading title/scope, missing critical risk/migration context, or unclear explanation that would confuse reviewers)
3. **Total Score ≥ 85 / 100** across the 5 rubric dimensions in [`references/reviewer-prompt.md`](references/reviewer-prompt.md)

Even if a reviewer accidentally writes `PASS` while listing a `Critical` or `Major` issue or scoring below 85, treat the verdict as **`FAIL`** based on the objective numbers.

### Revising After a `FAIL`

- **Verify before editing**: Check any disputed claim against the actual `git diff` and PR template rather than blindly accepting or dismissing feedback.
- **Fix root causes**: Update the temporary draft body file (and title if needed) to address every Critical and Major issue genuinely, plus high-value Minor suggestions.
- **Spawn a fresh reviewer**: Launch a new reviewer subagent for each round instead of arguing an existing reviewer thread into approval. (If a finding requires information only the user knows — such as an external ticket ID or product context — ask the user before burning another review round.)

### Max Rounds & Escalation (Default: 3 Rounds)

Run at most **3 review rounds** (unless the user explicitly requests another limit). If Round 3 still fails, **stop looping and do NOT run `gh pr create`**:
- Present the latest PR title and body (explicitly noting if any final edits are unverified by a 4th round), the round-by-round score progression, and the unresolved Critical/Major issues.
- Offer clear options (e.g., create the PR as Draft, adjust specific details and re-run review, or publish as-is).

---

## Step 5: Push, Create PR via `gh`, and Open in Browser

Once the PR draft receives **`PASS`**, execute the creation flow automatically:

1. **Push the branch if needed**:
   - Check whether the branch has an upstream and unpushed commits (`git status -sb`).
   - If unpushed or ahead of upstream, push with `git push -u origin <current-branch>`. Never force-push unless the user explicitly requested it.
2. **Create the PR using `gh pr create`**:
   - Default to a **Ready** PR; add `--draft` only when the user requested a draft PR.
   - Pass `--title "<title>"` and `--body-file "<temp-body-file>"`, plus any requested flags (`--base`, `--reviewer`, `--label`, `--assignee`).
   - Capture the created PR URL from stdout (e.g., `PR_URL=$(gh pr create ...)`).
   - Remove the temporary draft body file (and any scratch diff file) after `gh pr create` succeeds.
3. **Open the created PR in the browser**:
   - Do **not** pass `--web` to `gh pr create`, because `gh pr create --web` opens an unsubmitted form in the browser instead of creating the PR via CLI.
   - Instead, immediately after `gh pr create` succeeds, open the newly created PR page with `gh pr view "$PR_URL" --web` (or `gh pr view --web`).
   - If `gh pr view --web` fails (for instance, in a headless/SSH environment without a browser), try the platform opener (`open "$PR_URL"` on macOS or `xdg-open "$PR_URL"` on Linux when `DISPLAY`/`WAYLAND_DISPLAY` is set). If no browser is reachable, keep the PR creation marked as successful, display the clickable URL clearly, and note that automatic browser opening was unavailable in this environment.
4. **Present a concise PR Creation Summary**:

```markdown
### PR Created
- **URL:** <PR URL> (opened in browser / headless fallback note)
- **Title:** <PR title>
- **Branch:** `<head>` → `<base>` (`Ready` | `Draft`)
- **Template:** `<template path>` (or `Default structure (no template found)`)

### PR Review Summary
- **Reviewer:** <model / invocation method, e.g., Antigravity `pro` research subagent>
- **Result:** PASS (`Round 1: 76/100 (FAIL) → Round 2: 92/100 (PASS)`)
- **Key Improvements from Review:**
  - <Concrete inaccuracy, template gap, or clarity issue caught and fixed>
- **Remaining Minor Notes:** <Any non-blocking minor notes or "None">
```
