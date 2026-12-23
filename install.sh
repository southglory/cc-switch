#!/usr/bin/env bash
# Install cc-switch for bash/zsh (Linux/macOS). No sudo.
# Works locally (git clone) or piped from a release tag:
#   curl -fsSL https://raw.githubusercontent.com/southglory/cc-switch/v0.3.1/install.sh | bash
# Piped runs download cc-switch.sh from the SAME tag and refuse to install it
# unless its SHA-256 matches the hash pinned below (a moved tag or a tampered
# mirror stops the install instead of sourcing unknown code into your shell).
set -euo pipefail
VERSION="0.3.1"
CC_SWITCH_SHA256="1f30e3fab1f56a926a8ab87316e336352124149d4c0808a5da851602894dbddb"
RAW="${CC_SWITCH_RAW:-https://raw.githubusercontent.com/southglory/cc-switch/v$VERSION}"
SRC="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
DEST="${CC_SWITCH_HOME:-$HOME/.cc-switch}"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  else echo "✘ need sha256sum or shasum to verify the download" >&2; return 1; fi
}

mkdir -p "$DEST"
if [ -n "$SRC" ] && [ -f "$SRC/cc-switch.sh" ]; then
  cp "$SRC/cc-switch.sh" "$DEST/cc-switch.sh"          # local clone — you already have the source
else
  tmp="$(mktemp "${TMPDIR:-/tmp}/cc-switch.XXXXXX")"
  trap 'rm -f "$tmp"' EXIT
  curl -fsSL "$RAW/cc-switch.sh" -o "$tmp"             # piped (no local copy)
  got="$(sha256_of "$tmp")"
  if [ "$got" != "$CC_SWITCH_SHA256" ]; then
    echo "✘ cc-switch.sh checksum mismatch — nothing installed" >&2
    echo "  expected $CC_SWITCH_SHA256" >&2
    echo "  got      $got" >&2
    exit 1
  fi
  mv "$tmp" "$DEST/cc-switch.sh"
  trap - EXIT
fi
echo "✔ Installed v$VERSION → $DEST/cc-switch.sh"

# Install marker so other tools (e.g. the Claude Multi-Account Status Bar
# extension) can tell cc-switch is actually installed.
printf '{"tool":"cc-switch","version":"%s","platform":"posix"}\n' "$VERSION" > "$DEST/installed.json"

LINE="source \"$DEST/cc-switch.sh\""
MARK="# cc-switch: multi-account Claude Code"
for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [ -e "$rc" ] || continue
  if grep -qF "$DEST/cc-switch.sh" "$rc"; then
    echo "• already wired in $rc"
  else
    printf '\n%s\n%s\n' "$MARK" "$LINE" >> "$rc"
    echo "✔ Added source line to $rc"
  fi
done

# seed/migrate the registry now
( CC_SWITCH_HOME="$DEST"; . "$DEST/cc-switch.sh"; cc-switch list ) || true
echo "Open a NEW terminal, then:  cc-switch list   ·   ccp   ·   ccw"
