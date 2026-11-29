# Sourced by run.sh (MODE=gamepad). Gamepad baseline and checks: a virtual pad (vpad, /dev/uinput, as root) presses A
# every 2 s; records what the jailed app can see (/dev/input, /sys/class/input, /run/udev through the browser's
# /proc/<pid>/root) and what a page gets from navigator.getGamepads() over 20 s.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/gamepad; mkdir -p "$B"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }

step gamepad-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
gsh_in "cat > /tmp/vpad && chmod 755 /tmp/vpad" < /w/vpad/vpad
gsh "ls -l /dev/uinput; cat /proc/bus/input/devices | grep -E '^(N|H|I):'" > "$B/devices-before.txt"
res uinput "$(gsh 'ls -l /dev/uinput 2>&1' | tail -1)"
(gsh "/tmp/vpad 'CN Test Pad' 420" > "$B/vpad.txt" 2>&1 &)
sleep 5
res vpad "$(head -2 "$B/vpad.txt" | tr '\n' ' ')"
gsh "cat /proc/bus/input/devices | grep -E '^(N|H|I):'" > "$B/devices.txt"
# patch 0072 on 4.4.3 found no pad: the pad's full entry (KEY bitmap word size), node permissions, uname
gsh "grep -B1 -A9 'CN Test Pad' /proc/bus/input/devices; ls -l /dev/input/js* /dev/input/by-id 2>&1; uname -m; uname -r" > "$B/pad-entry.txt"
res pad_entry "$(tr '\n' '|' < "$B/pad-entry.txt" | cut -c1-900)"
res input_devices "$(grep -E '^N:' "$B/devices.txt" | sed 's/N: Name=//' | tr '\n' '|' | cut -c1-500)"

gsh "echo --remote-debugging-port=9222 > $T/browser.flags 2>/dev/null; true"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 40
gsh "mkdir -p $T; echo --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown \$(stat -c %u $T) $T/browser.flags"
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 12
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"https://example.com/\"}}'" >/dev/null; sleep 30; fwd
CP=$(gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1)
res chrome_pid "$CP"
gsh "R=/proc/$CP/root; echo uid \$(awk '/^Uid/{print \$2}' /proc/$CP/status); for d in /dev/input /sys/class/input /run/udev /run/udev/data /sys/devices/virtual/input; do printf '%s: ' \$d; ls \$R\$d 2>&1 | tr '\n' ' ' | cut -c1-200; echo; done; ls -ln \$R/dev/input 2>&1 | head -20; grep -E '^Groups' /proc/$CP/status" > "$B/jail-view.txt"
res jail_view "$(tr '\n' '|' < "$B/jail-view.txt" | cut -c1-900)"
timeout 60 python3 /w/cdp.py eval "new Promise(r=>{const L=[];addEventListener('gamepadconnected',e=>L.push('connected '+e.gamepad.id));const t0=Date.now();const iv=setInterval(()=>{const p=[...navigator.getGamepads()].filter(Boolean);if(p.length)L.push(((Date.now()-t0)/1000).toFixed(1)+'s '+p.map(g=>g.id+' mapping='+g.mapping+' b0='+(g.buttons[0]&&g.buttons[0].pressed)+' ax0='+(g.axes[0]||0).toFixed(2)).join(';'));},1000);setTimeout(()=>{clearInterval(iv);r(JSON.stringify({secure:isSecureContext,api:typeof navigator.getGamepads,log:L.slice(0,8)}))},20000)})" > "$B/page.txt" 2>&1
res page_gamepads "$(cut -c1-700 "$B/page.txt")"
# patch 0072: unplug (vpad killed) and plug in again while the page reads pads; the page should see both
timeout 60 python3 /w/cdp.py eval "window.__gp=[];addEventListener('gamepadconnected',e=>__gp.push('connected '+e.gamepad.id));addEventListener('gamepaddisconnected',e=>__gp.push('disconnected '+e.gamepad.id));window.__gpiv=setInterval(()=>navigator.getGamepads(),500);'ok'" > /dev/null 2>&1
gsh "pkill vpad" >/dev/null; sleep 10
(gsh "/tmp/vpad 'CN Test Pad' 120" > "$B/vpad2.txt" 2>&1 &); sleep 12
timeout 60 python3 /w/cdp.py eval "JSON.stringify({events:__gp,now:[...navigator.getGamepads()].filter(Boolean).map(g=>g.id)})" > "$B/hotplug.txt" 2>&1
res hotplug "$(cut -c1-500 "$B/hotplug.txt")"
gsh "grep -a -i -E 'gamepad|udev|joystick' $T/browser.log | tail -n 10" > "$B/browser-gamepad.txt"
# two pads at once: a second vpad; the page should list both, each with its own index
(gsh "/tmp/vpad 'CN Second Pad' 60" > "$B/vpad3.txt" 2>&1 &); sleep 12
timeout 60 python3 /w/cdp.py eval "JSON.stringify([...navigator.getGamepads()].filter(Boolean).map(g=>({i:g.index,id:g.id.slice(0,24),map:g.mapping,b:g.buttons.length,a:g.axes.length})))" > "$B/two-pads.txt" 2>&1
res two_pads "$(cut -c1-400 "$B/two-pads.txt")"
# values while A is held (vpad: A down 0.5 s every 2 s, left stick to 30000 of 32767 meanwhile): standard mapping
# button 0, and axis 0 after joydev's correction: (30000 - 128) * (2^29 / 32511) >> 14 = 30107 -> 0.9188
timeout 60 python3 /w/cdp.py eval "new Promise(r=>{let best=null;const t0=Date.now();const iv=setInterval(()=>{for(const g of navigator.getGamepads()){if(g&&g.id.startsWith('CN Test Pad')&&g.buttons[0].pressed){best={b0:g.buttons[0].value,ax0:+g.axes[0].toFixed(4),others:g.buttons.filter((b,i)=>i&&b.pressed).length};}}if(best||Date.now()-t0>6000){clearInterval(iv);r(JSON.stringify(best))}},50)})" > "$B/held.txt" 2>&1
res held_values "$(cut -c1-200 "$B/held.txt")"
gsh "pkill -f 'vpad .CN Second Pad'" >/dev/null 2>&1
res cn_gamepad_log "$(gsh "grep -a 'cn-gamepad:' $T/browser.log | sed 's/^.*cn-gamepad:/cn-gamepad:/' | cut -c1-160 | tail -n 10" | tr '\n' '|' | cut -c1-1200)"
res browser_log "$(tr '\n' '|' < "$B/browser-gamepad.txt" | cut -c1-500)"
pkill -f 'ssh .*-L 9222' 2>/dev/null
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags; pkill vpad" >/dev/null
kill $SSLOOP 2>/dev/null
res gamepad_result done
