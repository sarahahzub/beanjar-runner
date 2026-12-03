# Sourced by run.sh (MODE=keepscreen) once the TV has booted (helpers res, step, gsh, gsh_in, shot, fg come from run.sh).
# WebOS-Chromium #45: TV Tools 2.6.0 "Screen saver: Auto | Off". Every path:
#   files     run.sh writes the native messaging host manifest, keepscreen.json (from the saved setting) and the link
#             in TV Tools' folder
#   ui        the setting in the options page and the popup
#   off       choosing Off: TV Tools -> native message -> bin/run (host) -> keepscreen.json true; the guard registers
#   idle-off  4.5 min without input or media: no screen saver
#   auto      choosing Auto: keepscreen.json false, the guard unregisters; 4.5 min idle: the screen saver comes
#             (proves it was the setting, and that this VM's screen saver works)
#   heal      keepscreen.json reset behind TV Tools' back: its 30 s check sets it again
#   restart   the browser starts with Off saved: keepscreen.json true from run.sh before TV Tools runs
#   bg        Off, another app in front for 4.5 min: what the screen saver does (the guard can't see the front app)
#   other     another extension can't use the host (Chrome's allowed_origins)
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/keepscreen; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
NMDIR=/media/developer/temp/nmext
NMID=$(python3 -c "import hashlib,sys;print(''.join(chr(97+int(c,16)) for c in hashlib.sha256(sys.argv[1].encode()).hexdigest()[:32]))" "$NMDIR")
SEG='[...document.querySelectorAll("button[data-group=screenSaver]")].map(b=>b.textContent+(b.classList.contains("on")?"*":"")).join(",")'
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
launch() { # $1 name
	local n t
	for n in 1 2; do
		gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >> "$B/launch-$1.txt"
		t=$(date +%s); while [ -z "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 60 ]; do sleep 2; done
		[ -n "$(cpid)" ] && break
		res "launch_$1_try$n" "no browser after 60 s, front $(fg | tail -1)"
	done
	res "keep_at_start_$1" "$(gsh "cat $T/keepscreen.json 2>&1" | tail -1)"
	sleep 15; fwd
	cdp_up 150 && res "cdp_$1" up || res "cdp_$1" never; sleep 5; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
keep() { gsh "cat $T/keepscreen.json 2>/dev/null || echo none" | tail -1; }
wait_keep() { # $1 true|false, $2 seconds: how long until keepscreen.json says $1
	local t=$(date +%s)
	while [ $(( $(date +%s) - t )) -lt $2 ]; do keep | grep -q "\"keepScreenOn\": $1" && { echo "after $(( $(date +%s) - t )) s"; return 0; }; sleep 1; done
	echo "NOT within $2 s: $(keep)"; }
power() { gsh "luna-send -n 1 luna://com.webos.service.tvpower/power/getPowerState '{}'" | tr -d '\n' | grep -o -E '"(state|processing)": *"[^"]*"' | cut -d'"' -f4 | tr '\n' '/'; }
ssl() { gsh "grep -a 'screensaver' $T/media.log | sed 's/.*screensaver: //' | cut -c1-110 | tail -n ${1:-4}" | tr '\n' '|' | cut -c1-700; }
idle() { # $1 name: 270 s without input, power state every 30 s
	timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; local t=$(date +%s); : > "$B/idle-$1.txt"
	while [ $(( $(date +%s) - t )) -lt 270 ]; do
		echo "t=$(( $(date +%s) - t )) power=$(power) keep=$(keep | tr -d ' ') fg=$(fg | tail -1)" >> "$B/idle-$1.txt"; sleep 30
	done
	shot "ks-idle-$1" >/dev/null
	res "idle_$1" "$(tr '\n' '|' < "$B/idle-$1.txt" | cut -c1-900)"
	res "idle_$1_guard" "$(ssl 6)"; }
click() { timeout 60 python3 /w/ks.py page options.html "(()=>{const b=document.querySelector('button[data-group=screenSaver][data-value=$1]');if(!b)return 'no button';b.click();return 'clicked'})()" 2>&1 | tail -1; }

step ks-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json $APPDIR/ext/tvtools/manifest.json" | tr '\n' ' ')"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 50
TVT=$(gsh "for p in /proc/[0-9]*; do tr '\\0' '\\n' < \$p/cmdline 2>/dev/null | grep -m1 '^--load-extension=' ; done" | grep -m1 '^--load-extension=' | sed 's/^--load-extension=//')
CP=$(cpid)
H=$(gsh "tr '\\0' '\\n' < /proc/$CP/environ | sed -n 's/^HOME=//p'" | tail -1)
AU=$(gsh "awk '/^Uid/{print \$2}' /proc/$CP/status" | tail -1 | tr -dc 0-9)
res tvtools_path "${TVT:-not found}"; res home "$H"
step ks-files
res f_manifest "$(gsh "ls -l $H/profile/NativeMessagingHosts/ 2>&1 | tail -n +2; cat $H/profile/NativeMessagingHosts/*.json 2>&1" | tr '\n' ' ' | tr -s ' ' | cut -c1-600)"
res f_keep "$(gsh "ls -l $T/keepscreen.json $TVT/keepscreen.json 2>&1; cat $TVT/keepscreen.json 2>&1" | tr '\n' ' ' | tr -s ' ' | cut -c1-400)"
res f_guard_start "$(ssl 3)"
close
tar -C /w/nmext -cf - . | gsh_in "exec cat > /tmp/nmext.tar" >/dev/null
gsh "rm -rf $NMDIR && mkdir -p $NMDIR && tar -xf /tmp/nmext.tar -C $NMDIR && chmod -R a+rX /media/developer/temp" >/dev/null
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' > $T/browser.flags; : > $T/media.opts; chmod 644 $T/browser.flags $T/media.opts; chown $AU $T/browser.flags $T/media.opts" >/dev/null
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac

step ks-ui
launch 1
res ui_options "$(timeout 60 python3 /w/ks.py page options.html "$SEG" 2>&1 | tail -1)"
res ui_options_help "$(timeout 60 python3 /w/ks.py page options.html "[...document.querySelectorAll('.group')].filter(g=>g.querySelector('[data-group=screenSaver]')).map(g=>g.innerText.replace(/\\s+/g,' ')).join('')" 2>&1 | tail -1 | cut -c1-400)"
res ui_popup "$(timeout 60 python3 /w/ks.py page popup.html "$SEG" 2>&1 | tail -1)"
res ui_worker "$(timeout 60 python3 /w/ks.py worker "fetch(chrome.runtime.getURL('keepscreen.json'),{cache:'no-store'}).then(r=>r.text()).then(t=>typeof syncScreenSaver+' '+t.trim())" 2>&1 | tail -1)"
shot ks-options >/dev/null

step ks-off
res off_click "$(click off)"
res off_file "$(wait_keep true 15)"
sleep 3; res off_guard "$(ssl 3)"
res off_ui "$(timeout 60 python3 /w/ks.py page options.html "$SEG" 2>&1 | tail -1)"
shot ks-off >/dev/null
idle off

step ks-auto
res auto_click "$(click auto)"
res auto_file "$(wait_keep false 15)"
sleep 5; res auto_guard "$(ssl 3)"
idle auto

step ks-heal
timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1
res heal_click "$(click off)"; res heal_file1 "$(wait_keep true 15)"
gsh "echo '{\"keepScreenOn\": false}' > $T/keepscreen.json.x && chown $AU $T/keepscreen.json.x && mv -f $T/keepscreen.json.x $T/keepscreen.json" >/dev/null
res heal_reset "$(keep)"
res heal_file2 "$(wait_keep true 75)"

step ks-restart
close
launch 2
res restart_guard "$(sleep 5; ssl 3)"
res restart_ui "$(timeout 60 python3 /w/ks.py page options.html "$SEG" 2>&1 | tail -1)"

step ks-other
res other_ext "$(timeout 60 python3 /w/ks.py nm "$NMID" "nm('io.github.sarahahzub.tvtools', {keepScreenOn: false})" 2>&1 | tail -1)"
res other_keep "$(keep)"

step ks-bg
gsh "luna-send -n 1 $LS/launch '{\"id\":\"com.palm.app.settings\"}'" >/dev/null; sleep 15
res bg_front "$(fg | tail -1)"
idle bg
res bg_browser "$([ -n "$(cpid)" ] && echo running || echo closed) $(gsh "grep -a -E 'APP_CLOSED|memoryReclaim' /var/log/messages 2>/dev/null | grep -a '$ID' | tail -n 2 | cut -c1-160" | tr '\n' '|')"

step ks-cleanup
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 15
[ -n "$(cpid)" ] && { fwd; cdp_up 60 && click auto >/dev/null; wait_keep false 15 >/dev/null; }
pkill -f 'ssh .*-L 9222' 2>/dev/null
close
gsh "rm -f $T/browser.flags $T/media.opts; rm -rf $NMDIR" >/dev/null
res crash_lines "$(gsh "grep -a -c -E 'Received signal|fatal signal|SIGSEGV|Check failed' $T/browser.log $T/media.log" | tr '\n' ' ')"
res keepscreen_result done
