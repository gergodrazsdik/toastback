#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Keep the developer's own installation across the packaging tests (`just winget-test`, `winget-test-release`,
# `scoop-test`), which uninstall toastback and with it the install record (install.json). Run from the repository
# root; the recipes wrap it.
#
#   scripts/keep-install.sh save           # copy the install record to target/, if there is one
#   scripts/keep-install.sh restore EXE    # put it back and install EXE as before; without one, as `just install`
#
# An install without --wsl and without a calling distro takes its choices from the record: the shims (each distro
# with its user, or none), the agent skill and the notify-send wrapper, as an upgrade does.
set -euo pipefail

saved=target/saved-install.json

die() {
  echo "keep-install: $*" >&2
  exit 1
}

# A Windows environment variable, as a WSL path (as in winget.sh).
win_env_dir() {
  local cdrive value
  cdrive=$(wslpath -u "C:\\")
  value=$(cd "$cdrive" && cmd.exe /d /u /v:on /c "echo(!$1!" </dev/null 2>/dev/null |
    iconv -f UTF-16LE -t UTF-8 | tr -d '\r\n') || value=
  [ -n "$value" ] || die "could not read %$1%"
  wslpath -u "$value"
}

record() {
  local dir
  dir=$(win_env_dir LOCALAPPDATA)
  printf '%s/toastback/install.json' "$dir"
}

save() {
  local rec
  rec=$(record)
  mkdir -p "$(dirname "$saved")"
  if [ -f "$rec" ]; then
    cp "$rec" "$saved"
    echo "--- saved the install record; the test's uninstall removes it, and it's restored afterwards"
  elif [ -f "$saved" ]; then
    echo "--- not installed now: keeping the install record saved by an earlier test that didn't finish"
  else
    echo "--- no install record to save: afterwards, toastback is installed as \`just install\` does"
  fi
}

restore() {
  local exe=$1 rec
  [ -x "$exe" ] || die "$exe not found (run \`just build\`)"
  if [ ! -f "$saved" ]; then
    echo "--- reinstalling for this distro"
    "$exe" install --wsl "$WSL_DISTRO_NAME" --distro "$WSL_DISTRO_NAME" --user "$(id -un)" --add-to-path
    return
  fi
  rec=$(record)
  mkdir -p "$(dirname "$rec")"
  cp "$saved" "$rec"
  # only re-add the PATH entry if the earlier install had added it
  local flags=()
  if grep -Eq '"path_added"[[:space:]]*:[[:space:]]*true' "$saved"; then
    flags=(--add-to-path)
  fi
  echo "--- reinstalling as before the test"
  "$exe" install "${flags[@]}"
  rm -f "$saved"
}

case "${1:-}" in
  save) save ;;
  restore)
    [ $# -eq 2 ] || die "usage: $0 restore EXE"
    restore "$2"
    ;;
  *) die "usage: $0 save | restore EXE" ;;
esac
