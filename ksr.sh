# Sourced by run.sh (MODE=ksrestart). WebOS-Chromium #45: TV Tools "Screen saver: Off" saved, then the browser starts
# again (3 times, from webOS's launch like the app list). Every 5 s for 120 s: keepscreen.json, Chrome's windows
# (focus) and the guard's lines. Shows whether Off stays in effect from the start.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/ksrestart; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 3; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
keep() { gsh "cat $T/keepscreen.json 2>/dev/null || echo none" | tail -1 | tr -d ' '; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
W='chrome.windows.getAll({}).then(ws=>ws.length+":"+ws.map(w=>w.focused?"F":"-").join(""))'
watch() { # $1 name
	local t0=$(date +%s); : > "$B/watch-$1.txt"
	gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null
	while [ $(( $(date +%s) - t0 )) -lt 120 ]; do
		[ $(( $(date +%s) - t0 )) -ge 20 ] && { cdp_up 5 >/dev/null; w=$(timeout 15 python3 /w/ks.py worker "$W" 2>&1 | tail -1 | cut -c1-30); } || w=-
		echo "t=$(( $(date +%s) - t0 )) keep=$(keep) win=$w" >> "$B/watch-$1.txt"; sleep 5
	done
	res "watch_$1" "$(awk '{print $2" "$3}' "$B/watch-$1.txt" | uniq -c | awk '{print $1"x "$2" "$3}' | tr '\n' '|' | cut -c1-700)"
	res "guard_$1" "$(gsh "grep -a 'screensaver' $T/media.log | sed 's/.*screensaver: //' | cut -c1-60" | tr '\n' '|' | cut -c1-500)"
	close; }

step ksr-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 45
AU=$(gsh "stat -c %u $T" | tail -1 | tr -dc 0-9)
close
gsh "printf '%s\n' --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown $AU $T/browser.flags" >/dev/null
case "$REL" in
	*" 7."*) ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 25; fwd; cdp_up 150 && res cdp up || res cdp never
for n in 1 2 3 4 5; do
	r=$(timeout 60 python3 /w/ks.py page options.html "(()=>{const b=document.querySelector('button[data-group=screenSaver][data-value=off]');if(!b)return 'no button';b.click();return 'clicked'})()" 2>&1 | tail -1)
	[ "$r" = '"clicked"' ] && break; sleep 4
done
sleep 5; res off_set "$r, keep $(keep)"
close
step ksr-watch
watch 1; watch 2; watch 3
kill $SSLOOP 2>/dev/null; pkill -f 'ssh .*-L 9222' 2>/dev/null
gsh "rm -f $T/browser.flags" >/dev/null
res ksrestart_result done
