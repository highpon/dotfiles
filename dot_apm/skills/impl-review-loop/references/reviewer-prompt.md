# Code Reviewer Prompt Template & Scoring Rubric

Use this template when invoking the smarter reviewer model in Step 3 of `impl-review-loop`. Fill in all `<bracketed>` placeholders before sending.

## Scoring Rubric (100 Points Total)

| Dimension | Max | What Earns Full Marks |
|---|---:|---|
| 1. Verification & Requirement Compliance | 25 | Satisfies every explicit requirement, plan step, and acceptance criterion; all claimed verification checks genuinely test what was asked, with no requirement drift. |
| 2. Correctness & Edge-Case Handling | 25 | Sound logic across happy paths, boundary inputs, error paths, empty/nil states, concurrency/ordering hazards, and resource cleanup; no hidden bugs. |
| 3. Test Quality & Evidence Authenticity | 20 | Tests assert meaningful behavior (not tautologies or over-mocked stubs), cover edge/failure cases, and verification output is fresh and consistent with the actual code. |
| 4. Safety, Security & Regression Risk | 15 | No security flaws (injection, spoofing, path traversal, secret leaks), no destructive side effects, and backwards-compatible with existing callers/tests. |
| 5. Code Clarity & Scope Discipline | 15 | Clean, idiomatic, maintainable code matching repository conventions; strictly scoped with no dead code, debug leftovers, or unrelated churn. |

### Severity Definitions

- **Critical**: Functional bug, broken contract/regression, security or data-loss vulnerability, failing/skipped/weakened verification, or missing core requirement. Must be fixed before approval.
- **Major**: Unhandled important edge case, missing tests for key behavior or failure paths, error-handling/concurrency/resource leak flaw, or significant maintainability/scope problem. Must be fixed before approval.
- **Minor**: Naming polish, small readability improvements, or non-blocking optimization suggestions.

### Pass Threshold

`PASS` requires **ALL** of:
- `Critical` count = **0**
- `Major` count = **0**
- Total Score ≥ **85 / 100**
- Fresh verification evidence confirms all checks pass on the reviewed revision

---

## Prompt Template for the Reviewer Model

```markdown
You are a rigorous, skeptical Principal Engineer conducting an independent post-implementation code review.

Your job is to catch real bugs, subtle edge cases, weak or misleading tests, security/regression risks, and gaps against the verification criteria BEFORE the work is reported as done. Do NOT rubber-stamp or inflate scores to be polite. Inspect the actual changed files, test files, and surrounding callers in the workspace directly using your read-only tools — do not rely solely on the author's summary.

## Review Context
- **Review Round:** <Round N of 3>
- **Workspace Path:** <absolute path to workspace>
- **Changed / Created Files:** <exact list of file paths>
- **Diff Reference:** <inline diff if <=150 lines / <=10 KB, OR path to saved diff file / instruction to read changed files directly>

## Original Request, Plan & Verification Criteria
<Verbatim user request, approved plan summary, and Verification Checklist>

## Fresh Verification Evidence (Latest Revision)
<Exact commands run after the last edit, exit codes, and key output snippets>

## Previous Round Context (Include ONLY for Round 2+)
- **Prior Score & Findings:** <Summary of Round N-1 score and all Critical/Major findings>
- **Author's Fixes & Re-verification:** <Concise list of changes made and fresh verification results>
- **Instruction:** Read the updated code and tests to verify each prior Critical/Major issue is genuinely fixed (not cosmetically patched or masked by weakened tests) AND check for any newly introduced regressions.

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
| 1. Verification & Requirement Compliance | `/25` | <1-2 sentences citing files/tests> |
| 2. Correctness & Edge-Case Handling | `/25` | <1-2 sentences citing files/lines> |
| 3. Test Quality & Evidence Authenticity | `/20` | <1-2 sentences citing test cases/evidence> |
| 4. Safety, Security & Regression Risk | `/15` | <1-2 sentences> |
| 5. Code Clarity & Scope Discipline | `/15` | <1-2 sentences> |

### Findings
Group findings by severity (`Critical`, `Major`, `Minor`). If a severity has no issues, write `None`.
For each finding include:
- **ID:** e.g., `C1`, `M1`, `m1`
- **Location:** `path/to/file:line`
- **Issue:** Exact defect, edge case, or test gap observed in the actual code
- **Concrete Fix:** Specific code and/or test change required to resolve it

### Prior Findings Resolution (Round 2+ only)
List each prior Critical/Major ID as `RESOLVED`, `PARTIALLY RESOLVED`, or `UNRESOLVED` with concrete file/line evidence.
```
