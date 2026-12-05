# Formal Verification Method Playbooks

Read ONLY the section(s) matching the verification strategy selected from `references/triage-matrix.md`.

---

## Playbook 1: SMT Verification with Z3 (SMT-LIB2 CLI or Python)

**Best for:** API/CRD constraint consistency (CEL rules, mutual exclusion, defaults), AuthZ/RBAC/policy soundness, arithmetic/quota bounds, bounded state-machine traces (e.g., 5–10 step reconciler interleavings), and equivalence checking of pure decision logic.

### Why SMT-LIB2 via `z3` CLI Is Often Best
When `z3_cli: true`, writing standard `.smt2` works with zero Python dependency issues, runs in milliseconds, and produces concrete counterexample models with `(get-model)`.

### Core Pattern: Proof by Negation (Unsat = Verified, Sat = Counterexample)
To prove that property `P(x)` holds for all inputs satisfying assumptions `A(x)`:
1. Assert assumptions `A(x)`.
2. Assert the **negation** `(not P(x))`.
3. Run `(check-sat)`:
   - **`unsat`** → No counterexample exists within the model; `P` holds under `A`.
   - **`sat`** → `(get-model)` outputs the exact violating input!
4. **Mandatory Vacuity Check**: In a separate `(push)...(pop)` scope, check `(check-sat)` on `A(x)` *alone* (without `(not P(x))`). It **must** return `sat`! If `A(x)` alone is `unsat`, your assumptions are contradictory and every property will pass vacuously.

### Minimal SMT-LIB2 Template
```smt2
(set-logic ALL)

; 1. Declare domain variables (e.g., CRD fields or state variables)
(declare-const concurrency_policy Int) ; 0=Allow, 1=Forbid, 2=Replace
(declare-const active_jobs Int)
(declare-const suspend Bool)

; 2. Assumptions / Valid Input Domain
(define-fun valid_domain () Bool
  (and (>= concurrency_policy 0) (<= concurrency_policy 2)
       (>= active_jobs 0)))

; 3. Vacuity Check: Ensure valid_domain is satisfiable!
(push)
(assert valid_domain)
(check-sat) ; MUST be sat
(pop)

; 4. Property Check: Assert (valid_domain AND NOT invariant)
(push)
(assert valid_domain)
(assert (not (=> (and (= concurrency_policy 1) (not suspend))
                 (<= active_jobs 1)))) ; example property
(check-sat) ; Expect unsat; if sat, inspect (get-model)
(get-model)
(pop)
```

### Bounded Model Checking (BMC) in Z3 (When Quint/TLA+ Is Unavailable)
When verifying a state machine (such as a K8s Job CRD reconciler) using Z3:
- **Stage the horizon for speed**: Start with a compact horizon (`K = 4..6`) during the CEGIS bug-finding loop so counterexamples return in milliseconds; widen to `K = 8..10` only for the final proof once fixes stabilize (and stop widening if solver time grows non-linearly).
- Unroll steps `t = 0 .. K`.
- Model **environment faults** explicitly as nondeterministic step choices:
  - `StaleRead` (reconciler observes `active_jobs` from step `t-1` instead of `t`)
  - `ReconcileCrash` (creates Job without updating Status)
  - `ExternalDelete` / `JobFailed` / `UserUpdate` / `CRDDeleteRequested`
- Assert `Init(s_0)` and `forall t < K: Next(s_t, s_{t+1})`.
- Assert `exists t <= K: not Invariant(s_t)` and run `(check-sat)`.
- If `sat`, print the exact step-by-step trace `s_0 -> s_1 -> ... -> s_k` to diagnose the race/interleaving bug!

---

## Playbook 2: Design Model Checking (Quint / TLA+)

**Best for:** Distributed protocols, K8s controllers/reconcilers, concurrency policies, finalizer cleanup, leader election, queues, and sagas where interleavings and failure timing matter.

### Quint Workflow (`quint` CLI)
1. Define immutable state types (`type State = ...`), initial state (`action init`), atomic transitions (`action step`), and environment fault actions (crash, stale cache, duplicate event, out-of-order delivery).
2. Define invariants as pure boolean predicates (`val inv_at_most_one_active = ...`).
3. Run randomized trace simulation first for fast feedback:
   ```bash
   quint run model.qnt --invariant=inv_at_most_one_active --max-samples=5000 --max-steps=30
   ```
4. If `apalache-mc` is available, run symbolic bounded verification:
   ```bash
   quint verify model.qnt --invariant=inv_at_most_one_active --max-steps=12
   ```
5. **Vacuity & Reachability Check**: Verify a reachability witness (e.g., `--invariant="not(reached_succeeded_state)"` MUST fail with a trace!) to prove the model can actually make progress and isn't deadlocked at `init`.

### TLA+ Workflow (`tlc`)
1. Write `<Spec>.tla` and `<Spec>.cfg` (`INIT Init`, `NEXT Next`, `INVARIANT ...`).
2. Run `tlc <Spec>.tla` with small finite bounds (e.g., `MaxJobs = 3`, `MaxRetries = 2`) to exhaustively explore the reachable state graph.
3. Inspect any counterexample trace from TLC, fix the design, and re-run until 0 invariant violations and 0 unexpected deadlocks.

---

## Playbook 3: Stateful Model-Based Testing (MBT) & Property-Based Testing (PBT)

**Best for:** Bridging formal invariants directly into the **actual implementation** (Go, Rust, Python, TypeScript) so implementation and specification cannot drift apart.

### Stateful MBT Pattern (Especially Powerful for K8s Controllers & Stateful Services)
1. **Separate Pure Core or Inject Faulty Fakes**:
   - Either test a pure `Plan(observedState) -> Actions` function directly, OR wrap the fake client (e.g., K8s fake client / in-memory store) with fault injection:
     - Stale cache reads (serving a snapshot from N steps ago)
     - Partial failure (Create succeeds, Status update returns conflict/error)
     - Duplicate/reordered reconcile triggers
     - Deletion timestamp set mid-flight (testing Finalizer cleanup)
2. **Maintain a Simple Reference Model** alongside the real SUT (System Under Test).
3. **Generate Random Command Sequences** (Create, Update, Suspend, Resume, Delete, JobSucceed, JobFail, StaleReconcile, CrashMidReconcile).
4. **Assert Invariants After EVERY Step** — not just at the end!
   - Safety invariants (must hold at every intermediate state).
   - Convergence invariants (after quiescence / N clean reconciles with no faults, actual state matches desired state).
5. **Leverage Shrinking**: When a failure occurs on a 40-step sequence, shrink it to the minimal 3–5 step reproducer, then lock that reproducer as a permanent deterministic regression test too.

### Ecosystem Recipes (Respect Repo Dependencies!)
- **Go**:
  - If `pgregory.net/rapid` is in `go.mod`: use `rapid.Check(t, func(t *rapid.T) { ... })` with `t.Repeat(actions)`.
  - Zero-dependency fallback: Write a seeded deterministic state-machine test in `*_mbt_test.go` (e.g., 500 seeds × 30 random steps + simple delta-minimizer or seed replay via `-run` / env var) plus `go test -race` and native `Fuzz*` (`go test -fuzz=... -fuzztime=10s`).
- **Rust**: `proptest` state machine or `quickcheck`; run `cargo test`.
- **Python**: `hypothesis` (`@given(...)` and `RuleBasedStateMachine`); run `pytest`.
- **TypeScript/JS**: `fast-check` (`fc.assert(fc.property(...))` and `fc.commands(...)`).

---

## Playbook 4: Policy & Manifest Safety Verification (CUE / OPA / Kyverno / CEL)

**Best for:** K8s Job/PodSpec wrappers, Helm/Kustomize generators, CRD `XValidation` CEL rules, Terraform/IaC modules, RBAC manifests.

### Combined Pattern: Generator Fuzzing × Policy Oracle
Unit testing 2 or 3 golden YAML fixtures misses dangerous interactions between optional fields (e.g., `customPodOverrides` accidentally clearing `runAsNonRoot` when `gpuEnabled: true`).
1. Generate a broad matrix or PBT stream of valid wrapper inputs (all boolean toggles, boundary numbers, optional overrides, nil/empty slices).
2. Render the output manifests (e.g., `batch/v1 Job`, `PodSpec`, `Role`).
3. Validate **every rendered artifact** against a deterministic policy oracle:
   - `cue vet schema.cue rendered.yaml` (if `cue` installed)
   - `opa eval` / `conftest test` (if `opa`/`conftest` installed)
   - `kyverno apply` (if `kyverno` installed)
   - Native assertion suite encoding the platform security/operations invariants (zero-install fallback)
4. Also test **negative cases** (invalid wrapper inputs must be rejected by CEL/schema validation, never silently defaulted to insecure values).
5. **K8s CRD CEL hardening tips**:
   - Guard optional/non-required fields in `x-kubernetes-validations` with `has(self.<field>)` so omitted fields do not fail CEL evaluation unexpectedly.
   - When multiple CEL rules interact to create an **implicit mutual exclusion** (e.g., `debugMode` requiring `ttl <= 120` while `backoffLimit >= 3` requires `ttl >= 600`), either resolve the conflict or make the exclusion explicit with a clear user-facing error message.

---

## Playbook 5: Program Verification & Theorem Proving (Kani / CBMC / Lean 4 / Dafny)

**Best for:** High-assurance kernels — Rust/C parsers, bit/integer arithmetic, cryptographic or consensus primitives, and mathematically critical core algorithms where even PBT could miss a 1-in-2⁶⁴ corner case.

- **Rust (`kani`)**: Write `#[kani::proof]` harnesses with `kani::any()`, `kani::assume(...)`, and `assert!(...)`. Run `cargo kani`. Always check that `kani::assume` does not make the harness vacuously unreachable (Kani reports cover/reachability checks).
- **C (`cbmc`)**: Run `cbmc --bounds-check --pointer-check --signed-overflow-check --unwind <N> file.c`.
- **Lean 4 (`lean`)**: Encode the pure specification and proof in a standalone `.lean` file (or Lake project if present), run `lean <file>.lean`, and ensure **zero `sorry` and zero custom `axiom`** statements remain (verify with `#print axioms <theorem_name>`).
- **Dafny (`dafny`)**: Encode `requires` / `ensures` / `invariant` / `decreases` and run `dafny verify <file>.dfy`.
