# CLI tool ownership ledger

This ledger records the staged Nix ownership proposal. A `staged` package is
present in the Home Manager profile but has **not** been activated on a host.
No shared mise declaration may be removed until all assigned hosts have
successfully switched, passed their smoke tests, and recorded a generation.

## Host and profile status

| Host alias | Platform / kind | Home Manager profile | Active generation | Staging evidence |
|---|---|---|---|---|
| `wsl-x64` | Arch Linux / WSL2 / x86_64 | `sshiraki@x86_64-linux` | Not switched | Activation package built; staged CLI smoke checks passed on this host. |
| `linux-arm64` | Linux / WSL2 / aarch64 | `sshiraki@aarch64-linux` | Not switched | Profile evaluation and package-availability metadata pass; native build and host smoke checks pending. |
| `mac-arm64` | macOS / aarch64 | `sshiraki@aarch64-darwin` | Not switched | Profile evaluation and package-availability metadata pass; native build and host smoke checks pending. |
| No registered host | Intel macOS / x86_64 | No Nix profile | Existing setup | Remains on Homebrew/mise; the Intel CI template job is the rendering gate. |

The Nixpkgs `meta` availability check for the staged package set succeeds for
all three Nix system triples. This is not a substitute for native builds or
host-level functional verification. The local staging activation output is
`/nix/store/zlk10398zsaf9j9dj3khr95kbd8qpa4l-home-manager-path`; it is not an
active Home Manager generation.

## Package and consumer audit

`mise` remains configured for every staged tool during this phase. The
`wsl-x64` smoke checks were run with the built Home Manager package path ahead
of mise shims, without activating the profile or writing to the user's home.
All rows marked `staged` still require native verification on
`linux-arm64` and `mac-arm64`.

| Tool (current owner) | Nix attribute → binary (locked Nixpkgs version; current mise version) | Consumer / state notes | Smoke command | `x86_64-linux` / `wsl-x64` | `aarch64-linux` / `linux-arm64` | `aarch64-darwin` / `mac-arm64` | Intel macOS |
|---|---|---|---|---|---|---|---|
| fzf (mise) | `fzf` → `fzf` (`0.75.0`; `0.75.0`) | `.zshrc` history selector | `fzf --version` | staged | staged | staged | mise |
| GitHub CLI (mise) | `gh` → `gh` (`2.106.0`; `2.106.0`) | No direct script consumer found | `gh --version` | staged | staged | staged | mise |
| jq (mise) | `jq` → `jq` (`1.8.2`; `1.8.2`) | No direct script consumer found | `jq --version` | staged | staged | staged | mise |
| Neovim (mise) | `neovim` → `nvim` (`0.12.6`; `0.12.6`) | Config in `private_dot_config/nvim/`; Mason manages editor tooling | `nvim --version` | staged | staged | staged | mise |
| Go (mise) | `go` → `go` (`1.27.4`; `1.27.4`) | Development runtime; prompt may display version | `go version` | staged | staged | staged | mise |
| Stack (mise/Aqua) | `stack` → `stack` (`3.11.1`; `3.11.1`) | `~/.cabal/bin` and `~/.ghcup/bin` remain in mise PATH; prompt may display version | `stack --version` | staged | staged | staged | mise |
| kind (mise) | `kind` → `kind` (`0.33.0`; `0.33.0`) | Kubernetes cluster tooling | `kind version` | staged | staged | staged | mise |
| krew (mise) | `krew` → `krew` (`0.5.0`; `0.5.0`) | Standalone Krew CLI; this package does not provide a `kubectl-krew` plugin shim | `krew version` | staged | staged | staged | mise |
| herdr (mise/Aqua) | `herdr` → `herdr` (`0.9.5`; `0.9.5`) | AI CLI; no direct script consumer found | `herdr --version` | staged | staged | staged | mise |
| hunk (mise/Aqua) | `hunk` → `hunk` (`0.25.0`; `0.25.0`) | AI CLI; no direct script consumer found | `hunk --version` | staged | staged | staged | mise |
| OpenTofu (mise) | `opentofu` → `tofu` (`1.13.11`; `1.13.10`) | Infrastructure CLI | `tofu version` | staged | staged | staged | mise |
| OpenCode (mise/Aqua) | `opencode` → `opencode` (`2.4.1`; `2.4.3`) | `private_dot_config/opencode/opencode.json` | `opencode --version` | deferred: Nixpkgs is older | deferred | deferred | mise |
| D2 (mise/Aqua) | `d2` → `d2` (`0.9.0`; `0.10.0`) | Diagram CLI | `d2 --version` | deferred: Nixpkgs is older | deferred | deferred | mise |
| Bitwarden CLI (mise/Aqua) | `bitwarden-cli` → `bw` (`2026.11.1`; `2026.9.0`) | CLI state is stored under the user's configuration directory; rollback/state compatibility not audited | `bw --version` (temporary `HOME`) | deferred: state/version audit | deferred | deferred | mise |
| Node.js (mise) | `nodejs_26` → `node` (`26.14.0`; `26.13.1`) | Pi is installed by mise/npm; project-local Node selections have not been inventoried. Nix path precedence would shadow mise shims. Pi `1.7.0 --version` passed under Nix Node on `wsl-x64`. | `node --version` | deferred: project-runtime audit | deferred | deferred | mise |
| kubectl (mise) | `kubectl` → `kubectl` (`1.37.2`; `1.37.3`) | `.zshrc` sources generated zsh completion; current mise-owned kubectl generated it successfully | `kubectl version --client` | deferred: Nixpkgs is older | deferred | deferred | mise |
| Antigravity CLI (mise/Aqua) | `antigravity-cli` → `agy` (`1.5.21`; `1.5.20`) | Shares settings with the Antigravity desktop app; Nixpkgs marks the package `unfree` | `agy --version` | deferred: no implicit unfree allowance | deferred | deferred | mise |
| Pi (mise/npm) | No Nixpkgs `pi` attribute | npm-installed CLI; runtime is Node.js | `pi --version` | deferred: no package attribute | deferred | deferred | mise |
| ghcup (mise/Aqua) | `haskellPackages.ghcup` candidate | Nixpkgs evaluation fails because no compatible bindist is available; `~/.ghcup/bin` remains on PATH | `ghcup --version` | deferred: unavailable | deferred | deferred | mise |
| Rust (mise) | `rustup` exists, but is not the pinned Rust toolchain | Current mise tool is Rust `1.100.1`; Nixpkgs `rustup` is a toolchain manager (`1.29.3`), not an equivalent compiler/toolchain | `rustc --version` | deferred: toolchain mismatch | deferred | deferred | mise |
| APM (mise) | No Nix candidate selected | `run_onchange_after_install-skills.sh.tmpl` directly prepends mise paths and runs `apm install -g` | `apm --version` | deferred: consumer not migrated | deferred | deferred | mise |
| sheldon (mise; Homebrew on Intel) | Not selected | `.zshrc` calls `sheldon source`; Intel remains Homebrew-owned | `sheldon --version` | deferred | deferred | deferred | Homebrew |
| Tailscale (mise/systemd) | Not selected | Privileged service script and existing binary-link mismatch are out of scope | `tailscale version` | deferred | deferred | deferred | mise |
| Orca desktop app (mise) | Not selected | GUI application; explicitly outside this phase | N/A | deferred | deferred | deferred | mise |
| Antigravity desktop app (mise/Homebrew) | Not selected | GUI application; explicitly outside this phase | N/A | deferred | deferred | deferred | Homebrew |
| `npiperelay` (mise) | Not selected | WSL-only relay dependency; supported only on x86_64 WSL. ARM64 WSL relay remains omitted. | Relay smoke is deferred to host rollout | deferred: mise on x64 WSL | deferred: unsupported relay | N/A | N/A |

## Staged package set

The Home Manager modules currently include only these 11 binaries:

- Common: `fzf`, `gh`, `jq`, `nvim`
- Development: `go`, `stack`
- Kubernetes: `kind`, `krew`
- AI: `herdr`, `hunk`
- Infrastructure: `tofu`

The package-output test evaluates the three system profiles and asserts that
these binaries are present while the explicitly deferred candidates remain
absent. No mise declaration is removed. No Home Manager profile has been
activated on any registered host.

## Cutover gate

For each registered host, record the exact Home Manager generation and
successful binary provenance/smoke checks before marking its rows `verified`.
Only after all hosts sharing a mise declaration are verified may a separate
source revision remove or narrow that declaration. Keep mise pruning disabled.
