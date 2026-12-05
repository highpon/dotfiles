---
name: formal-verify
description: >-
  Dynamically analyzes the target repository, available local verification tools, and current task
  to select and execute the most effective formal verification strategy (SMT/Z3, model checking
  with Quint/TLA+, stateful model-based & property-based testing, policy/schema gates with
  CUE/OPA/CEL, or deductive/bounded proofs with Kani/Lean), then runs a counterexample-guided fix
  loop (CEGIS) until invariants pass with vacuity and mutation sanity checks. Use this skill
  whenever the user explicitly requests formal verification, invariant checking, model checking,
  SMT/Z3 proofs, or property-based testing — AND proactively on high-risk design or implementation
  tasks where edge-case failures are costly: Kubernetes Operators/CRDs/reconcilers, state machines,
  concurrency/retry/idempotency logic, RBAC/AuthZ/admission policies, schema/CEL validation rules,
  manifest/IaC wrappers, parsers/version conversions, or billing/quota/scheduling arithmetic. Skip
  for trivial edits, simple CRUD/UI tweaks, typos, or pure read-only Q&A.
---

# Adaptive Formal Verification Loop

Example-based unit tests only verify the handful of cases a developer (or AI) happened to think of. Formal methods flip that around: you state the **invariants** that must *always* hold, and let a mechanical verifier (SMT solver, model checker, stateful fuzzer/MBT, or proof assistant) hunt for counterexamples across huge or exhaustive state spaces.

Because no single formal tool fits every repository or task, this skill **dynamically probes the repository and local environment**, chooses the lightest formal layer with the highest bug-finding leverage, locks down invariants before coding/fixing, and runs a **Counterexample-Guided Fix Loop (CEGIS)** until every invariant holds legitimately.

---

## When to Apply (and When to Skip)

- **Apply** when:
  - The user asks for formal verification, invariant proofs, model checking, SMT/Z3 checks, stateful PBT/MBT, or stronger guarantees on AI-generated code/specs.
  - The task touches **high-risk logic** where subtle interleavings, logical contradictions, or unhandled input combinations cause severe bugs: K8s Operators / CRD wrappers / reconcilers, state machines, distributed retries / locks / idempotency, AuthZ / RBAC / admission policies, CRD `XValidation` CEL rules, schema conversions, manifest/IaC generators, parsers/codecs, or billing/quota/numeric invariants.
- **Skip** for trivial edits (typos, copy, styling, logging), straightforward CRUD glue with no invariants, or pure read-only Q&A.
- **Compose cleanly with other skills**:
  - During planning (`plan-review-loop` / `writing-plans`): use this skill to verify the *design* (state machine or constraint satisfiability) before writing code.
  - During implementation (`impl-review-loop` / `tdd`): use this skill to build and execute formal checks / stateful MBT as part of verification-first implementation, then pass the evidence into the final code review loop.

---

## Workflow Overview

```
1. Probe repo & local tools (scripts/detect_verification_env.sh)
   → Detect languages, domain risk signals, and installed verifiers
          │
          ▼
2. Select verification strategy (references/triage-matrix.md)
   → Gate out trivial tasks; pick 1 Primary (+ optional Secondary) layer
     matched to failure modes & available tools (with zero-install fallbacks)
          │
          ▼
3. Formalize & lock invariants FIRST
   → Write Safety / Liveness / Contract / Equivalence invariants BEFORE fixing
     code; declare exact assumptions (never weaken invariants later silently)
          │
          ▼
4. Execute verifier, verify teeth, & run CEGIS fix loop (max 5 rounds)
   → Follow the chosen recipe in references/method-playbooks.md
   → Run Vacuity + Mutation sanity checks (references/anti-gaming-checklist.md)
   → On counterexample: classify (impl bug vs. design flaw vs. model error),
     fix root cause, re-run ALL checks until 100% green
          │
          ▼
5. Persist appropriate artifacts & emit Formal Verification Report
   → Keep native tests/policies in repo; ask before committing standalone models
```

---

## Step 1: Probe Repository & Available Verification Tools

Never guess what tools exist or what domain patterns the repo uses. Run the bundled probe script against the target repository root:

```bash
bash "<skill-dir>/scripts/detect_verification_env.sh" "<target-repo-root>"
```

*(If running in a repo where `<skill-dir>` is the directory containing this `SKILL.md`, resolve the exact path to `scripts/detect_verification_env.sh` first.)*

From the JSON output plus the user's task description, note:
- **Languages & build system** (`go`, `rust`, `python`, `typescript`, etc.) and whether PBT libraries already exist in repo manifests.
- **Domain risk signals** (`k8s_operator_crd`, `iac_policy`, `stateful_concurrent`, `authz_access_control`, `financial_quota_numeric`, `parser_codec_conversion`).
- **Installed verifiers** (`z3_cli`, `z3_python`, `quint`, `tlc`, `cue`, `opa`, `kyverno`, `kani`, `cbmc`, `dafny`, `lean`, etc.).
- **Existing formal directories** (`formal/`, `specs/`, `tla/`, `quint/`, etc.), if any.

---

## Step 2: Dynamically Select the Verification Strategy

Read [`references/triage-matrix.md`](references/triage-matrix.md) and map `(task failure modes, detected domains, installed tools)` to a concrete plan:

1. **Confirm the Scope Gate**: If the task has no meaningful invariants or state/constraint complexity, state briefly why formal verification is unnecessary and proceed with normal testing.
2. **Choose 1 Primary Layer (+ optional Secondary)** that targets the real failure modes:
   - *State transitions, reconcilers, concurrency, crashes* → **Model Checking** (`quint` / `tlc` / `z3` BMC) and/or **Fault-Injected Stateful MBT** in the repo's native language.
   - *API/CRD constraints, CEL rules, RBAC/AuthZ, policy rules* → **SMT Solving** (`z3` SMT-LIB2 or Python `z3`) + executable policy/admission tests.
   - *Manifest/template wrappers (e.g., K8s Job/PodSpec wrap)* → **PBT Input Generation + Deterministic Policy Gate** (`cue`/`opa`/`kyverno` or native policy oracle).
   - *Parsers, serializers, version conversions, refactors* → **Round-Trip / Differential PBT** (+ `z3`/`kani` for critical bounds).
   - *Pure algorithms, quotas, arithmetic kernels* → **SMT (`z3`)** or **Deductive/Bounded Proof** (`kani`/`cbmc`/`lean`/`dafny`) + PBT.
3. **Apply Zero-Install Fallbacks Automatically**: If the ideal CLI isn't installed (e.g., `quint` is absent), fall back smoothly to an installed tool (e.g., `z3` CLI with SMT-LIB2 or native-language stateful MBT) instead of stalling. Note the optional dedicated tool in the final report if it would add recurring value.
4. **Aim for a "Verified Core"**: When complex logic is tangled with I/O (API clients, DB, network), extract or target the **pure decision/transition core** (e.g., `PlanReconcile(state) -> actions`) so formal checks stay fast, deterministic, and free of brittle mocks.

---

## Step 3: Formalize & Lock Invariants Before Editing Production Code

Before fixing bugs or writing implementation code, write down the **Invariant Specification** (concisely in your working notes and/or formal file header):

1. **Domain & Assumptions (`A`)**: What inputs/preconditions are guaranteed by upstream validation (e.g., API schema, type system)? Keep assumptions minimal and faithful to reality.
2. **Fault Model (when stateful/distributed)**: Explicitly include realistic environment faults — stale cache reads, mid-operation crashes, duplicate/reordered events, deletion mid-flight, or API conflict errors — rather than only testing happy-path sequential execution.
3. **Invariants (`I_1 .. I_n`)**: Numbered, crisp statements of what must *never* be violated (Safety), what must *eventually* hold after quiescence (Convergence/Liveness), or what must remain equal (Equivalence/Round-Trip).

**Why lock invariants first?** If you write invariants *after* code, you unconsciously mirror the code's bugs into the spec. Locking invariants up front prevents confirmation bias and makes specification gaming visible.

---

## Step 4: Execute, Verify Sanity, & Run the CEGIS Fix Loop

Read the relevant section of [`references/method-playbooks.md`](references/method-playbooks.md) and [`references/anti-gaming-checklist.md`](references/anti-gaming-checklist.md), then execute:

1. **Run the verifier** against the current design/implementation and inspect exact stdout/stderr and exit codes.
2. **Prove the verifier has teeth (Mandatory Sanity Checks)**:
   - **Vacuity / Satisfiability Check**: Confirm assumptions `A` are satisfiable (`sat`) and key states/branches are actually reachable. An unsatisfiable assumption makes every property pass vacuously!
   - **Mutation / Negative Check**: Unless the verifier *already* caught a genuine bug during this loop, test it against a deliberate 1-line fault (or invalid negative case) to prove it actually fails and outputs a counterexample — then immediately revert the deliberate fault and re-verify.
3. **Counterexample-Guided Fix Loop (up to 5 rounds)**:
   - Whenever a counterexample or failing trace is found, **do NOT weaken the invariant to pass**.
   - Classify the root cause:
     - **Implementation bug** → Fix the implementation, re-run the formal verifier AND existing repo tests.
     - **Design / specification flaw** → Fix the design/protocol (e.g., add generation check, finalizer ordering, or CEL rule), update implementation to match, and re-verify.
     - **Model / assumption mismatch** → Only adjust the model if the counterexample is genuinely impossible in the real system; document the exact reason and add a runtime/schema guard enforcing that assumption if one didn't exist.
   - Lock any important discovered counterexample as a deterministic regression test in the repo's test suite.
   - If the loop does not converge after **5 rounds** (or hits solver timeout / state-space explosion that cannot be safely bounded), **STOP** and escalate to the user with the concrete counterexample trace, root-cause hypotheses, and options.

---

## Step 5: Artifact Persistence & Final Verification Report

Follow the persistence guidelines in [`references/anti-gaming-checklist.md`](references/anti-gaming-checklist.md):
- **Persist in the repository**: Native-language PBT/MBT tests, regression tests for found counterexamples, and policy/CEL/CUE rules that fit the repo's existing test & CI setup.
- **Standalone formal artifacts** (`.smt2`, `.qnt`, `.tla`, `.lean`) when the repo has no formal-spec directory yet: Keep them in a scratch/temp path (or existing `formal/` dir if present) and explicitly ask the user whether to commit them into the repository.
- **Dependencies**: Do not silently add new third-party dependencies to `go.mod` / `package.json` / `Cargo.toml` when a zero-dependency approach works; propose adding them if long-term value is high.

Always finish with this structured summary so the user can audit *what* was proven and *under what assumptions* without reading every line of solver code:

```markdown
## Formal Verification Summary

- **Target & Scope**: <what component / change was verified>
- **Detected Context**: <languages, domain signals, tools used (+ any fallbacks)>
- **Selected Strategy**: <Primary layer + Secondary layer, and why>

### Verified Invariants
| ID | Invariant | Method / Tool | Status |
|---|---|---|---|
| I1 | <plain-language invariant> | <e.g., Z3 SMT-LIB2 / Go MBT> | PASS (`unsat` / N cases) |

### Sanity Checks (Anti-Gaming)
- **Vacuity / Reachability**: <how satisfiability/reachability was confirmed>
- **Bug-Catching (Mutation / Caught Real Bug)**: <evidence that verifier fails on violations>

### Counterexamples Found & Resolved
- <Round N: minimal counterexample trace → root cause → fix applied> (or "None on final implementation; caught X during development")

### Executed Commands & Evidence
- `<exact command>` → exit 0 (`<concise output summary>`)

### Assumptions & Residual Risk
- **Assumptions**: <explicit preconditions relied upon by the model/proof>
- **Out of Scope**: <what was NOT formally verified (e.g., external K8s API server internals, network hardware)>
- **Artifact Placement**: <which files were added to the repo vs. kept in scratch (and whether to persist)>
```
