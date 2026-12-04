#!/bin/sh
set -eu

source_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/chezmoi-target-render.XXXXXX")
test_source="$tmp_dir/source"
test_home="$tmp_dir/home"
failures=0

cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT HUP INT TERM

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  failures=$((failures + 1))
}

contains() {
  case "$1" in
    *"$2"*) return 0 ;;
    *) return 1 ;;
  esac
}

copy_source_file() {
  source_path=$1
  target_path=$2
  mkdir -p "$(dirname "$test_source/$target_path")"
  cp "$source_dir/$source_path" "$test_source/$target_path"
}

mkdir -p "$test_source/nix" \
  "$test_source/private_dot_config/nix" \
  "$test_source/private_dot_config/systemd/user"

copy_source_file ".chezmoiignore" ".chezmoiignore"
printf 'sentinel\n' > "$test_source/nix/sentinel.txt"

if [ -f "$source_dir/dot_zshrc.tmpl" ]; then
  copy_source_file "dot_zshrc.tmpl" "dot_zshrc.tmpl"
  zsh_source="$source_dir/dot_zshrc.tmpl"
else
  copy_source_file "dot_zshrc" "dot_zshrc"
  zsh_source="$source_dir/dot_zshrc"
fi

if [ -f "$source_dir/private_dot_config/nix/nix.conf" ]; then
  copy_source_file "private_dot_config/nix/nix.conf" \
    "private_dot_config/nix/nix.conf"
else
  fail "private_dot_config/nix/nix.conf is missing from source"
  printf 'experimental-features = nix-command flakes\nuse-xdg-base-directories = false\n' \
    > "$test_source/private_dot_config/nix/nix.conf"
fi

if [ -f "$source_dir/run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl" ]; then
  copy_source_file "run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl" \
    "run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl"
fi

: > "$test_source/private_dot_config/systemd/user/bitwarden-ssh-agent-relay.socket"
: > "$test_source/private_dot_config/systemd/user/bitwarden-ssh-agent-relay@.service"

target=$(chezmoi execute-template --source "$source_dir" \
  '{{ .chezmoi.os }}/{{ .chezmoi.arch }}')
os=${target%%/*}
arch=${target#*/}
is_wsl=false
if [ "$os" = "linux" ]; then
  kernel=$(chezmoi execute-template --source "$source_dir" \
    '{{ .chezmoi.kernel.osrelease | lower }}')
  case "$kernel" in
    *microsoft*) is_wsl=true ;;
  esac
fi

rendered_zshrc=$(chezmoi execute-template --source "$test_source" < "$zsh_source")
ignored=$(chezmoi --source "$test_source" --destination "$test_home" ignored)
managed=$(chezmoi --source "$test_source" --destination "$test_home" managed)

if [ "$os" = "linux" ] || { [ "$os" = "darwin" ] && [ "$arch" = "arm64" ]; }; then
  if ! contains "$rendered_zshrc" '$HOME/.nix-profile/bin'; then
    fail "$target zshrc does not prepend the Nix profile"
  fi
  if ! contains "$managed" ".config/nix/nix.conf"; then
    fail "$target does not manage .config/nix/nix.conf"
  fi
  if ! grep -Fxq 'experimental-features = nix-command flakes' \
    "$test_source/private_dot_config/nix/nix.conf"; then
    fail "$target Nix config does not enable flakes and nix-command"
  fi
  if ! grep -Fxq 'use-xdg-base-directories = false' \
    "$test_source/private_dot_config/nix/nix.conf"; then
    fail "$target Nix config does not disable XDG profile mode"
  fi
else
  if contains "$rendered_zshrc" '$HOME/.nix-profile/bin'; then
    fail "$target zshrc unexpectedly adds the Nix profile"
  fi
  if ! contains "$ignored" ".config/nix/nix.conf"; then
    fail "$target does not ignore .config/nix/nix.conf"
  fi
fi

if ! printf '%s\n' "$ignored" | grep -Eq '^nix(/|$)'; then
  fail "$target does not ignore the repository-only nix/ directory"
fi
if printf '%s\n' "$managed" | grep -Eq '^nix(/|$)'; then
  fail "$target exposes repository-only files under $HOME/nix"
fi
if ! printf '%s\n' "$managed" | grep -Eq '(^|/)\.zshrc$'; then
  fail "$target no longer manages .zshrc through chezmoi"
fi

relay_target=".config/systemd/user/bitwarden-ssh-agent-relay.socket"
if [ "$os" = "linux" ] && [ "$is_wsl" = "true" ] && [ "$arch" = "amd64" ]; then
  if ! printf '%s\n' "$managed" | grep -Fq "$relay_target"; then
    fail "x86_64 WSL does not manage the Bitwarden relay socket"
  fi
  if [ -f "$test_source/run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl" ]; then
    relay_script=$(chezmoi execute-template --source "$test_source" \
      < "$test_source/run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl")
    if [ -z "$relay_script" ]; then
      fail "x86_64 WSL relay enable script rendered empty"
    fi
  fi
else
  if ! printf '%s\n' "$ignored" | grep -Fq "$relay_target"; then
    fail "$target does not ignore the Bitwarden relay socket"
  fi
  if [ -f "$test_source/run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl" ]; then
    relay_script=$(chezmoi execute-template --source "$test_source" \
      < "$test_source/run_onchange_after_enable-bitwarden-ssh-agent-relay.sh.tmpl")
    if [ -n "$relay_script" ]; then
      fail "$target unexpectedly renders the WSL relay enable script"
    fi
  fi
fi

chezmoi --source "$test_source" --destination "$test_home" \
  apply --dry-run --verbose --exclude=scripts,externals,encrypted \
  > "$tmp_dir/apply-dry-run.log"
if [ -e "$test_home/.zshrc" ] || [ -e "$test_home/.config/nix/nix.conf" ]; then
  fail "chezmoi dry-run wrote files to the temporary destination"
fi

if [ "$failures" -ne 0 ]; then
  printf '%s target-rendering assertion(s) failed for %s\n' "$failures" "$target" >&2
  exit 1
fi

printf 'Target rendering checks passed for %s\n' "$target"
