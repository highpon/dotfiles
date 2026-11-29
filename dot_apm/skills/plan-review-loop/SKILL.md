---
name: plan-review-loop
description: >-
  Iteratively reviews and refines any implementation, architecture, refactoring, or migration plan
  by submitting the completed draft to a smarter/stronger model and repeating until it passes
  quality gates (0 Critical/Major issues and score at least 85/100, up to 3 rounds). Use this skill
  whenever drafting or finalizing a non-trivial plan, design doc, technical proposal, or multi-step
  implementation strategy — including when the user asks to plan, design, architect, or think
  through an approach before coding (e.g., "プランを検討", "実装計画", "設計案", "make a plan",
  "design before implementing"), or right after producing a plan via another planning skill.
---

# Plan Review Loop

Never treat the first complete draft of a plan as ready for execution or user sign-off. The model that drafts a plan naturally anchors on its own assumptions and overlooks missing edge cases, unverified codebase facts, and sequencing gaps. Handing the finished draft to a **smarter, independent reviewer model** catches those defects cheaply before any code is written.

This skill runs a structured **Draft → Smarter-Model Review → Revise → Re-verify** loop until the plan earns a passing grade (or hits the escalation cap).

## When to Apply (and When to Skip)

- **Apply** to any non-trivial plan: feature implementation plans, architectural designs, migrations, refactors, multi-file changes, infra/CI changes, or design specs.
- **Pair with other skills**: If another skill (such as `writing-plans`, `brainstorming`, or `review-gated-workflow`) defines the plan's structure or save path, keep that exact format and run this review loop after completing the draft and before presenting the plan to the user or starting execution.
- **Skip** for trivial one-step edits (e.g., fixing a typo or changing a single constant) where formal planning adds no value.

## Workflow Overview

```
1. Complete full draft plan (grounded in the actual codebase)
          │
          ▼
2. Select & invoke a smarter reviewer model (fresh context, read-only)
   using references/reviewer-prompt.md
          │
          ▼
3. Evaluate verdict:
   PASS = (Critical == 0) AND (Major == 0) AND (Score >= 85 / 100)
          │
     ┌────┴──────────────────────┐
     │ PASS                      │ FAIL
     ▼                           ▼
4. Present approved plan    Round < 3?
   + concise Review Summary  ├─ Yes: verify reviewer claims against codebase,
                             │       revise plan genuinely, loop to Step 2
                             │       with a FRESH reviewer + prior findings
                             └─ No (Round == 3): STOP and escalate to user
                                     with score history & open trade-offs
```

---

## Step 1: Complete a Self-Contained Draft Plan

Finish the entire plan before starting Round 1 — reviewing a half-finished outline wastes a round on obvious omissions. Ensure the draft clearly covers:
- **Goal & Non-Goals** (what is in scope and explicitly out of scope)
- **Codebase Context & Affected Files** (concrete paths, interfaces, or symbols verified by reading the repo)
- **Step-by-Step Changes & Ordering** (dependencies between steps, safe rollout/rollback if risky)
- **Edge Cases, Risks & Mitigations**
- **Verification Strategy** (specific commands, test cases, and acceptance checks)

---

## Step 2: Select and Invoke a Smarter Reviewer Model

Choose the strongest available independent reviewer for your current runtime environment. Always prefer a **read-only** reviewer that can inspect repository files to fact-check the plan's claims without modifying anything.

| Runtime Environment | How to Invoke the Smarter Reviewer |
|---|---|
| **Antigravity** | Call `invoke_subagent` with `TypeName: "research"`, `Model: "pro"`, `Role: "Senior Plan Reviewer"`. |
| **Claude Code** | Call the subagent tool (`Agent` / `Task`) with `model: "opus"` (or the highest reasoning model above your own) in read-only / plan-review mode. |
| **OpenCode / Copilot CLI / Other Harnesses** | Use the harness's subagent tool targeting the highest-tier reasoning model available (e.g., Opus, GPT-5 Pro, Gemini Pro). |
| **External CLI / Multi-Agent Fallback** | If native stronger-model subagents are unavailable, invoke an installed frontier CLI in non-interactive read-only mode (e.g., `claude -p --model opus`, `codex`, or an Orca worker via `orchestration`). |

### Important Nuances

- **If you are already running on the top-tier model**: Still invoke a **fresh** top-tier subagent (e.g., `Model: "pro"` or `model: "opus"`). A fresh context without drafting history eliminates confirmation bias and acts as an adversarial second pair of eyes. If another frontier model family is easily reachable via CLI/worker and appropriate for the workspace, cross-model review is also welcome.
- **If no subagent or external stronger CLI is available**: Do **not** silently skip review or claim a smarter model approved the plan. Explicitly inform the user that a stronger reviewer could not be invoked in this environment, state what was unavailable, and either ask how to proceed or provide a clearly labeled self-audit noting the limitation.

### Building the Review Packet

Before calling the reviewer, read [`references/reviewer-prompt.md`](references/reviewer-prompt.md) and assemble the prompt with:
1. The **original user request** and all stated constraints/preferences.
2. **Workspace path & key file paths** so the reviewer can verify technical claims directly in the codebase.
3. The **complete current draft plan**. If the draft is large (roughly >150 lines or >10 KB) and the reviewer can read files, write the draft to a file and pass its **file path** instead of pasting the full text inline — large inline subagent prompts can be silently truncated, wasting a review round. Also keep drafts concise and high-signal rather than padding them unnecessarily.
4. **Round number** (e.g., `Round 1 of 3`). For Round 2+, also include the **previous round's findings** and a concise **changelog of what you revised**, so the reviewer verifies every fix and checks for newly introduced issues.

---

## Step 3: Evaluate the Verdict & Iterate

### Passing Criteria (Hybrid Gate)

A plan passes **only when all three conditions hold**:
1. **Critical issues = 0** (no correctness bugs, broken assumptions, security/data-loss hazards, or missing core requirements)
2. **Major issues = 0** (no significant gaps in edge cases, testability, architecture, ordering, or codebase grounding)
3. **Total Score ≥ 85 / 100** across the 5 rubric dimensions in [`references/reviewer-prompt.md`](references/reviewer-prompt.md)

Note: Even if a reviewer accidentally writes `PASS` while listing a `Critical` or `Major` issue or scoring below 85, treat the verdict as **`FAIL`** based on the objective numbers.

### Revising After a `FAIL`

When revising the plan between rounds:
- **Verify before changing**: If the reviewer flags a technical claim or file behavior, inspect the actual codebase rather than blindly accepting or dismissing the critique.
- **Fix root causes, not wording**: Don't add superficial buzzwords to chase points. If the reviewer flags missing rollback steps, vague tests, or an unverified API contract, do the real engineering work to make the plan concrete.
- **Resolve every Critical and Major item**: Address each one explicitly, and adopt high-value Minor suggestions without letting scope creep.
- **Use a fresh reviewer on the next round**: Spawn a new reviewer subagent invocation for each round rather than trying to argue the same reviewer thread into saying yes. (Wait — if a reviewer raises an ambiguous product question only the user can answer, you may ask the user directly before burning another review round.)

### Max Rounds & Escalation (Default: 3 Rounds)

Run at most **3 review rounds** (unless the user explicitly requests a different cap). If the plan still does not pass after Round 3, **stop looping** and escalate to the user:
- Present the latest revised plan. If you include tentative edits addressing Round 3's final findings, explicitly label them as **unverified by a 4th review round** and keep the overall verdict as `FAIL (Escalated)` — never claim `PASS` without an actual passing review.
- Show the round-by-round score progression (e.g., `Round 1: 68 → Round 2: 79 → Round 3: 82`).
- List the remaining unresolved `Critical`/`Major` issues clearly and explain why they need a human decision (e.g., conflicting constraints, product trade-offs, missing external context).
- Propose 2–3 concrete options and ask the user how to proceed.

---

## Step 4: Present the Approved Plan

Once the plan passes, present the clean final plan to the user (or write it to the expected plan file path) accompanied by a compact **Plan Review Summary** so the user has full visibility into the quality gate:

```markdown
### Plan Review Summary
- **Reviewer:** <model / invocation method, e.g., Antigravity `pro` research subagent>
- **Result:** PASS (`Round 1: 72/100 (FAIL) → Round 2: 91/100 (PASS)`)
- **Key Improvements from Review:**
  - <Concrete defect or gap caught and fixed>
  - <Concrete defect or gap caught and fixed>
- **Remaining Minor Notes:** <Any non-blocking minor trade-offs or "None">
```

Keep this summary concise — the plan itself remains the star of the response.
