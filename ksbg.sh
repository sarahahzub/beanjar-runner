# Sourced by run.sh (MODE=keepscreenbg). WebOS-Chromium #45, TV Tools "Screen saver: Off" while another app is in
# front: does the browser keep running, what do Chrome's windows and the page report (focus, state, visibility: what
# TV Tools could use to let the screen saver run again), does tvpower ask the guard and what does it answer.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/keepscreenbg; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
keep() { gsh "cat $T/keepscreen.json 2>/dev/null || echo none" | tail -1 | tr -d ' '; }
power() { gsh "luna-send -n 1 luna://com.webos.service.tvpower/power/getPowerState '{}'" | tr -d '\n' | grep -o -E '"(state|processing)": *"[^"]*"' | cut -d'"' -f4 | tr '\n' '/'; }
ssl() { gsh "grep -a 'screensaver' $T/media.log | sed 's/.*screensaver: //' | cut -c1-110 | tail -n ${1:-4}" | tr '\n' '|' | cut -c1-700; }
W='chrome.windows.getAll({}).then(ws=>ws.map(w=>w.type+":"+w.state+(w.focused?":focused":"")).join(","))'
VIS='document.visibilityState+(document.hasFocus()?":focus":":nofocus")'
seen() { # $1 label
	echo "$1 fg=$(fg | tail -1) chrome=$([ -n "$(cpid)" ] && echo up || echo GONE) power=$(power) keep=$(keep) windows=$(timeout 30 python3 /w/ks.py worker "$W" 2>&1 | tail -1 | cut -c1-120) tab=$(timeout 30 python3 /w/iss.py eval "$VIS" 20 2>&1 | tail -1 | cut -c1-60)" >> "$B/seen.txt"; }

step ksbg-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 45
TVT=$(gsh "for p in /proc/[0-9]*; do tr '\\0' '\\n' < \$p/cmdline 2>/dev/null | grep -m1 '^--load-extension=' ; done" | grep -m1 '^--load-extension=' | sed 's/^--load-extension=//')
AU=$(gsh "stat -c %u $T" | tail -1 | tr -dc 0-9)
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 12
gsh "printf '%s\n' --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown $AU $T/browser.flags" >/dev/null
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 25; fwd; cdp_up 150 && res cdp up || res cdp never
for n in 1 2 3 4; do
	r=$(timeout 60 python3 /w/ks.py page options.html "(()=>{const b=document.querySelector('button[data-group=screenSaver][data-value=off]');if(!b)return 'no button';b.click();return 'clicked'})()" 2>&1 | tail -1)
	[ "$r" = '"clicked"' ] && break; sleep 4
done
res off_click "$r (try $n)"
sleep 4; res off_keep "$(keep)"
timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1   # the lab tab in front again (the options page opened as a tab)
seen front

step ksbg-other
# another app in front: Live TV where the firmware has it as its first app, else Home, else Settings
OTHER=
for a in com.webos.app.livetv com.webos.app.home com.palm.app.settings; do
	gsh "luna-send -n 1 $LS/launch '{\"id\":\"$a\"}'" > "$B/launch-$a.txt"; sleep 15
	f=$(fg | tail -1); [ -n "$f" ] && [ "$f" != "$ID" ] && { OTHER=$a; break; }
done
res other_app "${OTHER:-none took the front} fg=$(fg | tail -1)"
timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1
t=$(date +%s)
while [ $(( $(date +%s) - t )) -lt 270 ]; do seen "t=$(( $(date +%s) - t ))"; sleep 25; done
res seen "$(tr '\n' '|' < "$B/seen.txt" | cut -c1-2500)"
res guard "$(ssl 8)"
shot ksbg-other >/dev/null

step ksbg-back
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 15
seen back; res seen_back "$(tail -n 1 "$B/seen.txt" | cut -c1-500)"
timeout 60 python3 /w/ks.py page options.html "document.querySelector('button[data-group=screenSaver][data-value=auto]').click()" >/dev/null 2>&1
pkill -f 'ssh .*-L 9222' 2>/dev/null
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags" >/dev/null
res keepscreenbg_result done
