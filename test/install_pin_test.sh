#!/usr/bin/env bash
# Piped install verifies the pinned SHA-256 of cc-switch.sh before installing it.
# Runs entirely in a temp HOME with a file:// mirror — no network.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "ok - $1"; pass=$((pass+1)); }
bad() { echo "NOT OK - $1"; fail=$((fail+1)); }

mkdir -p "$T/good" "$T/evil" "$T/h1" "$T/h2"
cp "$ROOT/cc-switch.sh" "$T/good/cc-switch.sh"
{ cat "$ROOT/cc-switch.sh"; echo 'echo pwned > "$HOME/pwned"'; } > "$T/evil/cc-switch.sh"
touch "$T/h1/.bashrc" "$T/h2/.bashrc"

# piped = script read from stdin, so it has no local cc-switch.sh beside it
( cd "$T" && HOME="$T/h1" CC_SWITCH_RAW="file://$T/good" bash < "$ROOT/install.sh" ) > "$T/o1" 2>&1; r=$?
[ $r = 0 ] && cmp -s "$T/h1/.cc-switch/cc-switch.sh" "$ROOT/cc-switch.sh" && ok "matching hash installs" || { bad "matching hash installs"; cat "$T/o1"; }
grep -q '"version":"0.3.1"' "$T/h1/.cc-switch/installed.json" 2>/dev/null && ok "marker records version" || bad "marker records version"

( cd "$T" && HOME="$T/h2" CC_SWITCH_RAW="file://$T/evil" bash < "$ROOT/install.sh" ) > "$T/o2" 2>&1; r=$?
[ $r != 0 ] && ok "tampered download refused (rc $r)" || bad "tampered download refused"
[ ! -e "$T/h2/.cc-switch/cc-switch.sh" ] && ok "nothing installed on mismatch" || bad "nothing installed on mismatch"
! grep -q cc-switch "$T/h2/.bashrc" && ok "rc file untouched on mismatch" || bad "rc file untouched on mismatch"
[ ! -e "$T/h2/pwned" ] && ok "tampered code never ran" || bad "tampered code never ran"
grep -q 'checksum mismatch' "$T/o2" && ok "says why" || bad "says why"

pin=$(sed -n 's/^CC_SWITCH_SHA256="\(.*\)"$/\1/p' "$ROOT/install.sh")
[ "$pin" = "$(sha256sum "$ROOT/cc-switch.sh" | cut -d' ' -f1)" ] && ok "pinned hash matches cc-switch.sh in this tree" || bad "pinned hash matches cc-switch.sh in this tree"

echo "# pass $pass fail $fail"
[ $fail = 0 ]
