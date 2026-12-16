# dotfiles

Personal dotfiles managed with [chezmoi](https://www.chezmoi.io/).

## Setup

### 1. Install chezmoi

```sh
# Arch Linux / CachyOS
sudo pacman -S chezmoi

# macOS
brew install chezmoi

# Other platforms
sh -c "$(curl -fsLS get.chezmoi.io)"
```

### 2. Apply the dotfiles

On a new machine, clone and apply in one step
(chezmoi puts its copy of the repo in `~/.local/share/chezmoi`):

```sh
chezmoi init --apply git@github.com:highpon/dotfiles.git
```

If you already cloned this repository somewhere else (e.g. `~/git/dotfiles`),
point chezmoi at that clone instead:

```sh
mkdir -p ~/.config/chezmoi
echo 'sourceDir = "~/git/dotfiles"' > ~/.config/chezmoi/chezmoi.toml
```

Then preview the changes and apply them:

```sh
chezmoi diff   # show what will change in $HOME
chezmoi apply  # write the files
```

Existing files such as `~/.zshrc` will be overwritten, so back them up first if needed.

### 3. OS packages

`chezmoi apply` first installs the OS packages the dotfiles depend on:

- Arch Linux: `packages/pacman.txt` (only missing packages, via `sudo pacman -S --needed`),
  then `packages/aur.txt` via [paru](https://github.com/Morganamilo/paru)
- macOS: `packages/Brewfile` (via `brew bundle`; install [Homebrew](https://brew.sh) first)

The script runs again whenever one of these lists changes.

After that, `run_once_after_set-login-shell.sh` makes zsh the login shell with
`chsh` (it asks for your password). Only `.zshrc` activates mise, so the tools
below are not on PATH in other shells. Log out and back in once it has run.

### 4. Tools are installed by mise

The only tool you need to bootstrap is [mise](https://mise.jdx.dev/).
On `chezmoi apply`, the `run_onchange_install-tools.sh` script installs mise
into `~/.local/bin` if it is missing, then runs `mise install` for every tool in
`~/.config/mise/config.toml` (neovim, sheldon, gh, fzf, bw, kubectl, node, ...).
The script runs again whenever that config changes.

The same config works on Linux and macOS (x64 and arm64). Tools that ship a
different release file per platform, like Orca, set `asset_pattern` for each one under
`[tools."github:<owner>/<repo>".platforms]`. sheldon has no Intel Mac binary,
so on an Intel Mac it has to be installed separately (e.g. `brew install sheldon`).
`eza` does not ship macOS release binaries, so it is installed by mise on Linux and
by Homebrew (`packages/Brewfile`) on macOS.

To add a tool, add it to `private_dot_config/mise/config.toml` and run
`chezmoi apply`. Tools that mise has no short name for can use the aqua
backend, e.g. `"aqua:rossmacarthur/sheldon" = "0.8.5"`.

Pin exact versions (not `latest`) so that Renovate can open update PRs.
Renovate groups minor/patch updates into one weekly PR and auto-merges it;
major updates get their own PR. Run `chezmoi update` to pull and install them.

### 5. AI coding tools

- **OpenCode** and **Pi** are installed by mise (see step 3).
- `~/.config/opencode/opencode.json` is managed as a normal file.
- `~/.pi/agent/settings.json` is managed in `private_dot_pi/agent/settings.json`.
  Pi credentials (`~/.pi/agent/auth.json`) are not managed or stored in this repo.
- OpenCode auto-update is disabled because mise and Renovate manage its version.
- **Antigravity CLI** (`agy`) is installed by mise. The CLI (`/config`) and the
  Antigravity 2.0 app share `~/.gemini/antigravity-cli/settings.json` and both
  write to it, so `modify_private_settings.json` only merges the keys listed in it
  (`colorScheme`, `model`, and `toolPermission` / `artifactReviewPolicy` set to
  `always-proceed` so tool calls and artifacts are approved without prompting).
  Conversations, logs, caches and project IDs under `~/.gemini` are not managed.
- **Antigravity 2.0** (desktop app) is installed by mise on Linux (`http`
  backend, since it is not in the aqua registry) and as a Homebrew cask on
  macOS. On Linux it is not put on PATH (`antigravity` is the CLI); launch it
  from `~/.local/share/applications/antigravity.desktop`. Renovate follows the
  app's update feed through a custom datasource.
- **APM (Agent Package Manager)** is installed by mise (`apm`).
  AI agent skills are declared in `~/.apm/apm.yml` (`dot_apm/apm.yml`) and pinned in
  `dot_apm/apm.lock.yaml`. On `chezmoi apply`, `run_onchange_after_install-skills.sh`
  runs `apm install -g` to automatically deploy and sync skills across
  Antigravity (`~/.agents/skills`) and OpenCode
  (`~/.config/opencode/skills`).
  - **Default skills**:
    - **Custom skills** (`dot_apm/skills/`): `plan-review-loop` (submits drafted plans to a stronger/smarter model for rubric-scored review and iterates until passing quality gates), `impl-review-loop` (implements against verification criteria test-first, collects fresh test evidence, and iterates with a stronger/smarter code reviewer until passing quality gates), `pr-create` (drafts PRs following repository PR templates, iterates with a stronger/smarter reviewer model until passing quality gates, creates the PR via `gh`, and opens it in the browser), `git-worktree-workflow` (automatically isolates file-modifying AI work in `.worktrees/<branch>` without prompting, covering preflight safety checks, base refresh, `.env` carryover, parallel task collision avoidance, and safe merge/PR cleanup).
    - **Engineering discipline & workflow**: `obra/superpowers` (structured SDLC methodology: brainstorming, writing-plans, executing-plans, TDD, systematic-debugging, subagents, and verification-before-completion across 15 skills + SessionStart hook), `grill-with-docs` (interactive requirement drilling & ADR generation), `diagnosing-bugs` (systematic root cause analysis & regression tests), and `tdd` (enforced Red-Green-Refactor cycles).
    - **Language & code quality**: `use-modern-go` (version-specific modern Go idioms via JetBrains CLI), `review-and-refactor` (code smell inspection & refactoring), `frontend-design` (UI & a11y patterns), `webapp-testing` (web & unit test authoring).
    - **Documentation & meta**: `doc-coauthoring` (collaborative drafting of specs, postmortems & guides), `pdf` (PDF document processing), `skill-creator` (custom skill creation & eval), `mcp-builder` (custom MCP server implementation).
  - **Adding / updating skills**: Add packages to `dot_apm/apm.yml` or run
    `apm install -g <package>` in your terminal, sync changes back to `dot_apm/`
    (or re-run `apm lock`), and run `chezmoi apply`. To refresh pinned versions,
    run `apm update -g` and update `dot_apm/apm.lock.yaml`.
- **Google Workspace CLI (`gwscli`)** is downloaded directly from Google via
  `.chezmoiexternal.toml.tmpl` into `~/.local/bin/gwscli` (with `README.md` and
  `NOTICES.txt` in `~/.gwscli/`). Because Google serves unversioned release URLs,
  chezmoi refreshes it weekly (`refreshPeriod = "168h"`); run `chezmoi apply -R`
  to pull an update immediately. Whenever `gwscli` is installed or updated,
  `run_after_sync-gwscli-skills.sh` automatically syncs its packaged agent skills
  into `~/.agents/skills` and `~/.config/opencode/skills` without touching
  APM-managed skills. OAuth clients and tokens are not managed in this repo;
  authenticate manually after setup with `gwscli auth setup` and `gwscli auth login`
  (see `~/.gwscli/README.md`).

### 6. Ghostty and fonts

- `~/.config/ghostty/config.ghostty` sets the font to JetBrains Mono.
- The font itself is downloaded by chezmoi from the official release
  (`.chezmoiexternal.toml.tmpl`) into `~/.local/share/fonts` on Linux and
  `~/Library/Fonts` on macOS. Its version is pinned and updated by Renovate.
- On Linux, the font cache is refreshed after the font changes.

### 7. Editors (VS Code, Zed)

- **Zed** is installed from `packages/` (`zed` from pacman on Arch, the `zed`
  cask on macOS; the Linux binary is `zeditor`). Its settings are in
  `~/.config/zed/settings.json` on both OSes.
- **VS Code** is installed from `packages/`: `visual-studio-code-bin` from the
  AUR on native Arch Linux (the Microsoft build, so the official extension
  marketplace works) and the `visual-studio-code` cask on macOS. On WSL,
  `visual-studio-code-bin` is skipped and the Windows VS Code CLI is linked into
  `~/.local/bin/code` when installed on Windows.
- VS Code's `settings.json` lives in `~/.config/Code/User` on Linux and
  `~/Library/Application Support/Code/User` on macOS. Both are rendered from one
  shared template, `.chezmoitemplates/vscode-settings.json`; edit that file.
- Extensions are listed in `packages/vscode-extensions.txt`.
  `run_onchange_after_install-vscode-extensions.sh` installs them with
  `code --install-extension` whenever the list changes (skipped cleanly if
  `code` — or Windows VS Code on WSL — is not installed). Extensions removed
  from the list are not uninstalled.

### 8. SSH key (Bitwarden) and commit signing

The SSH private key is stored only in Bitwarden. The Bitwarden desktop app's
SSH agent serves it to ssh and git, so no private key file is kept in `~/.ssh`.

On a new machine:

1. Open the Bitwarden desktop app (installed from `packages/`), log in, and
   enable **Settings → Enable SSH agent**.
2. Open a new shell. `.zshrc` and `~/.ssh/config` use
   `~/.bitwarden-ssh-agent.sock` whenever it exists.
3. Check with `ssh-add -l` and `ssh -T git@github.com`.

On WSL, use the **Windows** Bitwarden app instead (enable its SSH agent the
same way). A systemd user socket (`bitwarden-ssh-agent-relay.socket`, enabled
by a `run_onchange_` script) listens on `~/.bitwarden-ssh-agent.sock` and
relays each connection to the Windows agent's named pipe with `npiperelay.exe`
(installed by mise), so `.zshrc` and `~/.ssh/config` work unchanged.

The key is the `github-signing-commit` SSH key item in Bitwarden. Its public
key is kept in this repo (`private_dot_ssh/bitwarden_ed25519.pub`); ssh uses it
for github.com, and commits and tags are signed with it. It is registered on
GitHub as both an authentication key and a signing key. Bitwarden must be running and unlocked
to push over SSH or to commit.

Global git ignores (e.g. `.DS_Store`) are in `~/.config/git/ignore`.

## Updating

```sh
chezmoi update  # git pull + apply
```

Edit files in the source directory (`chezmoi cd`), or run `chezmoi edit <file>`,
then run `chezmoi apply`.

### Renovate (GitHub Actions)

Dependencies (`mise` tools, `.chezmoiexternal.toml.tmpl`, and GitHub Actions) are
updated by self-hosted Renovate via `.github/workflows/renovate.yml`, scheduled
for Monday mornings JST (with a follow-up pass 45 minutes later so PRs that pass
`Check downloads` auto-merge promptly) and also runnable manually via
**Actions → Renovate → Run workflow**.

Authentication uses a dedicated private GitHub App installed on `highpon/dotfiles`
so Renovate mints short-lived installation tokens via `actions/create-github-app-token`,
triggers `Check downloads` on PRs, updates `.github/workflows/*.yml`, and signs
commits via the GitHub API (`RENOVATE_PLATFORM_COMMIT=enabled`).

Required GitHub App repository permissions:

- **Contents**, **Pull requests**, **Issues**, **Workflows**: `Read and write`
- **Checks**, **Commit statuses**, **Metadata**: `Read-only`

Configure the repository variable and secret in GitHub Actions:

```sh
gh variable set RENOVATE_APP_ID --body "<app-id>" -R highpon/dotfiles
gh secret set RENOVATE_APP_PRIVATE_KEY -R highpon/dotfiles < private-key.pem
```

If the hosted Mend Renovate GitHub App is still installed on this repository,
disable or uninstall it so it does not run in parallel with the workflow.

Files listed in `.chezmoiignore` (such as this README) are not copied into `$HOME`.
