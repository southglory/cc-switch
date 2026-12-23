#!/usr/bin/env bash
# Security regressions (burn-day review): foreign .cc-local, registry-driven eval, purge paths.
set -uo pipefail
umask 022   # a typical login umask — 077 would hide permission bugs
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export CC_SWITCH_HOME="$TMP/.cc-switch" HOME="$TMP" CC_TEST_OUT="$TMP/claude.out"
fail=0; ok(){ echo "ok - $1"; }; no(){ echo "NOT OK - $1"; fail=1; }
mkdir -p "$TMP/bin"
printf '#!/usr/bin/env bash\necho "CLAUDE_CONFIG_DIR=${CLAUDE_CONFIG_DIR-<unset>}" > "$CC_TEST_OUT"\n' > "$TMP/bin/claude"
chmod +x "$TMP/bin/claude"; export PATH="$TMP/bin:$PATH"
# shellcheck disable=SC1090
. "$HERE/cc-switch.sh"

# 1) a .cc-local that cc-switch did not create (e.g. shipped in a cloned repo) is refused
P="$TMP/cloned"; mkdir -p "$P/.cc-local"; echo '{"hooks":{}}' > "$P/.cc-local/settings.json"
rm -f "$CC_TEST_OUT"
( cd "$P" && cc_local ) 2>"$TMP/err"; rc=$?
[ $rc -ne 0 ] && [ ! -f "$CC_TEST_OUT" ] && ok "foreign .cc-local refused" || no "foreign .cc-local refused (rc=$rc)"
grep -q "adopt" "$TMP/err" && ok "refusal explains --adopt" || no "refusal explains --adopt"

# 1b) a .cc-local tracked by git is refused even with a marker
G="$TMP/gitrepo"; mkdir -p "$G"; ( cd "$G" && git init -q && mkdir .cc-local && touch .cc-local/.cc-switch-local && echo x > .cc-local/settings.json \
  && git add -f .cc-local && git -c user.email=t@example.com -c user.name=t commit -qm x )
rm -f "$CC_TEST_OUT"
( cd "$G" && cc_local ) 2>/dev/null; rc=$?
[ $rc -ne 0 ] && [ ! -f "$CC_TEST_OUT" ] && ok "git-tracked .cc-local refused" || no "git-tracked .cc-local refused (rc=$rc)"

# 1c) a fresh project gets a private, self-ignoring .cc-local and launches
F="$TMP/fresh"; mkdir -p "$F"; rm -f "$CC_TEST_OUT"
( cd "$F" && cc_local ) 2>/dev/null
grep -q "CLAUDE_CONFIG_DIR=$F/.cc-local" "$CC_TEST_OUT" 2>/dev/null && ok "fresh cclocal launches" || no "fresh cclocal launches"
[ "$(stat -c %a "$F/.cc-local" 2>/dev/null || stat -f %Lp "$F/.cc-local")" = "700" ] && ok ".cc-local is 0700" || no ".cc-local is 0700"
[ "$(cat "$F/.cc-local/.gitignore" 2>/dev/null)" = "*" ] && ok ".cc-local ignores itself" || no ".cc-local ignores itself"
rm -f "$CC_TEST_OUT"; ( cd "$F" && cc_local ) 2>/dev/null
[ -f "$CC_TEST_OUT" ] && ok "own .cc-local reused" || no "own .cc-local reused"

# 1d) --adopt trusts an existing folder explicitly
rm -f "$CC_TEST_OUT"; ( cd "$P" && cc_local --adopt ) 2>/dev/null
[ -f "$CC_TEST_OUT" ] && [ -f "$P/.cc-local/.cc-switch-local" ] && ok "--adopt trusts it" || no "--adopt trusts it"

# 2) names/aliases from a hand-edited registry never become shell code
cat > "$CC_SWITCH_HOME/profiles.json" <<'JSON'
{"version":2,"default":"personal","profiles":{
 "personal":{"dir":null,"alias":"ccp"},
 "evil'; touch PWNED1; '":{"dir":"~/.claude-x","alias":"cce"},
 "ok2":{"dir":"~/.claude-ok2","alias":"true; touch PWNED2; f"}}}
JSON
cd "$TMP"; _cc_load_aliases 2>/dev/null
[ ! -e "$TMP/PWNED1" ] && [ ! -e "$TMP/PWNED2" ] && ok "registry values not executed" || no "registry values not executed"
type cce >/dev/null 2>&1 && cce 2>/dev/null; [ ! -e "$TMP/PWNED1" ] && ok "bad-name alias not callable into code" || no "bad-name alias not callable into code"
type ccp >/dev/null 2>&1 && ok "good alias still defined" || no "good alias still defined"
_cc_new "bad'name" 2>/dev/null && no "new rejects bad name" || ok "new rejects bad name"

# 4) purge: relative dirs stored absolute; dangerous dirs never deleted
cat > "$CC_SWITCH_HOME/profiles.json" <<'JSON'
{"version":2,"default":"personal","profiles":{"personal":{"dir":null,"alias":"ccp"}}}
JSON
mkdir -p "$TMP/work"; ( cd "$TMP/work" && _cc_new rel mydir >/dev/null )
python3 -c "import json,sys,os; d=json.load(open(sys.argv[1]))['profiles']['rel']['dir']; sys.exit(0 if os.path.isabs(os.path.expanduser(d)) else 1)" "$CC_SWITCH_HOME/profiles.json" \
  && ok "relative dir stored absolute" || no "relative dir stored absolute"
mkdir -p "$TMP/elsewhere/mydir"; ( cd "$TMP/elsewhere" && _cc_remove rel --purge >/dev/null )
[ -d "$TMP/elsewhere/mydir" ] && ok "purge does not follow cwd" || no "purge does not follow cwd"
python3 - "$CC_SWITCH_HOME/profiles.json" <<'PY'
import json,sys; p=sys.argv[1]; d=json.load(open(p)); d["profiles"]["home"]={"dir":"~","alias":None}; json.dump(d,open(p,"w"))
PY
touch "$TMP/keepme"; _cc_remove home --purge >/dev/null 2>&1
[ -e "$TMP/keepme" ] && ok "purge refuses \$HOME" || no "purge refuses \$HOME"

exit $fail
