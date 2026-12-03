# Sourced by run.sh (MODE=ssverify). WebOS-Chromium #45: does TV Tools' "Screen saver: Off" really keep the screen saver
# away. Beanjar 4.4.3, 5 and 6 showed no screen saver in 4.5 idle minutes even with Auto, so first learn how the
# screen saver starts there, then compare Auto and Off the same way:
#   config    tvpower's screen saver settings and timers (files, settings keys)
#   auto-idle Auto, browser in front, no input for 8 min: power state and the guard's requests
#   off-idle  Off, the same 8 min
#   forced    tvpower's own "start the screen saver" call (what its timer does), with Auto and with Off
LS=luna://com.webos.applicationManager
PW=luna://com.webos.service.tvpower/power
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/ssverify; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
keep() { gsh "cat $T/keepscreen.json 2>/dev/null || echo none" | tail -1 | tr -d ' '; }
power() { gsh "luna-send -n 1 $PW/getPowerState '{}'" | tr -d '\n' | grep -o -E '"(state|sub state|processing)": *"[^"]*"' | cut -d'"' -f4 | tr '\n' '/'; }
ssl() { gsh "grep -a 'screensaver' $T/media.log | sed 's/.*screensaver: //' | cut -c1-120 | tail -n ${1:-4}" | tr '\n' '|' | cut -c1-900; }
set_mode() { # $1 auto|off
	local n r
	for n in 1 2 3 4 5; do
		r=$(timeout 60 python3 /w/ks.py page options.html "(()=>{const b=document.querySelector('button[data-group=screenSaver][data-value=$1]');if(!b)return 'no button';b.click();return 'clicked'})()" 2>&1 | tail -1)
		[ "$r" = '"clicked"' ] && break; sleep 4
	done
	timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1   # the lab tab in front again
	sleep 4; echo "$r try $n, keep $(keep)"; }
ss_stop() { timeout 60 beanjar screensaver stop tv1 >/dev/null 2>&1; sleep 5; }
idle() { # $1 name, $2 seconds
	ss_stop; local t=$(date +%s) first=; : > "$B/idle-$1.txt"
	gsh "wc -l < $T/media.log" > "$B/ml0.txt"
	while [ $(( $(date +%s) - t )) -lt $2 ]; do
		p=$(power); echo "t=$(( $(date +%s) - t )) power=$p fg=$(fg | tail -1)" >> "$B/idle-$1.txt"
		case "$p" in *[Ss]creen*[Ss]aver*) [ -n "$first" ] || first=$(( $(date +%s) - t )) ;; esac
		sleep 20
	done
	res "idle_$1" "screen saver ${first:+after ${first} s}${first:-never in $2 s}; $(tail -n 1 "$B/idle-$1.txt")"
	res "idle_$1_requests" "$(gsh "tail -n +$(tr -dc 0-9 < "$B/ml0.txt") $T/media.log | grep -a -c 'screensaver: request'" | tail -1) requests; $(ssl 4)"
	shot "ssv-$1" >/dev/null; }
forced() { # $1 name: tvpower's screen saver call, then the power state for 40 s
	ss_stop
	local r=$(gsh "luna-send -n 1 -w 8000 $PW/turnOnScreenSaver '{}'" | tr -d '\n' | cut -c1-200)
	local s=""; for i in 1 2 3 4; do sleep 10; s="$s $(power)"; done
	res "forced_$1" "call: $r | power:$s | guard: $(ssl 3)"
	shot "ssv-forced-$1" >/dev/null; }

step ssv-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res config_files "$(gsh "ls /etc/tvpower* /var/lib/tvpower* /etc/palm/tvpower* 2>/dev/null | head; grep -r -i -h -o -E '.{0,30}screen ?saver.{0,60}' /etc/tvpower* /etc/palm/tvpower* 2>/dev/null | head -n 8" | tr '\n' '|' | cut -c1-900)"
res config_settings "$(gsh "luna-send -n 1 -w 5000 luna://com.webos.service.settings/getSystemSettings '{\"category\":\"option\",\"keys\":[\"screenSaverTimeout\",\"screenSaver\",\"autoScreenSaver\",\"screenRemove\"]}'; luna-send -n 1 -w 5000 luna://com.webos.service.settings/getSystemSettings '{\"category\":\"picture\",\"keys\":[\"screenSaver\"]}'" | tr -d '\n' | tr -s ' ' | cut -c1-600)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 45
AU=$(gsh "stat -c %u $T" | tail -1 | tr -dc 0-9)
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 12
gsh "printf '%s\n' --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown $AU $T/browser.flags" >/dev/null
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 25; fwd; cdp_up 150 && res cdp up || res cdp never

step ssv-auto-idle
res mode_auto "$(set_mode auto)"
idle auto 480
step ssv-off-idle
res mode_off "$(set_mode off)"
idle off 480
step ssv-forced
res mode_auto2 "$(set_mode auto)"
forced auto
res mode_off2 "$(set_mode off)"
forced off
res tvpower_log "$(gsh "grep -a -i -E 'screensaver|screen saver' /var/log/messages 2>/dev/null | grep -a -i -E 'request|response|ack|timeout|start' | tail -n 8 | cut -c1-200" | tr '\n' '|' | cut -c1-1500)"

step ssv-cleanup
set_mode auto >/dev/null
pkill -f 'ssh .*-L 9222' 2>/dev/null
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags" >/dev/null
res ssverify_result done
