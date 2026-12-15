#!/bin/bash
# Tests for mac-agent-check and make-pppc-profile. macOS only (sqlite3,
# plutil, codesign and PlistBuddy ship with macOS).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "ok - $*"; }

# Fixture databases with the columns the checker reads. Made-up apps.
mkdb() {
  sqlite3 "$1" <<'SQL'
CREATE TABLE access (service TEXT, client TEXT, client_type INTEGER, auth_value INTEGER, auth_reason INTEGER, last_modified INTEGER);
SQL
}
mkdb "$TMP/system.db"
sqlite3 "$TMP/system.db" <<'SQL'
INSERT INTO access VALUES ('kTCCServiceScreenCapture','com.openai.example',0,2,3,1765700000);
INSERT INTO access VALUES ('kTCCServiceAccessibility','com.openai.example',0,2,3,1765700100);
INSERT INTO access VALUES ('kTCCServiceAccessibility','com.example.editor',0,0,3,1765600000);
INSERT INTO access VALUES ('kTCCServiceScreenCapture','/usr/local/bin/recorder',1,2,3,0);
INSERT INTO access VALUES ('kTCCServiceCamera','com.example.video',0,2,3,1765600000);
SQL
mkdb "$TMP/user.db"
sqlite3 "$TMP/user.db" "INSERT INTO access VALUES ('kTCCServiceMicrophone','com.openai.example',0,2,3,1765700200);"
chmod 444 "$TMP/system.db" "$TMP/user.db"
SUM_BEFORE=$(shasum "$TMP/system.db" "$TMP/user.db")

out=$(bin/mac-agent-check --system-db "$TMP/system.db" --user-db "$TMP/user.db" --mdm-overrides "$TMP/none.plist")
echo "$out"
[[ $(grep -c "watched" <<<"$out") == 3 ]] || fail "expected 3 watched rows"
grep -q "Accessibility .*denied .*com.example.editor" <<<"$out" || fail "denied entry missing"
grep -q "/usr/local/bin/recorder" <<<"$out" || fail "path client missing"
grep -q "Camera\|kTCCServiceCamera" <<<"$out" && fail "camera is not an agent permission and must not be listed"
grep -q "No MDM privacy overrides file" <<<"$out" || fail "MDM note missing"
ok "table output"

json=$(bin/mac-agent-check --json --watch com.example --system-db "$TMP/system.db" --user-db "$TMP/user.db" --mdm-overrides "$TMP/none.plist")
while IFS= read -r line; do plutil -convert json -o /dev/null - <<<"$line" 2>/dev/null || python3 -c 'import json,sys; json.loads(sys.argv[1])' "$line" || fail "bad JSON: $line"; done <<<"$json"
[[ $(grep -c '"watched":true' <<<"$json") == 1 ]] || fail "--watch com.example should match one row"
grep -q '"client_type":"path"' <<<"$json" || fail "path client_type"
ok "json output and --watch"

[[ $(shasum "$TMP/system.db" "$TMP/user.db") == "$SUM_BEFORE" ]] || fail "databases changed"
ok "read-only: databases unchanged"

set +e
bin/mac-agent-check --system-db "$TMP/missing.db" --user-db "$TMP/missing2.db" --mdm-overrides "$TMP/none.plist" >/dev/null
st=$?
set -e
[[ $st == 3 ]] || fail "nothing readable should exit 3, got $st"
ok "exit 3 when nothing can be read"

for mode in block pilot; do
  bin/make-pppc-profile --app /System/Applications/Calculator.app --mode "$mode" --org "Test & Co" > "$TMP/$mode.mobileconfig"
  plutil -lint "$TMP/$mode.mobileconfig" >/dev/null || fail "$mode profile is not a valid plist"
  id=$(plutil -extract PayloadContent.0.Services.ScreenCapture.0.Identifier raw "$TMP/$mode.mobileconfig")
  [[ $id == com.apple.calculator ]] || fail "$mode identifier: $id"
  req=$(plutil -extract PayloadContent.0.Services.ScreenCapture.0.CodeRequirement raw "$TMP/$mode.mobileconfig")
  [[ $req == *'identifier "com.apple.calculator"'* ]] || fail "$mode code requirement: $req"
done
[[ $(plutil -extract PayloadContent.0.Services.Accessibility.0.Allowed raw "$TMP/block.mobileconfig") == false ]] || fail "block must deny Accessibility"
[[ $(plutil -extract PayloadContent.0.Services.ScreenCapture.0.Authorization raw "$TMP/pilot.mobileconfig") == AllowStandardUserToSetSystemService ]] || fail "pilot screen capture"
plutil -extract PayloadContent.0.Services.Accessibility "$TMP/pilot.mobileconfig" >/dev/null 2>&1 && fail "pilot must leave Accessibility to the normal approval"
ok "profiles for block and pilot"

bin/make-pppc-profile --app /nonexistent.app --mode block >/dev/null 2>&1 && fail "missing app must fail"
bin/make-pppc-profile --app /System/Applications/Calculator.app --mode allow >/dev/null 2>&1 && fail "unknown mode must fail"
ok "argument checks"

plutil -lint examples/pppc-bloquear-ejemplo.mobileconfig >/dev/null || fail "example profile"
ok "example profile is a valid plist"
echo "all tests passed"
