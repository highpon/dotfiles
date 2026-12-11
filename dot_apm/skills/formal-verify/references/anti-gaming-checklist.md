# Anti-Gaming, Vacuity & Artifact Persistence Checklist

Formal verification only increases quality if the verification target actually matches reality and cannot be cheated. Apply every check below before claiming a property is verified.

---

## 1. Anti-Specification-Gaming Rules

AI agents (and humans under deadline pressure) naturally gravitate toward making a red verifier turn green via the path of least resistance. Guard against these failure modes:

| Cheat / Anti-Pattern | Why It Destroys Value | Required Countermeasure |
|---|---|---|
| **Weakening invariants** to make failures disappear | Proves a trivial property while leaving the real bug intact. | Lock the invariant list in Step 3 before fixing code. If an invariant itself was genuinely misstated, explicitly document the change, explain why, and flag it to the user in the final report. |
| **Over-constraining assumptions** (`assume` / `requires` / `valid_domain`) | Excludes the exact edge cases (e.g., `active_jobs == 0`, stale cache, negative inputs) where bugs live. | Keep assumptions strictly equal to what the real system guarantees (e.g., validated by API/CRD schema). List every assumption in the final report under **Assumptions & Residual Risk**. |
| **Vacuous truth** (contradictory assumptions) | `False => Anything` passes every verifier with 0 errors! | Run an explicit **Vacuity / Satisfiability Check** (see Section 2). |
| **Unfaithful model** (model ignores real failure modes) | A K8s reconciler model without stale reads or mid-reconcile crashes passes easily, then double-launches Jobs in production. | Include domain-realistic faults in the model/MBT, and verify the actual implementation via MBT/PBT or executable tests whenever possible. |
| **Escape hatches** (`sorry`, `admit`, `assume(false)`, `t.Skip()`, reduced sample count to `1`) | Silences the verifier instead of proving the property. | Zero `sorry`/`admit`/`skip` allowed; check exit codes and sample/step counts in output evidence. |

---

## 2. Mandatory Sanity Checks (Vacuity + Mutation)

Before trusting a **PASS / `unsat` / 0 violations** result, perform **both** sanity checks:

1. **Vacuity / Reachability Check**:
   - **SMT (`z3`)**: Assert the input domain / assumptions *without* the negated invariant and verify `(check-sat)` returns **`sat`**.
   - **Model Checking (`quint` / `tlc`)**: Confirm interesting states (e.g., Job created, Job succeeded, Job deleted) are actually reachable (asserting their negation produces a witness trace).
   - **PBT / MBT**: Log or assert that non-trivial branches/transitions actually executed (e.g., at least N state transitions or fault injections occurred, not 100% rejected inputs).
   - **Lean 4**: Run `#print axioms <theorem>` to confirm no `sorryAx` or unintended axioms.

2. **Mutation / Bug-Catching Check (Negative Test)**:
   - Temporarily introduce (or run against) a deliberate single-line bug that violates the invariant (e.g., flip `Forbid` check, remove `runAsNonRoot`, break an arithmetic guard) and confirm the verifier **actually fails and produces a counterexample**.
   - Revert the deliberate bug immediately and re-run to confirm clean green verification.
   - *(Skip the manual mutation step only when the verifier ALREADY caught and demonstrated a real bug during the fix loop — that real failure already proved the verifier has teeth!)*

---

## 3. Artifact Persistence Policy (Decide by Verification Type)

Choose where verification files live so the repository gains lasting regression protection without accumulating throwaway clutter:

| Artifact Type | Default Placement | Rationale |
|---|---|---|
| **Executable tests in the repo's native stack**<br>*(Go `*_mbt_test.go` / `*_prop_test.go`, Rust `proptest`, Python `pytest` + `hypothesis`, TS `fast-check`, CEL/policy tests)* | **Persist in the repository** alongside existing tests (following repo conventions). | Runs in CI forever and prevents future regressions with zero extra tooling. |
| **Policy / Schema files already used by repo**<br>*(e.g., repo already uses `cue`, `opa`, `kyverno`, `XValidation` CEL)* | **Persist in the repository** in the existing policy/CRD directory. | Directly integrates with existing pipelines. |
| **Standalone formal models / solver scripts**<br>*(e.g., `.smt2`, `.qnt`, `.tla`, `.lean` when the repo has NO `formal/` or `specs/` directory yet)* | Put in a temporary/scratch location during verification (or in `existing_formal_dirs` if detected). In the final report, **explicitly ask the user** whether to commit them into e.g. `docs/formal/` or `specs/formal/` for long-term maintenance, or keep only the permanent native tests + report. | Avoids polluting repos with unmaintained solver files while preserving the option to institutionalize formal specs. |
| **New third-party test dependencies**<br>*(e.g., adding `pgregory.net/rapid` to `go.mod`)* | Do **not** silently mutate lockfiles if a zero-dependency fallback works; ask the user if adding the library is worthwhile for long-term use. | Respects repository dependency hygiene and offline/restricted environments. |
