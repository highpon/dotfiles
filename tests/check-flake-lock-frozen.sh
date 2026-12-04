#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_NIX_CONFIG='experimental-features = nix-command flakes
use-xdg-base-directories = false'
export NIX_CONFIG="${NIX_CONFIG:-$DEFAULT_NIX_CONFIG}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

REPO="$TMP_DIR/repo"
mkdir -p "$REPO"
git -C "$ROOT" archive HEAD | tar -x -C "$REPO"
mkdir -p "$REPO/nix"
cp -a "$ROOT/nix/." "$REPO/nix/"

git -C "$REPO" init -q
git -C "$REPO" config user.name "Lock freeze test"
git -C "$REPO" config user.email "lock-freeze-test@example.invalid"
git -C "$REPO" add -A
git -C "$REPO" commit -qm "baseline flake"

run_flake_check() {
  (
    cd "$REPO"
    NIX_REMOTE=daemon nix flake check --no-update-lock-file ./nix
  )
}

if ! output="$(run_flake_check 2>&1)"; then
  printf '%s\n' "$output" >&2
  echo "unchanged flake failed with its committed lock" >&2
  exit 1
fi

flake="$REPO/nix/flake.nix"
if [[ "$(grep -Fc 'github:NixOS/nixpkgs/nixpkgs-unstable' "$flake")" -ne 1 ]]; then
  echo "expected exactly one nixpkgs-unstable input URL in nix/flake.nix" >&2
  exit 1
fi

sed 's|github:NixOS/nixpkgs/nixpkgs-unstable|github:NixOS/nixpkgs/nixos-unstable|' \
  "$flake" > "$flake.tmp"
mv "$flake.tmp" "$flake"
git -C "$REPO" add nix/flake.nix
git -C "$REPO" commit -qm "change nixpkgs ref without updating lock"

if output="$(run_flake_check 2>&1)"; then
  echo "flake check unexpectedly accepted an input change with a frozen lock" >&2
  exit 1
fi

if ! grep -Eiq 'lock file|locked.*(mismatch|input)|--no-update-lock-file' <<<"$output" ||
   ! grep -Eiq 'update|out of date|mismatch|locked' <<<"$output"; then
  printf '%s\n' "$output" >&2
  echo "flake check failed, but not because the frozen lock rejected the changed input" >&2
  exit 1
fi

echo "Frozen flake lock rejects changed input as expected."
