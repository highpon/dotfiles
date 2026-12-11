# Dynamic Verification Triage Matrix

Use this matrix after running `scripts/detect_verification_env.sh` to dynamically select the **right verification layer(s)** for the repository and task. Never force a heavy theorem prover onto a task better served by SMT or MBT, and never rely solely on example-based unit tests when state-space explosion or logical contradictions are the real risk.

---

## Step A: Scope Gate (Skip vs. Engage)

| Task Signal | Decision | Rationale |
|---|---|---|
| Typo, comment, logging, CSS/copy tweak, trivial 1-file CRUD wiring | **SKIP** | Formal methods add overhead without meaningful invariant risk. |
| Pure Q&A or read-only code review (unless user explicitly asks for formal analysis) | **SKIP** | No artifacts or invariants to verify. |
| State machine, lifecycle transitions, retry/backoff, concurrency, idempotency, distributed reconciliation (e.g., K8s Operator/CRD) | **ENGAGE (High)** | Interleavings, stale reads, and partial failures escape example-based tests. |
| Schema/API constraints, CEL `XValidation`, conversion webhooks, policy/RBAC/IAM/Cedar/OPA rules | **ENGAGE (High)** | Contradictions, unintended allow paths, and round-trip loss are mathematically checkable. |
| Financial/billing/quota/rate-limit arithmetic, resource allocation, scheduling | **ENGAGE (High)** | Conservation laws, monotonicity, and overflow/rounding bounds are ideal invariants. |
| Parser/serializer/codec, config generator/template wrapper (e.g., K8s Job/PodSpec wrapper) | **ENGAGE (Medium-High)** | Round-trip properties and universal output safety policies catch edge-case combinations. |
| Performance refactor / algorithm rewrite with existing reference behavior | **ENGAGE (Medium-High)** | Equivalence checking / differential PBT guarantees zero behavior drift. |

---

## Step B: Risk Pattern → Verification Layer Routing

Pick **1 Primary** and (optionally) **1 Secondary** layer based on the dominant failure modes of the current task.

| Risk / Task Archetype | Primary Layer | Preferred Tools (in order of availability) | Secondary Layer (Implementation Bridge) | Typical Invariants to Formalize |
|---|---|---|---|---|
| **1. Reconciler / State Machine / Distributed Protocol**<br>*(K8s Operators, Job wrappers, workflows, queues, sagas, locks)* | **Design Model Checking** (or **Bounded Model Checking**) | 1. `quint`<br>2. `tlc` (TLA+)<br>3. `z3` (SMT bounded trace encoding)<br>4. Language-native **Model-Based Testing (MBT)** | **Fault-Injected MBT / PBT**<br>(`go rapid`, `rust proptest`, `py hypothesis`, `ts fast-check`) | `AtMostOneActiveJob` (under `Forbid`), `NoOrphanedResourceAfterDelete`, `TerminalStateIrreversible`, `IdempotentReconcile`, `EventualConvergence`, `NoFinalizerDeadlock` |
| **2. API Schema, CEL Rules, AuthZ / RBAC / Policy Logic**<br>*(CRD validation, IAM/RBAC, feature flags, admission policies)* | **SMT Constraint Solving** | 1. `z3` (CLI SMT-LIB2 or Python `z3`)<br>2. `cvc5`<br>3. `alloy` / `cedar` | **Executable Policy / Admission Tests**<br>(`cue`, `opa`, `conftest`, `kyverno`, `envtest`/CEL unit tests) | `Satisfiability` (valid configs aren't accidentally impossible), `NoPrivilegeEscalation`, `MutualExclusionEnforced`, `ImmutableFieldLocked`, `DefaultValueValid` |
| **3. Template / Manifest Generator Safety**<br>*(K8s Job/PodSpec wrap, Helm/Kustomize/IaC generators)* | **Property-Based Fuzzing + Deterministic Policy Gate** | 1. Language PBT + `cue` / `opa` / `kyverno`<br>2. Language PBT + embedded assertion oracle | **SMT** (if conditional field overrides have complex interactions) | For ALL valid inputs: `runAsNonRoot == true`, `ResourceLimitsPresent`, `OwnerRefSet`, `UserInputCannotOverrideSecurityContext` |
| **4. Parser / Serializer / Version Conversion**<br>*(CRD v1alpha1↔v1beta1, codecs, migrations)* | **Round-Trip & Differential PBT** | 1. Language PBT (`rapid`, `proptest`, `hypothesis`, `fast-check`)<br>2. `z3` / `kani` / `cbmc` (for bit-exact or panic-free bounds) | **Fuzzing** (`go test -fuzz`, `cargo fuzz`) | `Decode(Encode(x)) == x`, `Convert(Revert(x)) == x` (or lossless projection), `NoPanicOnArbitraryInput` |
| **5. Arithmetic, Quotas, Scheduling, Algorithms**<br>*(Billing, token buckets, bin packing, sorting/merging)* | **SMT / Bounded Verification** or **Deductive Proof** | 1. `z3` (numeric/logic bounds)<br>2. `kani` (Rust) / `cbmc` (C) / `dafny`<br>3. `lean` (pure math / critical core proof) | **Language PBT** (`rapid`, `proptest`, `hypothesis`, `fast-check`) | `ConservationOfSum`, `NonNegativeBalance`, `NoOverflow`, `Monotonicity`, `Termination` |
| **6. Refactor / Optimization Equivalence**<br>*(Replacing slow/legacy code with optimized version)* | **Equivalence Checking** | 1. `z3` (for pure decision/arithmetic functions)<br>2. `kani` / `cbmc` (for Rust/C)<br>3. Differential PBT (`old(x) == new(x)`) | Regression unit tests for discovered edge cases | `forall x in ValidDomain: NewImpl(x) == RefImpl(x)` |

---

## Step C: Fallback Matrix (When Ideal Tool Is Not Installed)

Always inspect `installed_tools` from `detect_verification_env.sh` before choosing a tool. **Never block or fail just because a niche CLI (like `quint` or `kani`) is missing.**

| Ideal Tool Missing | Immediate Zero-Install Fallback | When to Suggest Installing the Ideal Tool |
|---|---|---|
| `quint` / `tlc` (Model Checking) | **Option 1**: Bounded state-transition model in **`z3`** (SMT-LIB2 or Python) for N-step trace counterexamples.<br>**Option 2**: Stateful **MBT** in the repo's native language (`go test` with deterministic state-machine generator / `rapid`, `hypothesis` `RuleBasedStateMachine`, `proptest`, `fast-check`). | Suggest `quint` (lightweight npm install) or `tlc` if the repo maintains a long-lived distributed protocol / K8s operator with subtle liveness/interleaving risks. |
| `z3` Python bindings (`z3_python: false`) when `z3_cli: true` | Generate standard **SMT-LIB2 (`.smt2`)** files and execute `z3 file.smt2` directly. SMT-LIB2 works with zero Python packages! | No install needed — `z3` CLI with SMT-LIB2 is fast, portable, and self-contained. |
| `cue` / `opa` / `kyverno` | Encode the policy invariants as a pure validator function in the repo's native test suite and hammer it with PBT/random valid input generation. | Suggest `cue` or `opa` if policy rules are shared across multiple repositories or CI pipelines. |
| `kani` / `dafny` / `lean` | Use `z3` SMT-LIB2 on the extracted core logic + native language PBT (`proptest` / `rapid` / `hypothesis`). | Suggest `kani` (Rust) or `lean` only for mission-critical kernels (cryptography, consensus, safety-critical parsers) where mathematical proof justifies the cost. |
| PBT library not in `go.mod` / `package.json` | **Do NOT silently add third-party dependencies to `go.mod` / `package.json` without checking repo policy.** First check if standard library suffices (e.g., Go `testing/quick` or deterministic seeded state-machine fuzzer in `_test.go`, `go test -fuzz`, Python stdlib `random` + shrink loop), or ask before adding `pgregory.net/rapid` / `fast-check`. | Recommend adding the ecosystem's standard PBT library (`rapid`, `fast-check`, `proptest`, `hypothesis`) if the repo benefits from permanent stateful PBT. |

---

## Step D: Architecture Leverage ("Verified Core, Tested Shell") & Concurrency Scope

If the target logic mixes I/O (HTTP, DB, K8s API client calls) with complex state transitions or decision rules:
- **Extract or identify the Pure Decision Core** (e.g., `PlanReconcile(observedState) -> Actions`, `EvaluatePolicy(req, rules) -> Decision`, `BuildJobSpec(crd) -> JobSpec`).
- Run formal verification (SMT / Model Checking / MBT / PBT) directly against that pure core — this avoids brittle mocks, makes counterexample traces tiny and deterministic, and keeps verification fast (milliseconds to seconds).
- Keep thin I/O adapters covered by integration tests (`envtest`, fake clients, contract tests).
- **Check shared mutable state concurrency explicitly**: When verifying stateful in-memory structures (ledgers, caches, rate limiters, registries), decide up front whether concurrent caller access is in scope. If it can be shared across goroutines/threads, protect invariants under concurrency (e.g., synchronization + `-race` stress tests) instead of silently assuming single-threaded callers — or explicitly flag single-threadedness in **Assumptions & Residual Risk**.
