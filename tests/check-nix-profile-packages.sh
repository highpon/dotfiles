#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_NIX_CONFIG='experimental-features = nix-command flakes
use-xdg-base-directories = false'
export NIX_CONFIG="${NIX_CONFIG:-$DEFAULT_NIX_CONFIG}"

expected_programs=(
  fzf
  gh
  go
  herdr
  hunk
  jq
  kind
  krew
  nvim
  stack
  tofu
)

deferred_programs=(
  agy
  apm
  bw
  d2
  ghcup
  kubectl
  node
  npiperelay.exe
  orca
  opencode
  pi
  rustup
  sheldon
  tailscale
)

systems=(
  x86_64-linux
  aarch64-linux
  aarch64-darwin
)

contains_program() {
  grep -Fq "\"$1\"" <<<"$programs_json"
}

for system in "${systems[@]}"; do
  profile="sshiraki@$system"
  programs_json="$(
    NIX_REMOTE=daemon nix eval --json --no-update-lock-file --apply \
      'packages: map (pkg: if pkg.meta ? mainProgram then pkg.meta.mainProgram else if pkg ? pname then pkg.pname else pkg.name) packages' \
      "$ROOT/nix#homeConfigurations.\"$profile\".config.home.packages"
  )"

  for program in "${expected_programs[@]}"; do
    if ! contains_program "$program"; then
      printf 'FAIL: %s is missing from Home Manager profile %s\n' \
        "$program" "$profile" >&2
      printf 'Profile programs: %s\n' "$programs_json" >&2
      exit 1
    fi
  done

  for program in "${deferred_programs[@]}"; do
    if contains_program "$program"; then
      printf 'FAIL: deferred program %s is unexpectedly in profile %s\n' \
        "$program" "$profile" >&2
      printf 'Profile programs: %s\n' "$programs_json" >&2
      exit 1
    fi
  done

  printf 'Home Manager package checks passed for %s\n' "$profile"
done
