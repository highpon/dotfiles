#!/bin/sh
set -eu

source_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/mise-migration-safety.XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT HUP INT TERM

failures=0

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  failures=$((failures + 1))
}

# Execute the real rendered installer against a harmless mise command stub.
mkdir -p "$tmp_dir/bin" "$tmp_dir/home"
cat > "$tmp_dir/bin/mise" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$MISE_LOG"
STUB
chmod +x "$tmp_dir/bin/mise"

chezmoi execute-template --source "$source_dir" \
  < "$source_dir/run_onchange_install-tools.sh.tmpl" \
  > "$tmp_dir/install-tools.sh"

if ! HOME="$tmp_dir/home" \
  PATH="$tmp_dir/bin:/usr/bin:/bin" \
  MISE_LOG="$tmp_dir/mise.log" \
  sh "$tmp_dir/install-tools.sh"; then
  fail "rendered mise installer exited unsuccessfully"
fi

if [ ! -f "$tmp_dir/mise.log" ] ||
  ! grep -Fxq 'install --yes' "$tmp_dir/mise.log"; then
  fail "rendered installer did not invoke mise install --yes"
fi
if [ -f "$tmp_dir/mise.log" ] && grep -Eq '^prune([[:space:]]|$)' "$tmp_dir/mise.log"; then
  fail "rendered installer automatically pruned mise tools"
fi

# Test the architecture filter using a trusted temporary global mise config
# and isolated cache/data directories.
if ! command -v mise >/dev/null 2>&1; then
  fail "mise is required for architecture-filter checks"
else
  mkdir -p "$tmp_dir/mise-home" "$tmp_dir/mise-config" \
    "$tmp_dir/mise-system-config" "$tmp_dir/mise-data" "$tmp_dir/mise-cache" \
    "$tmp_dir/mise-state"
  cp "$source_dir/private_dot_config/mise/config.toml" \
    "$tmp_dir/mise-config/config.toml"

  run_mise() {
    (
      cd "$tmp_dir"
      export HOME="$tmp_dir/mise-home"
      export MISE_CONFIG_DIR="$tmp_dir/mise-config"
      export MISE_GLOBAL_CONFIG_FILE="$tmp_dir/mise-config/config.toml"
      export MISE_SYSTEM_CONFIG_DIR="$tmp_dir/mise-system-config"
      export MISE_DATA_DIR="$tmp_dir/mise-data"
      export MISE_CACHE_DIR="$tmp_dir/mise-cache"
      export MISE_STATE_DIR="$tmp_dir/mise-state"
      export MISE_INSTALLS_DIR="$tmp_dir/mise-data/installs"
      export MISE_DOWNLOADS_DIR="$tmp_dir/mise-data/downloads"
      "$@"
    )
  }

  run_mise mise trust --yes "$tmp_dir/mise-config/config.toml"

  current_tools=$(run_mise mise ls --current --global --json)
  machine_arch=$(uname -m)
  case "$(uname -s)/$machine_arch" in
    Linux/x86_64|Linux/amd64)
      if ! printf '%s\n' "$current_tools" | grep -q 'npiperelay'; then
        fail "npiperelay was not active for Linux x64"
      fi
      ;;
    *)
      if printf '%s\n' "$current_tools" | grep -q 'npiperelay'; then
        fail "npiperelay remained active on $(uname -s)/$machine_arch"
      fi
      ;;
  esac
fi

# The Tailscale run-on-change script should depend on its own pinned entry.
os=$(chezmoi execute-template --source "$source_dir" '{{ .chezmoi.os }}')
if [ "$os" = "linux" ]; then
  make_tailscale_source() {
    dest=$1
    mkdir -p "$dest/private_dot_config/mise"
    cp "$source_dir/private_dot_config/mise/config.toml" \
      "$dest/private_dot_config/mise/config.toml"
    cp "$source_dir/run_onchange_after_enable-tailscale.sh.tmpl" "$dest/"
  }

  render_tailscale() {
    chezmoi execute-template --source "$1" \
      < "$1/run_onchange_after_enable-tailscale.sh.tmpl"
  }

  make_tailscale_source "$tmp_dir/tailscale-base"
  base_script=$(render_tailscale "$tmp_dir/tailscale-base")

  make_tailscale_source "$tmp_dir/tailscale-unrelated"
  printf '\n# unrelated migration-test setting\n' \
    >> "$tmp_dir/tailscale-unrelated/private_dot_config/mise/config.toml"
  unrelated_script=$(render_tailscale "$tmp_dir/tailscale-unrelated")
  if [ "$base_script" != "$unrelated_script" ]; then
    fail "unrelated mise config change altered the rendered Tailscale script"
  fi

  make_tailscale_source "$tmp_dir/tailscale-version"
  sed -E \
    's/^("aqua:tailscale\/tailscale" = ")[^"]+(")$/\1migration-test\2/' \
    "$tmp_dir/tailscale-version/private_dot_config/mise/config.toml" \
    > "$tmp_dir/tailscale-version/config.tmp"
  mv "$tmp_dir/tailscale-version/config.tmp" \
    "$tmp_dir/tailscale-version/private_dot_config/mise/config.toml"
  changed_script=$(render_tailscale "$tmp_dir/tailscale-version")
  if [ "$base_script" = "$changed_script" ]; then
    fail "Tailscale version change did not alter the rendered service script"
  fi
fi

if [ "$failures" -ne 0 ]; then
  printf '%s mise migration-safety assertion(s) failed\n' "$failures" >&2
  exit 1
fi

printf 'Mise migration-safety checks passed\n'
