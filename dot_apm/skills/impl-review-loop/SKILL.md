---
name: impl-review-loop
description: >-
  Guides verification-first code implementation followed by an iterative review loop with a
  smarter/stronger independent model until quality gates pass (0 Critical/Major issues, score at
  least 85/100, all checks passing, up to 3 rounds). Use whenever writing or changing code in a
  non-trivial way: new features, bugfixes (including concurrency or regression fixes), refactoring,
  migrations, or executing an approved plan/spec. It complements — and should be paired with —
  tdd, systematic-debugging, executing-plans, review-and-refactor, and language-specific skills:
  those guide how to write or diagnose code, while this skill adds independent stronger-model
  review and verification before finishing. Trigger on requests like "implement this plan",
  "fix this bug with tests", "build carefully", "検証内容を見て実装", or "プランに沿って実装".
  Skip for planning-only requests (use plan-review-loop), read-only PR reviews, or trivial one-line edits.
---

# Implementation Review Loop

Good implementations start from how they will be proven right, not from typing code and hoping tests pass later. Even when tests pass, the model that wrote the code naturally anchors on its own mental model and can overlook subtle edge cases, weak assertions, race conditions, or requirement drift.

This skill enforces a disciplined **Verification-First Implementation → Evidence Gathering → Smarter-Model Review → Fix & Re-Verify** loop until the implementation earns a passing grade (or hits the escalation cap).

## When to Apply (and When to Skip)

- **Apply** to any non-trivial implementation task: implementing an approved plan or spec, building a new feature, fixing a complex bug, refactoring multi-file logic, or writing scripts/migrations/infra code.
- **Pair with other skills**: If `plan-review-loop` or `writing-plans` produced a plan, read its **Verification Strategy** and requirements first. If language-specific or TDD skills apply (e.g., `tdd`, `use-modern-go`), follow them within Steps 1–2 and keep this skill's smarter-model review loop as the final quality gate before reporting completion.
- **Skip** for trivial one-line edits (typos, single-constant/alias changes), planning-only requests (`plan-review-loop`), pure Q&A, or read-only PR/code reviews where you are not writing code.

## Workflow Overview

```
1. Inspect verification criteria, plan/spec & existing tests
   → Build Verification Checklist; write/update tests first where feasible
          │
          ▼
2. Implement cleanly & run ALL verification commands
   → Must be 100% green with fresh command evidence before review
          │
          ▼
3. Select & invoke a smarter reviewer model (fresh context, read-only)
   using references/reviewer-prompt.md (with diff, changed files & evidence)
          │
          ▼
4. Evaluate verdict:
   PASS = (Critical == 0) AND (Major == 0) AND (Score >= 85 / 100)
          AND (All verification checks green)
          │
     ┌────┴──────────────────────┐
     │ PASS                      │ FAIL
     ▼                           ▼
5. Report verified changes   Round < 3?
   + Implementation Review   ├─ Yes: verify findings, fix root causes,
     Summary                 │       RE-RUN ALL verification checks,
                             │       loop to Step 3 with a FRESH reviewer
                             └─ No (Round == 3): STOP and escalate to user
                                     with score history & open issues
```

---

## Step 1: Read Verification Criteria & Write Tests First

Before editing production code, lock onto what "working" actually means:
1. **Inspect the verification requirements**: Read the plan's Verification Strategy, acceptance criteria, spec/issue constraints, and any existing tests around the touched modules.
2. **Build a concrete Verification Checklist**: Map every requirement and important edge case to an executable check (unit/integration tests, typecheck, linter, build, CLI/API smoke check). If the user did not supply explicit verification steps, derive specific, runnable checks from the requirements and repository conventions before coding.
3. **Test-first whenever feasible**: Write or update automated tests that express the verification criteria (happy path + boundary/failure cases) **in their own step before writing production code**, and run them to observe a genuine failure for the right reason (or pin baseline behavior). Avoid batching test creation and production implementation in the same turn — seeing the new test fail first proves the assertion actually catches missing behavior instead of passing vacuously.

---

## Step 2: Implement & Collect Fresh Verification Evidence

1. **Implement strictly within scope**: Satisfy every item in the plan/requirements cleanly without unrelated refactoring or unrequested behavior changes.
2. **Run every verification command**: Execute the full Verification Checklist (tests, race detector/typechecks/linters/builds as applicable for the repo). Fix any failures locally before invoking the reviewer — never waste a stronger-model review round on code that does not compile or fails its own tests.
3. **Never game verification**: Do not delete, weaken, or skip failing tests, hardcode test inputs, or suppress lint/type errors just to get green output.
4. **Capture exact evidence**: Record the exact commands run, exit codes, and concise output summaries (e.g., passed test counts), along with the list of changed files and `git diff`.

---

## Step 3: Select and Invoke a Smarter Reviewer Model

Choose the strongest available independent reviewer for your current runtime environment. Always prefer a **read-only** reviewer that can inspect changed files, surrounding callers, and test files directly in the workspace without modifying anything.

| Runtime Environment | How to Invoke the Smarter Reviewer |
|---|---|
| **Antigravity** | Call `invoke_subagent` with `TypeName: "research"`, `Model: "pro"`, `Role: "Senior Code Reviewer"`. |
| **Claude Code** | Call the subagent tool (`Agent` / `Task`) with `model: "opus"` (or the highest reasoning model above your own) in read-only mode. |
| **OpenCode / Copilot CLI / Other Harnesses** | Use the harness's subagent tool targeting the highest-tier reasoning model available (e.g., Opus, GPT-5 Pro, Gemini Pro). |
| **External CLI / Multi-Agent Fallback** | If native stronger-model subagents are unavailable, invoke an installed frontier CLI in non-interactive read-only mode (e.g., `claude -p --model opus`, `codex`, or an Orca worker via `orchestration`). |

### Important Nuances

- **If you are already running on the top-tier model**: Still invoke a **fresh** top-tier subagent (e.g., `Model: "pro"` or `model: "opus"`). A fresh context without implementation history eliminates author bias and spots bugs and weak tests you missed.
- **If no subagent or external stronger CLI is available**: Do **not** silently skip review or claim a smarter model approved the code. Inform the user explicitly that a stronger reviewer could not be invoked in this environment, state what was unavailable, and present your verification evidence alongside a clearly labeled self-audit.

### Building the Review Packet

Before calling the reviewer, read [`references/reviewer-prompt.md`](references/reviewer-prompt.md) and assemble the prompt with:
1. The **original user request, plan/spec, and Verification Checklist**.
2. **Workspace path & exact list of created/modified files** so the reviewer can read both changed files and surrounding callers/tests directly.
3. **The diff**: If the diff is small (≤ 150 lines / ≤ 10 KB), you may include it inline; if it is larger and the reviewer has filesystem read access, write the diff to a temporary/scratch file (or direct the reviewer to the changed file paths) rather than pasting a giant diff inline — large inline subagent prompts can be silently truncated, wasting a review round.
4. **Fresh verification evidence**: Exact commands run after the latest edit, exit codes, and relevant output snippets.
5. **Round number** (`Round N of 3`). For Round 2+, also include the **previous round's findings** and a concise **changelog of what you fixed and re-verified**.

---

## Step 4: Evaluate the Verdict, Fix & Re-Verify, Iterate

### Passing Criteria (Hybrid Gate)

An implementation passes **only when all four conditions hold**:
1. **Critical issues = 0** (correctness bugs, failing/missing/weakened verification, security/data-loss hazards, broken public contracts, regressions)
2. **Major issues = 0** (unhandled important edge cases, missing tests for core behaviors, race/resource leaks, error-handling gaps, major design/scope flaws)
3. **Total Score ≥ 85 / 100** across the 5 rubric dimensions in [`references/reviewer-prompt.md`](references/reviewer-prompt.md)
4. **All verification checks pass** on the final code (never skip re-running checks after fixing review comments)

Note: Even if a reviewer accidentally writes `PASS` while listing a `Critical` or `Major` issue or scoring below 85, treat the verdict as **`FAIL`** based on the objective numbers.

### Revising After a `FAIL`

When fixing findings between rounds:
- **Verify reviewer claims against actual code**: Inspect the cited lines and behavior before changing anything — if the reviewer misread something, verify objectively and clarify in the next round's changelog rather than blindly introducing a regression.
- **Fix root causes and strengthen tests**: Whenever the reviewer catches a bug or missing edge case, add or tighten a test that pins the fix so it cannot regress.
- **Re-run ALL verification commands**: Every edit invalidates prior test output. Re-run the verification suite after fixing and attach the fresh output to the next review packet.
- **Use a fresh reviewer on the next round**: Spawn a new reviewer subagent invocation for each round so fixes are judged with fresh eyes. (If a finding hinges on an ambiguous product decision only the user can make, ask the user before burning another round.)

### Max Rounds & Escalation (Default: 3 Rounds)

Run at most **3 review rounds** (unless the user explicitly requests a different cap). If the implementation still does not pass after Round 3, **stop looping** and escalate to the user:
- Summarize the current implementation state and fresh verification command results. If you include tentative edits addressing Round 3's final findings, explicitly label them as **unverified by a 4th review round** (while still re-running verification commands!) and keep the verdict as `FAIL (Escalated)` — never claim `PASS` without an actual passing review.
- Show the round-by-round score progression (e.g., `Round 1: 68 → Round 2: 81 → Round 3: 84`).
- List the remaining unresolved `Critical`/`Major` issues and propose 2–3 concrete options for the user.

---

## Step 5: Present the Verified Implementation

Once the implementation passes, present a concise summary of the changes and verification evidence followed by a compact **Implementation Review Summary**:

```markdown
### Implementation Review Summary
- **Reviewer:** <model / invocation method, e.g., Antigravity `pro` research subagent>
- **Result:** PASS (`Round 1: 71/100 (FAIL) → Round 2: 92/100 (PASS)`)
- **Verification Re-run:** `<exact command(s)>` — passed after final revision
- **Key Fixes from Review:**
  - <Concrete bug, edge case, or test gap caught and fixed>
  - <Concrete bug, edge case, or test gap caught and fixed>
- **Remaining Minor Notes:** <Any non-blocking minor notes or "None">
```
