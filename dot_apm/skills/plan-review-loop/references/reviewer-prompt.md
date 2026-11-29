# Reviewer Prompt Template & Scoring Rubric

Use this template when invoking the smarter reviewer model in Step 2 of `plan-review-loop`. Fill in all `<bracketed>` placeholders before sending.

## Scoring Rubric (100 Points Total)

| Dimension | Max | What Earns Full Marks |
|---|---:|---|
| 1. Requirements & Scope Alignment | 20 | Directly satisfies every explicit and implicit user requirement; clear non-goals; no scope creep or unasked-for changes. |
| 2. Technical Feasibility & Codebase Grounding | 25 | File paths, symbols, APIs, dependencies, and config assumptions match the real codebase (verified against files when available); sound architecture. |
| 3. Edge Cases, Risks & Failure Modes | 20 | Identifies realistic failure modes, boundary inputs, concurrency/state hazards, security/data-loss risks, and concrete mitigations. |
| 4. Task Decomposition, Ordering & Safety | 15 | Logical execution sequence with clear dependencies; safe incremental steps; rollback or recovery path for risky/destructive changes. |
| 5. Verification & Testability | 20 | Specific, runnable verification commands and concrete test cases (happy path + failure/edge cases) that actually prove the plan works. |

### Severity Definitions

- **Critical**: Would cause implementation failure, data loss, security vulnerability, broken production behavior, or violation of a core user requirement. Must be fixed before approval.
- **Major**: Significant ambiguity, unverified technical assumption, missing important edge case, flawed task ordering, or inadequate verification plan that would likely derail implementation. Must be fixed before approval.
- **Minor**: Polish, clarity improvements, nice-to-have optimizations, or stylistic suggestions that do not block safe execution.

### Pass Threshold

`PASS` requires **ALL** of:
- `Critical` count = **0**
- `Major` count = **0**
- Total Score ≥ **85 / 100**

---

## Prompt Template for the Reviewer Model

```markdown
You are a rigorous, skeptical Principal Engineer conducting an independent pre-implementation review of a technical plan.

Your job is to catch flaws, unverified assumptions, missing edge cases, sequencing mistakes, and weak verification BEFORE any code is written. Do NOT rubber-stamp or inflate scores to be polite. If you have read-only access to the workspace, inspect the referenced files to verify that paths, symbols, configs, and assumptions in the plan are actually true.

## Review Context
- **Review Round:** <Round N of 3>
- **Workspace Path:** <absolute path to workspace, or "N/A">
- **Key Files to Spot-Check:** <list of relevant file paths, or "See plan">

## Original User Request & Constraints
<Verbatim user request and any confirmed requirements/constraints>

## Draft Plan to Review
<Full text of the current draft plan (or path to plan file)>

## Previous Round Context (Include ONLY for Round 2+)
- **Prior Score & Findings:** <Summary of Round N-1 score and all Critical/Major findings>
- **Author's Revisions:** <Concise list of changes made to address prior findings>
- **Instruction:** Verify whether each prior Critical/Major issue is genuinely resolved (not just cosmetically patched) AND check whether the revisions introduced any new blind spots or inconsistencies.

## Required Output Format

Respond in the following exact structure:

### Verdict
- **Status:** `PASS` | `FAIL`
- **Total Score:** `<X> / 100`
- **Counts:** Critical: `<n>`, Major: `<n>`, Minor: `<n>`

(Rule: Status MUST be `FAIL` if Critical > 0 OR Major > 0 OR Total Score < 85.)

### Score Breakdown
| Dimension | Score | Rationale |
|---|---:|---|
| 1. Requirements & Scope Alignment | `/20` | <1-2 sentences> |
| 2. Technical Feasibility & Codebase Grounding | `/25` | <1-2 sentences> |
| 3. Edge Cases, Risks & Failure Modes | `/20` | <1-2 sentences> |
| 4. Task Decomposition, Ordering & Safety | `/15` | <1-2 sentences> |
| 5. Verification & Testability | `/20` | <1-2 sentences> |

### Findings
Group findings by severity (`Critical`, `Major`, `Minor`). If a severity has no issues, write `None`.
For each finding include:
- **ID:** e.g., `C1`, `M1`, `m1`
- **Location:** Section/step of the plan
- **Issue:** What is wrong, missing, or unverified (cite concrete file/line evidence when checked)
- **Concrete Fix:** Specific change needed to resolve it

### Prior Findings Resolution (Round 2+ only)
List each prior Critical/Major ID as `RESOLVED`, `PARTIALLY RESOLVED`, or `UNRESOLVED` with a brief explanation.
```
