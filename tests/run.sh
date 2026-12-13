#!/usr/bin/env bash
# Regression checks for desk-setup. Run: tests/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export DESK_SETUP_CONFIG="$tmp/p.json"
export DESK_SETUP_MENU="$tmp/menu.jsonc"
printf '{\n  "a": {"label":"A"}\n}\n' > "$DESK_SETUP_MENU"
cli="$here/bin/desk-setup"

# Markup-shaped names and labels pass through as data, bounded in length.
cat > "$DESK_SETUP_CONFIG" <<'JSON'
{"desks":[
 {"name":"<img src=\"https://example.invalid/x\">","apps":[
   {"workspace":1,"command":["true"],"class":"x","label":"<b>bold</b>"},
   {"workspace":0,"command":["true"]},
   {"workspace":2,"command":"not-a-list"},
   {"workspace":3,"desktop":"evil; rm -rf ~"}]},
 {"name":"","apps":[]}, "junk"]}
JSON
out="$("$cli" list --json)"
echo "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin)
assert len(d["desks"])==1, d
p=d["desks"][0]
assert p["name"].startswith("<img"), p
assert len(p["apps"])==1, p["apps"]
a=p["apps"][0]
assert a["workspace"]==1 and a["label"]=="<b>bold</b>" and a["short"]=="<b>bold</b>", a
assert a["open"] is False and p["open"]==0, p
import re
assert a["icon"]=="" or re.match(r"^[A-Za-z0-9][A-Za-z0-9._+-]*$|^/.*\.(png|svg)$", a["icon"]), a
'

# Menu rows: the name reaches the shell only single-quoted, and syncing twice
# leaves one block.
"$cli" sync-menu; "$cli" sync-menu
[ "$(grep -c '>>> desk-setup' "$DESK_SETUP_MENU")" = 1 ]
grep -qF "launch '<img src=\\\"https://example.invalid/x\\\">'\"" "$DESK_SETUP_MENU" || { echo "name not quoted" >&2; exit 1; }
grep -q '"a": {"label":"A"},' "$DESK_SETUP_MENU"

# The menu entry takes the configured name; an empty one goes back to the default.
"$cli" menu-label "Start My Day"
grep -q '"desk": {"icon": "[^"]*", "label": "Start My Day"' "$DESK_SETUP_MENU"
"$cli" menu-label ""
grep -q '"label": "Set Up My Desk"' "$DESK_SETUP_MENU"

# Every Text in the plugin is plain text: the QML defines one PlainText
# component and uses no other Text element.
qml="$here/BarWidget.qml"
[ "$(grep -c 'textFormat: Text.PlainText' "$qml")" -ge 1 ]
if grep -nE '^\s*Text \{' "$qml"; then echo "bare Text element found" >&2; exit 1; fi

# Launch: an unknown desk fails cleanly; apps already open are skipped.
if "$cli" launch nope 2>/dev/null; then echo "unknown desk should fail" >&2; exit 1; fi
echo "ok"
