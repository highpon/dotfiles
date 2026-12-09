#!/bin/sh
# Sync packaged Google Workspace CLI (gwscli) agent skills into Antigravity
# (~/.agents/skills) and OpenCode (~/.config/opencode/skills) whenever the
# binary version changes or any packaged skill directory is missing.
set -eu

gwscli="$HOME/.local/bin/gwscli"
if [ ! -x "$gwscli" ]; then
  exit 0
fi

if [ "$(uname -s)" = "Darwin" ]; then
  xattr -d com.apple.quarantine "$gwscli" 2>/dev/null || true
fi

current_version=$("$gwscli" version)
if [ -z "$current_version" ]; then
  echo "sync-gwscli-skills: failed to read gwscli version" >&2
  exit 1
fi

skills_output=$("$gwscli" skills list)
skills=$(printf '%s\n' "$skills_output" | awk 'NF == 1 && $1 !~ /\// { print $1 }')
if [ -z "$skills" ]; then
  skills="gwscli"
fi

set -- "$HOME/.agents/skills" "$HOME/.config/opencode/skills"

stamp_dir="$HOME/.gwscli"
stamp_file="$stamp_dir/.skills-version"
recorded_version=""
if [ -f "$stamp_file" ]; then
  recorded_version=$(cat "$stamp_file")
fi

needs_sync=0
if [ "$recorded_version" != "$current_version" ]; then
  needs_sync=1
else
  for dir in "$@"; do
    while IFS= read -r skill; do
      [ -n "$skill" ] || continue
      if [ ! -d "$dir/$skill" ]; then
        needs_sync=1
        break
      fi
    done <<EOF
$skills
EOF
    if [ "$needs_sync" -eq 1 ]; then
      break
    fi
  done
fi

if [ "$needs_sync" -eq 0 ]; then
  exit 0
fi

for dir in "$@"; do
  mkdir -p "$dir"
  "$gwscli" skills install --dir "$dir" --overwrite
done

mkdir -p "$stamp_dir"
tmp_stamp=$(mktemp "$stamp_dir/.skills-version.XXXXXX")
trap 'rm -f "${tmp_stamp:-}"' EXIT
printf '%s\n' "$current_version" > "$tmp_stamp"
mv "$tmp_stamp" "$stamp_file"
trap - EXIT
