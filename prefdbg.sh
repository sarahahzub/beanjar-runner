# Sourced by run.sh (MODE=prefdbg). Does Chrome write its Preferences file? Start, set "Continue where you left off"
# through Chrome's settings API, then every 5 s for 40 s: the file's size and time and whether the setting is in it;
# then the menu's Exit (Browser.close) and the same again; then the next start's run.sh decision.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/prefdbg; mkdir -p "$B"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
procs() { gsh "for p in /proc/[0-9]*; do tr '\\0' ' ' < \$p/cmdline 2>/dev/null | grep -q '[$(echo ${ID:0:1})]${ID:1}/browser/chrome' && echo \${p#/proc/}; done" | grep -E '^[0-9]+$' | tr '\n' ' '; }
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
pf() { gsh "for d in $APPDIR/data/profile /media/developer/$ID/profile; do f=\$d/Default/Preferences; [ -f \$f ] && { echo \"\$f size=\$(wc -c < \$f) mtime=\$(stat -c %Y \$f) now=\$(date +%s) restore=[\$(grep -o '\"restore_on_startup\":[0-9]*' \$f)] exit=[\$(grep -o '\"exit_type\":\"[A-Za-z]*\"' \$f)]\"; }; done; ls -l \$(dirname $APPDIR/data/profile/Default/Preferences)/ 2>/dev/null | grep -i -E 'pref|tmp' | head -5" | tr '\n' ' '; }

step prefdbg-prep
(timeout 3600 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 40
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 15
res p0_after_first_run "$(pf)"
gsh "echo --remote-debugging-port=9222 > $T/browser.flags; chmod 644 $T/browser.flags; chown \$(stat -c %u $T) $T/browser.flags"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 25; fwd; sleep 10
res p1_running "$(pf)"
res setpref "$(timeout 90 python3 /w/sess.py setpref 1 2>&1 | tail -1)"
for s in 5 10 20 30 40; do sleep 5; [ $s -ge 20 ] && sleep 5; res p2_after_set_${s}s "$(pf)"; done
res close "$(timeout 40 python3 /w/sess.py close 2>&1 | tail -1)"
t=$(date +%s); while [ -n "$(procs)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 2; done
res p3_after_exit "$(pf) chrome_left=[$(procs)] $(gsh "grep -a 'chrome exited' $T/media.log | tail -1")"
gsh "grep -a -i -E 'pref|ImportantFileWriter|json|write|commit|shutdown' $T/browser.log | grep -v -i dbus | tail -n 15" > "$B/browser-prefs.txt"
res browser_log "$(tr '\n' '|' < "$B/browser-prefs.txt" | cut -c1-600)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 25
res p4_next_start "decision=[$(gsh "cat $T/session.txt 2>/dev/null" | tail -1)] $(pf)"
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags" >/dev/null
pkill -f 'ssh .*-L 9222' 2>/dev/null; kill $SSLOOP 2>/dev/null
res prefdbg_result done
