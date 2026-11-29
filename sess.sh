# Sourced by run.sh (MODE=session). WebOS Chromium issue #42: "Continue where you left off" brought back no tabs,
# because run.sh deleted the last session at every start. Checks the fix (run.sh keeps the session when
# session.restore_on_startup is 1 or 6) on the real firmware:
#  default       setting never touched: two tabs, close, start -> only the New Tab page (as before)
#  exit          Continue where you left off, Chrome's own exit (menu Exit)       -> both tabs back
#  webos         ... closed by webOS (closeByAppId: app switcher, memory manager) -> both tabs back
#  kill          ... chrome killed with SIGKILL (a hard kill)                     -> both tabs back
#  again1/2/3    three more starts in a row, each closed by webOS, nothing changed -> both tabs back every time
#  target        a start with a page given (params.target, as Homebrew or a link) -> both tabs back plus that page
#  newtab        setting back to "Open the New Tab page"                         -> fresh start again
#  memory        Continue where you left off with six tabs: MemAvailable 60 s after the start, browser still up
# After each start: run.sh's decision ($T/session.txt), the tabs, Chrome's exit_type, the launcher's exit line.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/session; mkdir -p "$B"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
WIKI=https://en.wikipedia.org/wiki/Television
BBC=https://www.bbc.com/news
procs() { gsh "for p in /proc/[0-9]*; do tr '\\0' ' ' < \$p/cmdline 2>/dev/null | grep -q '[$(echo ${ID:0:1})]${ID:1}/browser/chrome' && echo \${p#/proc/}; done" | grep -E '^[0-9]+$' | tr '\n' ' '; }
waitgone() { local t2=$(date +%s); while [ -n "$(procs)" ] && [ $(( $(date +%s) - t2 )) -lt 40 ]; do sleep 3; done; [ -z "$(procs)" ] && echo gone || echo "still running"; }
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
start() { # $1: optional target URL
	if [ -n "${1:-}" ]; then gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"${1:-}\"}}'" >/dev/null
	else gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; fi
	sleep 20; fwd
	local n=0; while [ $n -lt 30 ] && ! curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null; do sleep 3; n=$((n+1)); [ $((n % 8)) = 0 ] && fwd; done
	sleep 15; }   # restored tabs appear a few seconds after the window
closeweb() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; waitgone; }
prof() { gsh "for d in $APPDIR/data/profile /media/developer/$ID/profile; do [ -f \$d/Default/Preferences ] && { echo \$d; break; }; done" | grep ^/ | head -1; }
exittype() { gsh "grep -a -o -E '\"exit_type\":\"[A-Za-z]*\"' $(prof)/Default/Preferences | tail -1; grep -a 'chrome exited' $T/media.log | tail -1 | sed 's/^ *[0-9.]* //'" | tr '\n' ' '; }
check() { # $1 name, $2 how it ended
	local tabs=$(timeout 60 python3 /w/sess.py tabs 2>&1 | tail -1)
	local dec=$(gsh "cat $T/session.txt" | tail -1)
	shot session-$1 >/dev/null
	res sess_$1 "ended[$2] decision[$dec] tabs=$tabs"
}

step session-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
res runsh_has_fix "$(gsh "grep -c restore_on_startup $APPDIR/bin/run.sh" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 40   # warm-up: makes $T and the profile
closeweb >/dev/null
gsh "echo --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown \$(stat -c %u $T) $T/browser.flags"

step session-default
start; timeout 90 python3 /w/sess.py open $WIKI $BBC >/dev/null 2>&1; sleep 15
e=$(closeweb); start; check default "webOS close, $e, $(exittype)"

step session-set
res setpref "$(timeout 90 python3 /w/sess.py setpref 1 2>&1 | tail -1)"
timeout 90 python3 /w/sess.py open $WIKI $BBC >/dev/null 2>&1; sleep 15
timeout 40 python3 /w/sess.py close > "$B/exit-close.txt" 2>&1; e=$(waitgone); start; check exit "menu Exit, $e, $(exittype)"
e=$(closeweb); start; check webos "webOS close, $e, $(exittype)"
gsh "kill -9 \$(sed -n 's/.*chrome wrapper pid \\([0-9]*\\).*/\\1/p' $T/media.log | tail -1)"; e=$(waitgone); start; check kill "SIGKILL, $e, $(exittype)"
for n in 1 2 3; do e=$(closeweb); start; check again$n "webOS close, $e, $(exittype)"; done
e=$(closeweb); start https://example.com/; check target "webOS close then start with a page, $e, $(exittype)"

step session-memory
timeout 120 python3 /w/sess.py open https://www.youtube.com/ https://www.reddit.com/ https://github.com/ >/dev/null 2>&1; sleep 20
res mem_before_close "$(gsh "awk '/MemAvailable/{print int(\$2/1024)\" MB\"}' /proc/meminfo" | tail -1) tabs=$(timeout 60 python3 /w/sess.py tabs 2>&1 | tail -1)"
e=$(closeweb); start; sleep 45
res mem_after_restore "$(gsh "awk '/MemAvailable/{print int(\$2/1024)\" MB\"}' /proc/meminfo" | tail -1) chrome_procs=[$(procs)] tabs=$(timeout 60 python3 /w/sess.py tabs 2>&1 | tail -1)"
res mem_guard "$(gsh "tail -n 3 $T/guard.log 2>/dev/null; grep -a 'chrome exited' $T/media.log | tail -1" | tr '\n' '|' | cut -c1-300)"

step session-newtab
res setpref_back "$(timeout 90 python3 /w/sess.py setpref 5 2>&1 | tail -1)"
e=$(closeweb); start; check newtab "webOS close, $e, $(exittype)"

pkill -f 'ssh .*-L 9222' 2>/dev/null
closeweb >/dev/null
gsh "rm -f $T/browser.flags"
kill $SSLOOP 2>/dev/null
res session_result done
