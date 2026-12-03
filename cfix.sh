# Sourced by run.sh (MODE=countryfix) once the TV has booted (helpers res, step, gsh, gsh_in, shot, fg come from run.sh).
# WebOS-Chromium: run.sh passes the TV's country to Chrome (--search-engine-choice-country), so its search engine list
# is the country's, not the one for an unknown country. With a test IPK that has the change; no browser.flags country.
#   first     a fresh install: $T/country.txt (the first start waits for the settings service), Chrome's engines
#   second    a second start: where the country came from
#   change    the TV set to Germany: the next starts (this start's answer or the kept one), Chrome's engines follow
#   back      the TV's own country again
# Chrome's engines are read from its Web Data file after each close (opening chrome://settings through DevTools ends
# the browser under Beanjar's QEMU: SIGTRAP, seen in the country mode).
LS=luna://com.webos.applicationManager
SET=luna://com.webos.service.settings
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/countryfix; mkdir -p "$B"
KEYS='{"category":"option","keys":["country","countryGroup","smartServiceCountryCode2","smartServiceCountryCode3"]}'
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
launch() { # $1 name: start, then what run.sh decided and the flag Chrome got
	local n t
	for n in 1 2; do
		gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >> "$B/launch-$1.txt"
		t=$(date +%s); while [ -z "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 60 ]; do sleep 2; done
		[ -n "$(cpid)" ] && break
		res "launch_$1_try$n" "no browser after 60 s, front $(fg | tail -1)"
	done
	sleep 25
	local p=$(cpid)
	res "country_$1" "$(gsh "cat $T/country.txt 2>&1; echo '|kept:'; cat $H/country 2>&1; echo '|flag:'; tr '\\0' '\\n' < /proc/$p/cmdline 2>/dev/null | grep -- '--search-engine-choice-country' ; echo '|reply:'; cat $T/country.reply 2>&1" | tr '\n' ' ' | tr -s ' ' | cut -c1-500)"
	shot "cfix-$1" >/dev/null; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
webdata() { # $1 name, after close
	gsh "base64 '$H/profile/Default/Web Data'" | grep -v '^no root' | base64 -d > "$B/webdata-$1.db" 2>/dev/null
	res "webdata_$1" "$(python3 - "$B/webdata-$1.db" <<'PY'
import sqlite3, sys
try:
    c = sqlite3.connect(sys.argv[1])
    meta = dict(c.execute("select key, value from meta"))
    v = int(meta.get("Builtin Keyword Country") or 0)
    cc = chr(v >> 8) + chr(v & 255) if v else "?"
    kw = [r[0] for r in c.execute("select short_name from keywords where prepopulate_id > 0 order by id")]
    print("country=%s engines=%s" % (cc, ",".join(kw)))
except Exception as e:
    print("error", e)
PY
)"; }
setc() { # $1 alpha-3, $2 alpha-2
	gsh "luna-send -n 1 -w 5000 $SET/setSystemSettings '{\"category\":\"option\",\"settings\":{\"country\":\"$1\",\"smartServiceCountryCode2\":\"$2\",\"smartServiceCountryCode3\":\"$1\"}}'" >/dev/null
	res "tv_set_$2" "$(gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" | grep -o -E '"(country|smartServiceCountryCode2)": *"[^"]*"' | tr '\n' ' ')"; }

step countryfix-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res run_sh_has_country "$(gsh "grep -c 'search-engine-choice-country' $APPDIR/bin/run.sh" | tail -1)"
gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" > "$B/tv-option.txt"
res tv_option "$(tr -d '\n' < "$B/tv-option.txt" | grep -o -E '"(country|smartServiceCountryCode2)": *"[^"]*"' | tr '\n' ' ')"
C3=$(grep -o '"country": *"[^"]*"' "$B/tv-option.txt" | head -1 | cut -d'"' -f4)
C2=$(grep -o '"smartServiceCountryCode2": *"[^"]*"' "$B/tv-option.txt" | head -1 | cut -d'"' -f4)
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
H=

step countryfix-first
# the profile home of a fresh install (run.sh: $D/data); the country file is $H/country
H=$APPDIR/data; res home "$H"
res kept_before "$(gsh "cat $H/country 2>&1" | tail -1)"
launch first
res chrome_runs "$(gsh "pgrep -f '$ID/browser/chrome --' | wc -l" | tail -1) processes, front $(fg | tail -1), early-exit: $(gsh "cat $H/early-exit.log 2>/dev/null | head -n 3" | tr '\n' ' ' | cut -c1-200)"
res launcher_probe "$(gsh "grep -a PROBE $T/media.log | sed 's/.*screensaver: //' | cut -c1-300" | tr '\n' '|' | cut -c1-900)"
close; webdata first

step countryfix-second
launch second; close; webdata second

step countryfix-change
setc DEU DE
launch de1; close; webdata de1
launch de2; close; webdata de2

step countryfix-back
setc "${C3:-USA}" "${C2:-US}"
launch back1; close; webdata back1
launch back2; close; webdata back2

kill $SSLOOP 2>/dev/null
res crash_lines "$(gsh "grep -a -c -E 'Received signal|fatal signal|SIGSEGV|Check failed' $T/browser.log $T/media.log" | tr '\n' ' ')"
res countryfix_result done
