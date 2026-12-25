#!/usr/bin/env bash
# Installs Emu198x machines on a GitHub Actions runner and stages the ROMs
# they need. action.yml calls `install`, then `roms`.
#
# Inputs arrive as INPUT_MACHINES, INPUT_VERSION, INPUT_SHA256,
# INPUT_ROMS_DIR, INPUT_ROMS, INPUT_REQUIRE_KNOWN_ROMS and GH_TOKEN.
set -euo pipefail

REPO=emu198x/emu198x
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The last release with Intel Mac archives.
LAST_INTEL_MAC=0.71.0
KNOWN_ROMS=${KNOWN_ROMS:-$HERE/known-roms.tsv}

fail() {
  echo "::error title=setup-emu198x::$*" >&2
  exit 1
}

# The release archive's target triple for this runner.
target() {
  case "${RUNNER_OS}/${RUNNER_ARCH}" in
    Linux/X64) echo x86_64-unknown-linux-gnu ;;
    Linux/ARM64) echo aarch64-unknown-linux-gnu ;;
    macOS/ARM64) echo aarch64-apple-darwin ;;
    macOS/X64) echo x86_64-apple-darwin ;;
    Windows/X64) echo x86_64-pc-windows-msvc ;;
    *) fail "no Emu198x release is built for ${RUNNER_OS} ${RUNNER_ARCH}" ;;
  esac
}

# Read from standard input: given a Windows path, sha256sum escapes its
# backslashes and marks the line by putting one in front of the digest.
sha256_of() {
  if command -v sha256sum > /dev/null; then
    sha256sum < "$1" | cut -d' ' -f1
  else
    shasum -a 256 < "$1" | cut -d' ' -f1
  fi
}

fetch() {
  curl --fail --silent --show-error --location \
    --retry 3 --retry-delay 2 --max-time 120 "$1" -o "$2"
}

# `latest`, `0.53.3` and `v0.53.3` all name a release.
release_tag() {
  local version=$1
  if [ "$version" = latest ]; then
    version="$(gh api "repos/$REPO/releases/latest" --jq .tag_name)"
    [ -n "$version" ] || fail "could not find the latest release in $REPO"
    echo "$version"
    return
  fi
  echo "v${version#v}"
}

# The digest the caller gave for one machine: a `machine=digest` line.
caller_digest() {
  local machine=$1 line
  while IFS= read -r line; do
    line="${line//[[:space:]]/}"
    [ "${line%%=*}" = "$machine" ] && echo "${line#*=}" && return
  done <<< "${INPUT_SHA256:-}"
  return 0
}

install_machine() {
  local machine=$1 tag=$2 dir=$3 triple tool archive base expected actual binary
  [[ "$machine" =~ ^[a-z0-9-]+$ ]] || fail "\`$machine\` is not a machine name"
  triple="$(target)"
  tool="emu198x-$machine"
  archive="$tool-$triple.tar.gz"
  [ "$RUNNER_OS" = Windows ] && archive="$tool-$triple.zip"
  base="https://github.com/$REPO/releases/download/$tag"
  mkdir -p "$dir/download/$machine" "$dir/bin"
  if ! fetch "$base/$archive" "$dir/download/$archive"; then
    [ "$triple" = x86_64-apple-darwin ] \
      && fail "could not download $archive from release $tag. The last release for Intel Macs is $LAST_INTEL_MAC: set \`version\` to that or an older one, or use an Apple silicon runner"
    fail "release $tag has no $archive; is \`$machine\` a machine it ships?"
  fi

  # The caller's digest pins the exact bytes. Without one, the archive must
  # at least match the digest the release itself publishes.
  expected="$(caller_digest "$machine")"
  if [ -z "$expected" ]; then
    fetch "$base/$archive.sha256" "$dir/download/$archive.sha256" \
      || fail "release $tag publishes no checksum for $archive; pass \`sha256\`"
    expected="$(cut -d' ' -f1 "$dir/download/$archive.sha256")"
  fi
  expected="$(echo "$expected" | tr 'A-F' 'a-f')"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || fail "\`$expected\` is not a SHA-256 digest"
  actual="$(sha256_of "$dir/download/$archive")"
  [ "$actual" = "$expected" ] \
    || fail "$archive from $tag has SHA-256 $actual, not the expected $expected"

  case "$archive" in
    # Windows' own tar reads ZIP archives; its runners no longer have unzip,
    # and the tar Git Bash finds first cannot.
    *.zip) "${SYSTEMROOT:?}/System32/tar.exe" -xf "$dir/download/$archive" -C "$dir/download/$machine" ;;
    *) tar -xzf "$dir/download/$archive" -C "$dir/download/$machine" ;;
  esac
  binary="$(find "$dir/download/$machine" -type f \( -name "$tool" -o -name "$tool.exe" \) | head -n 1)"
  [ -n "$binary" ] || fail "$archive does not contain $tool"
  cp "$binary" "$dir/bin/"
  chmod +x "$dir/bin/"*
  "$dir/bin/$tool" --help > /dev/null \
    || fail "$tool was installed but does not run on this runner"
  echo "Installed $tool ($tag, SHA-256 $actual)."
}

install() {
  local tag dir machine count=0
  tag="$(release_tag "${INPUT_VERSION:-latest}")"
  dir="$RUNNER_TEMP/emu198x-$tag"
  for machine in ${INPUT_MACHINES:-}; do
    install_machine "$machine" "$tag" "$dir"
    count=$((count + 1))
  done
  [ "$count" -gt 0 ] || fail "\`machines\` is empty; name at least one, such as \`spectrum\`"
  rm -rf "$dir/download"
  echo "$dir/bin" >> "$GITHUB_PATH"
  {
    echo "version=$tag"
    echo "path=$dir/bin"
  } >> "$GITHUB_OUTPUT"
}

# Where the emulators look for ROMs: .emu198x/roms in the home folder.
rom_store() {
  local home=${HOME:-}
  if [ "$RUNNER_OS" = Windows ] && [ -n "${USERPROFILE:-}" ]; then
    home="$(cygpath -u "$USERPROFILE")"
  fi
  [ -n "$home" ] || fail "cannot find the home folder to stage ROMs in"
  echo "$home/.emu198x/roms"
}

# Says whether each staged file the action can recognise is the official
# image. A file it has no record of is left alone: it cannot be judged.
check_roms() {
  local store=$1 strict=${INPUT_REQUIRE_KNOWN_ROMS:-false} digest path what actual bad=0
  while IFS=$'\t' read -r digest path what; do
    case "$digest" in '' | '#'*) continue ;; esac
    [ -f "$store/$path" ] || continue
    actual="$(sha256_of "$store/$path")"
    if [ "$actual" = "$digest" ]; then
      echo "$path is the official $what."
    elif [ "$strict" = true ]; then
      echo "::error title=setup-emu198x::$path is not the official $what (SHA-256 $actual)" >&2
      bad=1
    else
      echo "::warning title=setup-emu198x::$path is not the official $what (SHA-256 $actual). Results may differ from the real machine."
    fi
  done < "$KNOWN_ROMS"
  [ "$bad" -eq 0 ] || exit 1
}

roms() {
  local store line path data staged=0
  store="$(rom_store)"
  if [ -n "${INPUT_ROMS_DIR:-}" ]; then
    [ -d "$INPUT_ROMS_DIR" ] || fail "\`roms-dir\` is not a folder: $INPUT_ROMS_DIR"
    mkdir -p "$store"
    cp -R "$INPUT_ROMS_DIR"/. "$store"/
    staged=1
  fi
  # `path=base64` lines, for a ROM small enough to keep in a secret.
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    [ -n "$line" ] || continue
    path="${line%%=*}"
    data="${line#*=}"
    [ "$path" != "$line" ] || fail "a \`roms\` line must be \`path=base64\`"
    case "$path" in
      /* | *..* | *\\*) fail "a \`roms\` path must sit inside the ROM folder: $path" ;;
    esac
    # An unset secret arrives empty, as it does on a pull request from a
    # fork. Skip it, so jobs can decide for themselves whether to run.
    if [ -z "${data//[[:space:]]/}" ]; then
      echo "::notice title=setup-emu198x::no data for $path; not staged"
      continue
    fi
    mkdir -p "$store/$(dirname "$path")"
    printf '%s' "$data" | tr -d '[:space:]' | base64 --decode > "$store/$path" \
      || fail "the data for $path is not base64"
    staged=1
  done <<< "${INPUT_ROMS:-}"
  echo "roms=$store" >> "$GITHUB_OUTPUT"
  if [ "$staged" -eq 1 ]; then
    check_roms "$store"
  fi
}

case "${1:-}" in
  install) install ;;
  roms) roms ;;
  *) fail "usage: setup.sh install|roms" ;;
esac
