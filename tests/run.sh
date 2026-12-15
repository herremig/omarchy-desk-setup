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

# Browser tabs. A fake HOME holds a Chrome session file; fake hyprctl,
# uwsm-app and notify-send stand in for the desktop.
fake="$tmp/home"; bin="$tmp/bin"
mkdir -p "$fake/.config/google-chrome/Profile 2/Sessions" "$bin"
python3 - "$fake/.config/google-chrome/Profile 2/Sessions/Session_1" <<'PY'
import struct, sys
def cmd(cid, payload): return struct.pack("<HB", len(payload) + 1, cid) + payload
def s8(b): return struct.pack("<i", len(b)) + b + b"\0" * (-len(b) % 4)
def s16(t): b = t.encode("utf-16-le"); return struct.pack("<i", len(t)) + b + b"\0" * (-len(b) % 4)
def nav(tab, idx, url, title):
    body = struct.pack("<ii", tab, idx) + s8(url.encode()) + s16(title)
    return cmd(6, struct.pack("<i", len(body)) + body)
ii = lambda *v: struct.pack("<" + "i" * len(v), *v)
out = b"SNSS" + struct.pack("<i", 3)
# Window 1: three tabs (one holds a token, one gets closed), second selected.
for tab, idx in ((10, 0), (11, 1), (12, 2), (13, 3)):
    out += cmd(0, ii(1, tab)) + cmd(2, ii(tab, idx))
out += nav(10, 0, "https://example.com/old", "Old") + nav(10, 1, "https://example.com/", "Example")
out += cmd(7, ii(10, 1))
out += nav(11, 0, "https://github.com/x/y", "Repo")
out += nav(12, 0, "https://example.org/reset-password?token=abc", "Reset")
out += nav(13, 0, "https://closed.example/", "Closed") + cmd(16, ii(13, 0) + b"\0" * 4)
out += cmd(8, ii(1, 1))
# Window 2: a web app window, never a desk's tabs.
out += cmd(0, ii(2, 20)) + cmd(9, ii(2, 2)) + nav(20, 0, "https://app.example/", "Repo")
open(sys.argv[1], "wb").write(out)
PY
cat > "$bin/hyprctl" <<'SH'
#!/bin/sh
case "$1" in
  clients) cat "$FAKE_CLIENTS" ;;
  activeworkspace) echo '{"id": 3}' ;;
  dispatch) echo "$@" >> "$FAKE_LOG" ;;
esac
SH
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$FAKE_LOG.spawn"\n' > "$bin/uwsm-app"
printf '#!/bin/sh\nexit 0\n' > "$bin/notify-send"
chmod +x "$bin"/*
export FAKE_CLIENTS="$tmp/clients.json" FAKE_LOG="$tmp/log"
cat > "$FAKE_CLIENTS" <<'JSON'
[{"address":"0x1","class":"google-chrome","title":"Repo - Google Chrome - Work","pid":1,"workspace":{"id":3},"at":[0,0]},
 {"address":"0x2","class":"chrome-omarchy.org__manual_-Profile_2","title":"Manual","pid":1,"workspace":{"id":4},"at":[0,0]},
 {"address":"0x3","class":"google-chrome","title":"Somewhere private - Google Chrome","pid":1,"workspace":{"id":5},"at":[0,0]}]
JSON
HOME="$fake" PATH="$bin:$PATH" "$cli" capture "Tabs" >/dev/null
python3 - "$DESK_SETUP_CONFIG" <<'PY'
import json, sys
apps = next(d for d in json.load(open(sys.argv[1]))["desks"] if isinstance(d, dict) and d.get("name") == "Tabs")["apps"]
chrome, webapp, unmatched = apps
# The window's tabs, in order, each at its current page; the token tab left out.
assert chrome["tabs"] == ["https://example.com/", "https://github.com/x/y"], chrome
assert chrome["profile"] == "Profile 2" and chrome["workspace"] == 3, chrome
assert webapp["command"] == ["omarchy-launch-webapp", "https://omarchy.org/manual/",
                             "--profile-directory=Profile 2"], webapp
# A window not found in the session file is saved without tabs.
assert "tabs" not in unmatched and unmatched["class"] == "google-chrome", unmatched
PY
HOME="$fake" PATH="$bin:$PATH" "$cli" list --json | python3 -c '
import json,sys
a = next(d for d in json.load(sys.stdin)["desks"] if d["name"] == "Tabs")["apps"][0]
assert a["label"].endswith(" · 2 tabs") and a["short"] == "2 tabs", a'

# Reopening: one new window with those tabs, in that profile. Tabs edited into
# the file by hand are checked again, so nothing reaches Chrome as a flag.
python3 - "$DESK_SETUP_CONFIG" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
desk = next(x for x in d["desks"] if isinstance(x, dict) and x.get("name") == "Tabs")
desk["apps"] = [desk["apps"][0]]
desk["apps"][0]["tabs"] += ["--disable-web-security", "javascript:alert(1)", "https://x.example/?token=1"]
json.dump(d, open(sys.argv[1], "w"))
PY
echo '[]' > "$FAKE_CLIENTS"
HOME="$fake" PATH="$bin:$PATH" DESK_SETUP_TIMEOUT=0.5 "$cli" launch "Tabs" >/dev/null || true
[ "$(cat "$FAKE_LOG.spawn")" = "$(printf '%s\n' -- google-chrome-stable '--profile-directory=Profile 2' --new-window https://example.com/ https://github.com/x/y)" ] \
  || { echo "unexpected launch:"; cat "$FAKE_LOG.spawn"; exit 1; } >&2

# Terminals. A real bash on a pseudo-terminal, led by this test as its
# "terminal": its folder and foreground command are read from /proc.
python3 - "$cli" <<'PY'
import importlib.machinery, importlib.util, os, pty, select, sys, time
loader = importlib.machinery.SourceFileLoader("ds", sys.argv[1])
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader)); loader.exec_module(ds)
pid, fd = pty.fork()
if pid == 0:
    os.chdir("/tmp")
    os.execv("/bin/bash", ["bash", "--norc", "--noprofile", "-i"])
def drain(t):
    end = time.time() + t
    while time.time() < end:
        if select.select([fd], [], [], 0.1)[0]:
            os.read(fd, 4096)
def typed(line):
    os.write(fd, line.encode() + b"\n")
    drain(0.6)
def wait_idle():
    os.write(fd, b"\x03"); drain(0.4)
try:
    drain(0.6)
    me = os.getpid()
    shells = ds.terminal_shells(me)
    assert shells == [pid], (shells, pid)
    term = {"class": "com.mitchellh.ghostty", "pid": me, "address": "0xa", "title": "whatever"}
    assert ds.match_shells([term]) == {"0xa": pid}
    # Two windows on one process, one shell: tabs or a stray, so no match.
    assert ds.match_shells([term, dict(term, address="0xb")]) == {}
    assert ds.running_in(pid) is None  # at the prompt
    app = ds.capture_window(term, {}, {"0xa": pid})
    assert app["command"] == ["ghostty", "--working-directory=/tmp"] and "prompt" not in app, app
    typed("cat -- - 'two words'")
    assert ds.running_in(pid) == "cat -- - 'two words'", ds.running_in(pid)
    app = ds.capture_window(term, {}, {"0xa": pid})
    assert app["prompt"] == "cat -- - 'two words'" and "run" not in app, app
    wait_idle()
    for line in ("cat -- - --password=hunter2", "cat -- - https://me:pw@example.com",
                 "(exec -a sudo cat)"):
        typed(line)
        assert ds.running_in(pid) is None, line
        wait_idle()
finally:
    os.kill(pid, 9)

# What the desks file may say: a prompt only for Ghostty, without control
# characters, run only when "run" is exactly true.
ok = ds.clean_app({"workspace": 2, "class": "com.mitchellh.ghostty", "command": ["ghostty"],
                   "prompt": "npm run dev", "run": "yes"})
assert ok["prompt"] == "npm run dev" and "run" not in ok and ok["label"] == "Terminal › npm run dev", ok
for bad in ({"command": ["ghostty"], "prompt": "ls\nrm -rf ~"},
            {"command": ["alacritty"], "prompt": "ls"},
            {"command": ["ghostty"], "prompt": ""}):
    assert "prompt" not in ds.clean_app({"workspace": 1, "class": "x", **bad}), bad
PY

# Reopening a terminal types its prompt: escaped, before any -e, and with a
# newline (Enter) only when "run" is true.
cat > "$DESK_SETUP_CONFIG" <<'JSON'
{"desks":[{"name":"Term","apps":[
  {"workspace":2,"class":"com.mitchellh.ghostty","command":["ghostty","--working-directory=/tmp","-e","bash"],
   "prompt":"printf '%s\\n' a\\b"}]},
 {"name":"Run","apps":[
  {"workspace":2,"class":"com.mitchellh.ghostty","command":["ghostty"],"prompt":"npm run dev","run":true}]}]}
JSON
PATH="$bin:$PATH" DESK_SETUP_TIMEOUT=0.3 "$cli" launch "Term" >/dev/null || true
[ "$(cat "$FAKE_LOG.spawn")" = "$(printf '%s\n' -- ghostty '--input=raw:printf '"'"'%s\\n'"'"' a\\b' --working-directory=/tmp -e bash)" ] \
  || { echo "unexpected launch:"; cat "$FAKE_LOG.spawn"; exit 1; } >&2
PATH="$bin:$PATH" DESK_SETUP_TIMEOUT=0.3 "$cli" launch "Run" >/dev/null || true
[ "$(cat "$FAKE_LOG.spawn")" = "$(printf '%s\n' -- ghostty '--input=raw:npm run dev\n')" ] \
  || { echo "unexpected launch:"; cat "$FAKE_LOG.spawn"; exit 1; } >&2
echo "ok"
