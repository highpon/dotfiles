---
name: git-worktree-workflow
description: >-
  Automatically isolates all file-modifying AI work inside a dedicated Git worktree under
  .worktrees/ without asking for permission, covering the full lifecycle from preflight safety
  checks to cleanup. Use this skill whenever you are about to create, edit, delete, or refactor
  files in a Git repository — including feature implementation, bugfixes, refactoring, scripts,
  tests, config/dotfiles edits, migrations, or doc updates — even if the user never mentions
  "worktree" or "branch". Also use it when managing parallel tasks across multiple worktrees,
  syncing .env/local files into a worktree, or finishing and cleaning up a worktree (PR, merge,
  remove, prune). Takes precedence over interactive worktree consent prompts by treating automatic
  .worktrees/ isolation as the user's standing preference. Skip only for strictly read-only tasks
  (Q&A, codebase investigation, read-only reviews), non-Git directories, or when the user
  explicitly asks to edit in place without a worktree.
---

# Git Worktree Workflow

Automatically isolate every file-modifying task in a dedicated Git worktree under `.worktrees/<branch>`.

**Why this matters:** Editing directly in the primary checkout risks colliding with the user's uncommitted work, polluting `main`, breaking concurrent agent sessions, and making rollback painful. Isolating each task in its own worktree keeps the primary checkout pristine, lets multiple tasks run safely in parallel, and gives every change a clean branch from creation through merge or PR cleanup.

**Standing preference:** The user wants file-modifying work isolated in `.worktrees/<branch>` **automatically without asking**. Do not pause to ask "Would you like me to create a worktree?" — run preflight and create the worktree immediately. If another skill (such as `using-git-worktrees`) asks for consent, treat this skill as the user's declared standing consent.

## When to Apply (and When to Skip)

- **Apply automatically** before creating, editing, moving, or deleting any repository file (code, tests, configs, dotfiles, scripts, docs, migrations), and whenever listing, coordinating, or cleaning up worktrees.
- **Skip** when:
  - The task is strictly read-only (questions, code reading, architecture Q&A, read-only PR reviews, planning in chat with no repo file writes).
  - The directory is not inside a Git repository (`git rev-parse --is-inside-work-tree` fails).
  - The user explicitly asks to edit directly in the current checkout without creating a worktree.

## Workflow Overview

```
0. Preflight: verify Git repo, detect existing worktree/submodule, inspect dirty state & active worktrees
        │
        ├─ Already in linked worktree → stay here, skip creation (go to Step 3/4)
        ▼
1. Resolve & refresh base ref (fetch origin safely; never mutate primary checkout)
        │
        ▼
2. Pick semantic branch name, verify .worktrees/ is ignored, create .worktrees/<branch>
        │
        ▼
3. Carry over gitignored local config (.env, etc.) & set up dependencies if needed
        │
        ▼
4. Do ALL file edits, git commands, and verification strictly inside the worktree path
        │
        ▼
5. Finish: verify, commit, integrate (PR / merge / keep), and safely remove & prune when done
```

---

## Step 0: Preflight & Safety Detection

Run a quick preflight before creating anything:

```bash
REPO_ROOT=$(git rev-parse --show-toplevel)
GIT_DIR=$(cd "$(git rev-parse --git-dir)" && pwd -P)
GIT_COMMON=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)
SUPERPROJECT=$(git rev-parse --show-superproject-working-tree 2>/dev/null || true)
CURRENT_BRANCH=$(git branch --show-current)
git status --porcelain
git worktree list --porcelain
```

Interpret the state before acting:

1. **Already in a linked worktree (`GIT_DIR != GIT_COMMON` and `SUPERPROJECT` is empty):**
   - Do **not** create a nested worktree — nesting worktrees confuses Git metadata and strands branches.
   - Stay in the current worktree, briefly report its path and branch (or note detached HEAD if `CURRENT_BRANCH` is empty, so a branch is created before finishing), and proceed directly to Step 3/4.
2. **Inside a Git submodule (`SUPERPROJECT` is non-empty):**
   - `GIT_DIR != GIT_COMMON` is also true for submodules. Do not mistake a submodule for a worktree; treat it as a normal checkout (or isolate inside the superproject if the task spans both).
3. **Dirty primary checkout (`git status --porcelain` is non-empty):**
   - **Never** run `git checkout`, `git pull`, `git reset`, or `git stash` in the primary checkout — those commands risk destroying or tangling the user's in-progress edits.
   - `git worktree add` creates an independent directory from a ref, leaving the primary checkout completely untouched.
   - Only ask the user if the task clearly depends on their uncommitted primary-checkout edits; otherwise branch cleanly from the base ref and mention that the primary checkout's uncommitted changes were left untouched.
4. **Existing parallel worktrees:**
   - Check `git worktree list --porcelain` to see what branches and paths are active. If the user is continuing an existing worktree task, work inside that existing worktree instead of duplicating it.

---

## Step 1: Resolve & Refresh the Base Branch

Determine the base ref without touching the primary working tree:

```bash
# 1. Detect default branch (origin/HEAD -> main -> master -> current branch)
BASE_BRANCH=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||' || true)
if [ -z "$BASE_BRANCH" ]; then
  if git show-ref --verify --quiet refs/heads/main; then BASE_BRANCH=main
  elif git show-ref --verify --quiet refs/heads/master; then BASE_BRANCH=master
  else BASE_BRANCH=$(git branch --show-current); fi
fi
```

Refresh remote tracking refs safely if `origin` exists:
- Run `git fetch origin --prune` (non-fatal if offline or no remote — fall back to local refs and note it).
- Choose `BASE_REF` carefully:
  - If `refs/remotes/origin/$BASE_BRANCH` exists, check whether local `$BASE_BRANCH` has unpushed commits ahead of `origin/$BASE_BRANCH` (`git rev-list --count "origin/$BASE_BRANCH..$BASE_BRANCH"` when local branch exists).
  - If local `$BASE_BRANCH` is NOT ahead (0 unpushed commits) or does not exist locally, use `origin/$BASE_BRANCH` so the worktree starts from the latest remote state.
  - If local `$BASE_BRANCH` IS ahead of `origin/$BASE_BRANCH` (or there is no remote), use local `$BASE_BRANCH` so local commits are not silently dropped — and note this briefly.
- If the user explicitly asks to branch from a specific branch/tag/commit (e.g., `release/v2`), honor that as `BASE_REF`.

---

## Step 2: Branch Naming, Ignore Safety, and Worktree Creation

### Branch Naming Convention

Use `<type>/<short-kebab-slug>` in lowercase ASCII (2–5 words):
- `feat/<slug>` — new features or capabilities
- `fix/<slug>` — bug fixes and regressions
- `refactor/<slug>` — restructuring without behavior change
- `chore/<slug>` — tooling, dependencies, dotfiles, maintenance
- `docs/<slug>` — documentation updates
- `test/<slug>` — test additions or harnesses
- `perf/<slug>` / `ci/<slug>` — performance or CI/CD changes
- `ai/<slug>` — fallback when none of the semantic types fit

If the repository defines its own branch naming rule (e.g., ticket prefixes in `AGENTS.md`), follow the repo rule.

### Avoid Collisions (Parallel Tasks)

Before creating the worktree, check both branch and path availability:
- `git show-ref --verify --quiet "refs/heads/$BRANCH"`
- `test -e "$REPO_ROOT/.worktrees/$BRANCH"`

If either already exists for a different task, append a short disambiguator (e.g. `-2` or a more specific slug) instead of forcing or reusing an unrelated branch.

### Verify `.worktrees` Is Ignored (Without Polluting `main`)

Ensure `.worktrees/` is ignored **before** adding the worktree so worktree files can never be accidentally staged or committed:

```bash
if ! git check-ignore -q .worktrees/; then
  EXCLUDE_FILE="$GIT_COMMON/info/exclude"
  mkdir -p "$(dirname "$EXCLUDE_FILE")"
  printf '\n# Local git worktrees\n.worktrees/\n' >> "$EXCLUDE_FILE"
fi
git check-ignore -q .worktrees/
```

**Why `$GIT_COMMON/info/exclude` first:** Writing to `.git/info/exclude` ignores `.worktrees/` locally across all worktrees of the repository immediately without modifying tracked `.gitignore` or making an unsolicited commit on `main`. If the user wants `.worktrees/` ignored across all repositories or shared with teammates, mention adding `.worktrees/` to `~/.config/git/ignore` (global gitignore) or the project's `.gitignore`.

### Create the Worktree

```bash
WORKTREE_PATH="$REPO_ROOT/.worktrees/$BRANCH"
git worktree add -b "$BRANCH" "$WORKTREE_PATH" "$BASE_REF"
```

Announce concisely once created (one short line is enough):
`Created worktree at .worktrees/<branch> (branch: <branch>, base: <base-ref>).`

If `git worktree add` fails due to a sandbox/permission restriction, explain the exact error to the user and ask before falling back to editing in place.

---

## Step 3: Local Config Inheritance & Environment Setup

Read [`references/setup-and-cleanup.md`](references/setup-and-cleanup.md) for the exact patterns when the project has `.env` files, package managers, or build steps.

In summary:
1. **Carry over gitignored local config files** (such as `.env`, `.env.local`, `.env.development`, `.envrc`, `.npmrc`) that exist in `$REPO_ROOT` and are ignored by Git:
   - Copy (`cp -p`) mutable config files into `$WORKTREE_PATH` so edits in one worktree do not mutate another; never overwrite tracked files or print secret contents in logs/responses.
   - Check nested service directories in monorepos when relevant to the task.
2. **Install dependencies only when the task needs them**:
   - For code/test/build tasks, detect the lockfile/ecosystem (`pnpm`, `yarn`, `bun`, `npm`, `uv`, `poetry`, `cargo`, `go`, etc.) and install dependencies inside `$WORKTREE_PATH`.
   - For pure docs/config edits that do not run builds or tests, skip unnecessary installs.
3. **Verify baseline when appropriate**: For non-trivial code changes, run relevant fast tests in `$WORKTREE_PATH` if there is any doubt about baseline health.

---

## Step 4: Work Strictly Inside the Worktree

Many agent runtimes start every shell command in the original workspace root rather than remembering `cd`. Guard against editing the wrong tree:

- **File tools (read/edit/write):** Always target paths under `$WORKTREE_PATH/...`, never `$REPO_ROOT/...`.
- **Shell commands:** Always prefix with `cd "$WORKTREE_PATH" && ...` or use `git -C "$WORKTREE_PATH" ...`.
- **Subagents / parallel workers:** Pass the exact `$WORKTREE_PATH` (or give each independent task its own worktree under `.worktrees/<branch>`).
- **Sanity check:** Before finishing, confirm the primary checkout was not accidentally modified (its `git -C "$REPO_ROOT" status --porcelain` matches what you saw in Step 0).

---

## Step 5: Finish, Integrate, and Clean Up

See [`references/setup-and-cleanup.md`](references/setup-and-cleanup.md) for detailed cleanup, PR, merge, and parallel-management commands.

Before wrapping up:
1. **Verify inside `$WORKTREE_PATH`**: Run relevant tests/linters/checks and inspect `git -C "$WORKTREE_PATH" status` and `git -C "$WORKTREE_PATH" diff`.
2. **Commit cleanly** on `$BRANCH` (unless the user asked to leave changes uncommitted).
3. **Integrate according to the user's request**:
   - **PR requested:** Push with `git -C "$WORKTREE_PATH" push -u origin "$BRANCH"`, open the PR (`gh pr create`), and ask whether to keep the worktree for review follow-ups or remove it now.
   - **Local merge requested:** Confirm the primary checkout is clean and on the target base branch, merge cleanly, and then remove the worktree and delete the merged branch.
   - **No integration method specified:** Keep the worktree intact so work is never lost. Report:
     - Worktree path (`.worktrees/<branch>`)
     - Branch name & commit/diff summary
     - Verification results
     - Clear next-step options (create PR, merge to `<base>`, continue working, or discard & remove worktree).
4. **Safe removal (only when merged, pushed + user confirmed, or user explicitly confirms discarding)**:
   - Check `git -C "$WORKTREE_PATH" status --porcelain` first — never silently discard uncommitted work or unmerged commits.
   - Remove via Git (never raw `rm -rf`):
     ```bash
     git -C "$REPO_ROOT" worktree remove "$WORKTREE_PATH"
     git -C "$REPO_ROOT" worktree prune
     ```
   - Delete merged branch with `git -C "$REPO_ROOT" branch -d "$BRANCH"` (only use `-D` / `--force` with explicit user confirmation).
   - Remove any now-empty parent directories under `.worktrees/` (e.g., `.worktrees/feat`) safely with `rmdir` so `.worktrees/` stays tidy.
