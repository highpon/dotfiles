# Worktree Setup, Parallel Management, and Cleanup Reference

Load this reference when carrying over local config files, installing dependencies, managing multiple concurrent worktrees, or finishing/cleaning up a worktree.

## 1. Carrying Over Gitignored Local Config Files

New Git worktrees contain only tracked files. Local untracked/gitignored config files (like `.env`) are missing unless carried over from the primary checkout.

### Safe Copy Script Pattern

```bash
# Copy common root-level gitignored local config files without leaking secrets
for f in .env .env.local .env.development .env.development.local .env.test .env.test.local .envrc .npmrc; do
  if [ -f "$REPO_ROOT/$f" ] && git -C "$REPO_ROOT" check-ignore -q "$f" && [ ! -e "$WORKTREE_PATH/$f" ]; then
    cp -p "$REPO_ROOT/$f" "$WORKTREE_PATH/$f"
    echo "Copied ignored local config: $f"
  fi
done
```

Guidelines:
- **Verify ignored before copying**: Using `git check-ignore -q` avoids copying tracked files (which Git already checked out).
- **Prefer `cp -p` over symlinks** for `.env*` files so task-specific tweaks (like changing a port or test flag) do not accidentally mutate the user's primary checkout or sibling worktrees.
- **Symlinks are fine** for large read-only local data directories or local fixture caches when explicitly useful.
- **Never display file contents** of `.env*` or credential files in stdout or responses — report only the filenames copied.
- **Monorepos**: If the task targets a subdirectory (e.g., `apps/web` or `services/api`), check that subdirectory for ignored `.env*` files too and copy them to the matching relative path in `$WORKTREE_PATH`.

## 2. Ecosystem Dependency Setup

Run dependency setup inside `$WORKTREE_PATH` only when the task needs builds, tests, or typechecks:

| Ecosystem | Detection (in `$WORKTREE_PATH`) | Setup Command |
|---|---|---|
| Node (pnpm) | `pnpm-lock.yaml` | `pnpm install --frozen-lockfile` |
| Node (yarn) | `yarn.lock` | `yarn install --frozen-lockfile` |
| Node (bun) | `bun.lock` or `bun.lockb` | `bun install --frozen-lockfile` |
| Node (npm) | `package-lock.json` or `package.json` | `npm ci` (fallback `npm install`) |
| Python (uv) | `uv.lock` | `uv sync` |
| Python (poetry) | `poetry.lock` | `poetry install` |
| Python (pip) | `requirements.txt` | Create/reuse venv & `pip install -r requirements.txt` |
| Go | `go.mod` | `go mod download` (usually automatic on `go test`) |
| Rust | `Cargo.toml` | `cargo fetch` (or let `cargo test` build) |
| Ruby | `Gemfile` | `bundle install` |

If an offline environment blocks dependency installation, report the error clearly instead of silently skipping verification.

## 3. Managing Multiple Parallel Worktrees

When running or coordinating several tasks concurrently:

### Inspect Active Worktrees

```bash
git worktree list
# Detailed machine-readable state (shows branch, HEAD, locked, prunable):
git worktree list --porcelain
```

### Rules for Parallel Safety

1. **One task = one branch = one worktree**: Git prevents checking out the same branch in two worktrees simultaneously. Give every independent task its own `<type>/<slug>` branch and `.worktrees/<type>/<slug>` path.
2. **Collision resolution**: If `.worktrees/fix/auth` or `refs/heads/fix/auth` already exists for another task, choose a more specific slug (e.g., `fix/auth-token-expiry`) or suffix (`fix/auth-2`).
3. **Port / DB isolation**: When running local dev servers or databases across parallel worktrees, avoid port collisions (use different `PORT` env vars in the worktree's copied `.env.local` if needed).
4. **Never interfere with sibling worktrees**: Only touch `$WORKTREE_PATH`. Do not edit, prune, or remove another task's active worktree unless the user explicitly asks to clean up worktrees.
5. **Cleanup stale entries**: If a worktree directory was deleted externally, `git worktree list --porcelain` marks it `prunable`. Run `git worktree prune` to clean up Git's admin metadata.

## 4. Finishing & Cleanup Recipes

### Option A: Push & Open Pull Request

```bash
git -C "$WORKTREE_PATH" push -u origin "$BRANCH"
# If the user asked to open a PR:
(cd "$WORKTREE_PATH" && gh pr create --base "$BASE_BRANCH" --fill)
```

After pushing/opening the PR:
- Keep the worktree if the user may request review fixes, OR remove it if they confirm they are done with it locally.

### Option B: Merge Locally into Base Branch

Only merge locally when requested by the user:

```bash
# 1. Ensure primary checkout is clean and on $BASE_BRANCH
test -z "$(git -C "$REPO_ROOT" status --porcelain)"
test "$(git -C "$REPO_ROOT" branch --show-current)" = "$BASE_BRANCH"

# 2. Merge the worktree branch cleanly
git -C "$REPO_ROOT" merge "$BRANCH"

# 3. Verify and clean up
git -C "$REPO_ROOT" worktree remove "$WORKTREE_PATH"
git -C "$REPO_ROOT" worktree prune
git -C "$REPO_ROOT" branch -d "$BRANCH"
```

If the primary checkout is dirty or on a different branch, do **not** run `git checkout` or `git stash` on it — tell the user and ask how they want to integrate (e.g., push a PR instead, or wait until they commit/clean their primary checkout).

### Option C: Safe Worktree Removal & Tidying

Before removing any worktree, verify it is safe:

```bash
# Check for uncommitted or untracked changes
git -C "$WORKTREE_PATH" status --porcelain

# Check whether all commits on $BRANCH are already merged into $BASE_BRANCH (exit 0 = merged)
git -C "$REPO_ROOT" merge-base --is-ancestor "$BRANCH" "$BASE_BRANCH"
```

- If clean and merged (or pushed and user confirmed removal):
  ```bash
  git -C "$REPO_ROOT" worktree remove "$WORKTREE_PATH"
  git -C "$REPO_ROOT" worktree prune
  # Only delete the branch if merged (or user confirmed):
  git -C "$REPO_ROOT" branch -d "$BRANCH"
  ```
- If dirty or unmerged: **STOP and ask the user** before using `--force` (`git worktree remove --force`) or force-deleting the branch (`git branch -D`).
- Clean up empty intermediate directories created by slash-separated branch names (e.g. `.worktrees/feat/`):
  ```bash
  rmdir "$(dirname "$WORKTREE_PATH")" 2>/dev/null || true
  ```
  (Never run `rm -rf` on `.worktrees/` because sibling worktrees may live there!)
