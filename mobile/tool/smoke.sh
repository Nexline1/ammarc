#!/usr/bin/env bash
# Android emulator test against the demo server (slow renders: MOCK_RENDER_MS).
# 1. The native start screen appears.
# 2. A request is sent, the app goes to the background (Home) mid-picture and comes back: the picture must arrive,
#    with no error message. This is the "I took a call and lost my picture" bug.
set -u
mkdir -p smoke
SERVER=${SERVER:-http://localhost:5180}
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && adb pull /sdcard/ui.xml smoke/ui.xml >/dev/null 2>&1; }
has() { dump; grep -q "$1" smoke/ui.xml 2>/dev/null; }
# Tap the centre of the first node whose text, content-desc or class contains $1.
tap() {
  dump
  local xy
  xy=$(python3 - "$1" <<'EOF'
import re, sys
xml = open('smoke/ui.xml', encoding='utf-8').read()
for node in re.findall(r'<node [^>]*>', xml):
    if sys.argv[1] in (re.search(r'text="([^"]*)"', node).group(1) + re.search(r'content-desc="([^"]*)"', node).group(1) + re.search(r'class="([^"]*)"', node).group(1)):
        x0, y0, x1, y1 = map(int, re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
        print((x0 + x1) // 2, (y0 + y1) // 2); break
EOF
)
  [ -n "$xy" ] && adb shell input tap $xy
}
fail() { echo "FAIL: $1"; adb exec-out screencap -p > smoke/fail.png; adb logcat -d | grep -iE "flutter|ammarc" | tail -200 > smoke/logcat.txt; exit 1; }

adb install -r "$1"
adb shell pm grant com.nexline.ammarc android.permission.RECORD_AUDIO || true
adb shell am start -n com.nexline.ammarc/.MainActivity
ok=0
for i in $(seq 30); do
  sleep 4
  if has "Show me the spot"; then ok=1; break; fi
done
adb exec-out screencap -p > smoke/home.png
[ $ok = 1 ] || fail "start screen never appeared"
echo "PASS: the native start screen appeared"

# --- Leave the app mid-picture, come back: the picture must be there ---
tap "EditText" || fail "no message box"  # the text field (Flutter gives it no label in the dump)
sleep 1
adb shell input text "draw%sa%ssteel%splatform"
sleep 1
tap "Send" || adb shell input keyevent 66
sleep 4                                  # planned; the slow render is now running on the server
adb shell input keyevent KEYCODE_HOME    # another app, a call: the app goes to the background
sleep 15                                 # longer than the render
adb shell am start -n com.nexline.ammarc/.MainActivity
done=0
for i in $(seq 20); do
  sleep 3
  # The saved project has the picture attached to the reply, and nothing on screen says it failed.
  if curl -sf "$SERVER/api/projects" | python3 -c "
import json, sys, urllib.request
ps = json.load(sys.stdin)
p = json.load(urllib.request.urlopen('$SERVER/api/projects/' + ps[0]['id'])) if ps else None
sys.exit(0 if p and len(p['versions']) >= 2 and any(m['role'] == 'agent' and m.get('version') for m in p['messages']) else 1)
"; then done=1; break; fi
done
adb exec-out screencap -p > smoke/after-background.png
[ $done = 1 ] || fail "the picture never arrived after coming back from the background"
if has "failed\|No connection\|interrupted"; then fail "an error message showed after coming back"; fi
echo "PASS: left the app mid-picture, came back, the picture arrived with no error"
adb logcat -d | grep -iE "flutter|ammarc" | tail -200 > smoke/logcat.txt
