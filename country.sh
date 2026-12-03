# Sourced by run.sh (MODE=country) once the TV has booted (helpers res, step, gsh, gsh_in, shot, fg come from run.sh).
# Facts for two WebOS-Chromium changes, with the installed IPK (no Chromium change needed):
#   search engines  Chrome offers Google, Bing and Yahoo only: its list for an unknown country. Where can the app
#                   learn the TV's country (settings service as root, and from the app's own jail: luna-send-pub,
#                   time taken), and what Chrome then offers with --search-engine-choice-country=<country>, also
#                   after the country changes (an EEA country: does a choice dialog come up?)
#   keep screen on  can TV Tools reach the app through Chrome's native messaging (a host in the app's bin/, the
#                   host manifest in the profile's NativeMessagingHosts/), as the app's user, in the jail
LS=luna://com.webos.applicationManager
SET=luna://com.webos.service.settings
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/country; mkdir -p "$B"
NMDIR=/media/developer/temp/nmext
EID=$(python3 -c "import hashlib,sys;print(''.join(chr(97+int(c,16)) for c in hashlib.sha256(sys.argv[1].encode()).hexdigest()[:32]))" "$NMDIR")
KEYS='{"category":"option","keys":["country","countryGroup","smartServiceCountryCode2","smartServiceCountryCode3"]}'
res app_id "$ID"; res nmext_id "$EID"
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
launch() { # $1 name
	local n t
	for n in 1 2; do
		gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >> "$B/launch-$1.txt"
		t=$(date +%s); while [ -z "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 60 ]; do sleep 5; done
		[ -n "$(cpid)" ] && break
		res "launch_$1_try$n" "no browser after 60 s, front $(fg | tail -1)"
	done
	sleep 15; fwd
	cdp_up 150 && res "cdp_$1" up || res "cdp_$1" never; sleep 5; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
country2() { gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" | grep -o '"smartServiceCountryCode2": *"[^"]*"' | head -1 | cut -d'"' -f4; }
chrome_state() { # $1 name: what Chrome offers and stores
	res "targets_$1" "$(timeout 30 python3 /w/cc.py targets 2>&1 | tail -1 | cut -c1-600)"
	res "engines_$1" "$(timeout 90 python3 /w/cc.py engines 2>&1 | tail -1 | cut -c1-700)"
	res "prefs_$1" "$(gsh "grep -o -E '\"country_id[a-z_]*\":-?[0-9]+|\"countryid_at_install\":-?[0-9]+|\"choice_screen[a-z_]*\":[^,}]*' '$P' | sort -u | tr '\n' ' '" | tail -1 | cut -c1-300)"
	shot "country-$1" >/dev/null
	res "alive_$1" "$([ -n "$(cpid)" ] && echo running || echo GONE) front=$(fg | tail -1)"
	gsh "tail -n 60 $T/browser.log; echo ----; tail -n 20 $T/media.log" > "$B/browser-$1.log"; }
webdata() { # $1 name, after close: Chrome's search engine table and the country it was built for
	gsh "base64 '$H/profile/Default/Web Data'" | grep -v '^no root' | base64 -d > "$B/webdata-$1.db" 2>/dev/null
	res "webdata_$1" "$(python3 - "$B/webdata-$1.db" <<'PY'
import sqlite3, sys
try:
    c = sqlite3.connect(sys.argv[1])
    meta = dict(c.execute("select key, value from meta"))
    kw = [r[0] + ("#%d" % r[1] if r[1] else "") for r in c.execute("select short_name, prepopulate_id from keywords order by id")]
    print("country=%s version=%s engines=%s" % (meta.get("Builtin Keyword Country"), meta.get("Builtin Keyword Version"), ",".join(kw)))
except Exception as e:
    print("error", e)
PY
)"; }

step country-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 50
TVT=$(gsh "for p in /proc/[0-9]*; do tr '\\0' '\\n' < \$p/cmdline 2>/dev/null | grep -m1 '^--load-extension=' ; done" | grep -m1 '^--load-extension=' | sed 's/^--load-extension=//')
CP=$(cpid)
H=$(gsh "tr '\\0' '\\n' < /proc/$CP/environ | sed -n 's/^HOME=//p'" | tail -1)
P=$H/profile/Default/Preferences
AU=$(gsh "awk '/^Uid/{print \$2}' /proc/$CP/status" | tail -1 | tr -dc 0-9)
res tvtools_path "${TVT:-not found}"; res home "$H"; res app_uid "$AU"
res chrome_env "$(gsh "tr '\\0' '\\n' < /proc/$CP/environ | grep -E '^(LANG|LC_[A-Z]*|LANGUAGE|TZ)='" | tr '\n' ' ' | cut -c1-300)"
close

# ---- what webOS knows, as root ----
step country-root
gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" > "$B/root-option.txt"
res root_option "$(tr -d '\n' < "$B/root-option.txt" | tr -s ' ' | cut -c1-500)"
res root_localeinfo "$(gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '{\"keys\":[\"localeInfo\"]}'" | tr -d '\n' | tr -s ' ' | cut -c1-500)"
res root_sdx "$(gsh "luna-send -n 1 -w 5000 luna://com.webos.service.sdx/getHttpHeaderForServiceRequest '{}'" | tr -d '\n' | tr -s ' ' | grep -o -i -E '"X-Device-(Country|Language)[^,]*' | tr '\n' ' ' | cut -c1-300)"
res root_locales "$(gsh 'ls /usr/lib/locale 2>&1 | head -5 | tr "\n" " "; echo "| locale -a: $(locale -a 2>&1 | head -5 | tr "\n" " ")"' | tail -1 | cut -c1-300)"
CC=$(country2); res tv_country2 "${CC:-none}"
CFILES=$(gsh "grep -rl -s smartServiceCountryCode2 /var/luna /var/lib /var/palm /mnt/lg/cmn_data /etc/prefs 2>/dev/null | head -n 8" | grep ^/ | tr '\n' ' ')
res root_country_files "${CFILES:-none}"

# ---- what the app itself can learn, in its jail (a block at the start of run.sh) ----
step country-jail
gsh "cat $APPDIR/bin/run.sh" > "$B/run.sh.orig"
python3 - "$B/run.sh.orig" "$B/run.sh.probe" "$KEYS" "$CFILES" <<'EOF'
import sys
src, dst, keys, files = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
probe = r"""
# ---- beanjar country probe ----
{ cs() { read -r u _ < /proc/uptime; echo "${u%.*}${u#*.}"; }
  q() { # $1 label, $2 uri, $3 payload: one luna-send-pub call, its time and answer
    r=$(sleep 4 | { a=$(cs); luna-send-pub -n 1 -w 3000 "$2" "$3" 2>&1 | tr -d '\n' | cut -c1-400; b=$(cs); echo " [$(( (b - a) * 10 )) ms]"; })
    echo "$1: $r"; }
  echo "id: $(id)"
  echo "env: LANG=$LANG LC_ALL=$LC_ALL"
  q opt_all luna://com.webos.service.settings/getSystemSettings 'KEYS'
  q opt_country luna://com.webos.service.settings/getSystemSettings '{"category":"option","keys":["country"]}'
  q opt_cc2 luna://com.webos.service.settings/getSystemSettings '{"category":"option","keys":["smartServiceCountryCode2"]}'
  q nocat_cc2 luna://com.webos.service.settings/getSystemSettings '{"keys":["smartServiceCountryCode2"]}'
  q old_service luna://com.webos.settingsservice/getSystemSettings 'KEYS'
  q localeinfo luna://com.webos.service.settings/getSystemSettings '{"keys":["localeInfo"]}'
  q sdx luna://com.webos.service.sdx/getHttpHeaderForServiceRequest '{}'
  q tvdevice luna://com.webos.service.tv.systemproperty/getSystemInfo '{"keys":["modelName","countryGroup","sdkVersion"]}'
  for f in FILES; do [ -e "$f" ] && echo "file $f: $(head -c 300 "$f" 2>&1 | tr '\n' ' ' | grep -o -E '.{0,40}(smartServiceCountryCode2|"country").{0,40}' | head -2 | tr '\n' ' ')"; done
} > "$T/cprobe.txt" 2>&1 &
# in the background: the browser starts as usual meanwhile (each call holds its stdin open for 4 s, as luna-send needs)
# ---- end of probe ----
""".replace("KEYS", keys).replace("FILES", files)
s = open(src).read()
anchor = 'chmod 700 "$T"\n'
assert anchor in s, "anchor missing"
open(dst, "w").write(s.replace(anchor, anchor + probe, 1))
EOF
gsh_in "cat > $APPDIR/bin/run.sh" < "$B/run.sh.probe" >/dev/null
res probe_installed "$(gsh "grep -c 'beanjar country probe' $APPDIR/bin/run.sh" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 70
gsh "cat $T/cprobe.txt" > "$B/cprobe.txt"
res jail_probe "$(tr '\n' '|' < "$B/cprobe.txt" | cut -c1-1800)"
close
gsh_in "cat > $APPDIR/bin/run.sh" < "$B/run.sh.orig" >/dev/null
res probe_removed "$(gsh "grep -c 'beanjar country probe' $APPDIR/bin/run.sh" | tail -1)"

# ---- native messaging host (shell test host in the app's bin/) and the test extension ----
step country-nm-prep
cat > "$B/nmtest.sh" <<EOF
#!/bin/sh
# test host: logs who runs it, reads one message, answers {"ok":true,...}
L=$T/nmhost.log
echo "\$(date '+%T') start uid=\$(id -u) args=\$*" >> \$L
len=\$(dd bs=4 count=1 2>/dev/null | od -An -tu4 2>/dev/null | tr -d ' ')
msg=; [ -n "\$len" ] && msg=\$(dd bs=1 count=\$len 2>/dev/null)
echo "\$(date '+%T') len=\$len msg=\$msg" >> \$L
r='{"ok":true,"uid":"'\$(id -u)'"}'
n=\${#r}
printf "\$(printf '\\\\%03o\\\\%03o\\\\%03o\\\\%03o' \$((n & 255)) \$((n >> 8 & 255)) 0 0)%s" "\$r"
echo "\$(date '+%T') answered \$n bytes" >> \$L
EOF
gsh_in "cat > $APPDIR/bin/nmtest.sh && chmod 755 $APPDIR/bin/nmtest.sh" < "$B/nmtest.sh" >/dev/null
echo "{\"name\":\"io.github.sarahahzub.chromium\",\"description\":\"beanjar test host\",\"path\":\"$APPDIR/bin/nmtest.sh\",\"type\":\"stdio\",\"allowed_origins\":[\"chrome-extension://$EID/\"]}" > "$B/nm-host.json"
gsh_in "mkdir -p $H/profile/NativeMessagingHosts && cat > $H/profile/NativeMessagingHosts/io.github.sarahahzub.chromium.json && chown -R $AU $H/profile/NativeMessagingHosts && chmod 755 $H/profile/NativeMessagingHosts && chmod 644 $H/profile/NativeMessagingHosts/*.json" < "$B/nm-host.json" >/dev/null
tar -C /w/nmext -cf - . | gsh_in "exec cat > /tmp/nmext.tar" >/dev/null
gsh "rm -rf $NMDIR && mkdir -p $NMDIR && tar -xf /tmp/nmext.tar -C $NMDIR && chmod -R a+rX /media/developer/temp" >/dev/null
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' > $T/browser.flags; : > $T/media.opts; chmod 644 $T/browser.flags $T/media.opts; chown $AU $T/browser.flags $T/media.opts" >/dev/null
res nm_files "$(gsh "ls -l $APPDIR/bin/nmtest.sh $H/profile/NativeMessagingHosts/" | tr '\n' ' ' | tr -s ' ' | cut -c1-400)"

# LG's first-use overlay starts about 5 min after a fresh firmware boots and takes the front: let it pass first
# (not on webOS 7: its SSH stopped answering during this wait, 2026-12-01)
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac

# ---- Chrome as shipped (no country flag) ----
step country-chrome-default
launch default
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res nm_send "$(timeout 60 python3 /w/sv.py ext "$EID" "nm('io.github.sarahahzub.chromium', {keepScreenOn: true})" 40 2>&1 | tail -1 | cut -c1-400)"
res nm_host_log "$(gsh "cat $T/nmhost.log 2>&1" | tr '\n' '|' | cut -c1-500)"
res nm_alive "$([ -n "$(cpid)" ] && echo running || echo GONE)"
chrome_state default
res internals_default "$(timeout 60 python3 /w/cc.py internals 2>&1 | tail -1 | cut -c1-700)"
res nm_browser_log "$(gsh "grep -a -i -E 'native|messaging' $T/browser.log | cut -c1-200 | tail -n 5" | tr '\n' '|' | cut -c1-700)"
close; webdata default

# ---- with the TV's own country ----
step country-flag-tv
CCF=${CC:-US}
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' --search-engine-choice-country=$CCF > $T/browser.flags" >/dev/null
launch tv
chrome_state "tv_$CCF"
res internals_tv "$(timeout 60 python3 /w/cc.py internals 2>&1 | tail -1 | cut -c1-700)"
close; webdata tv

# ---- the TV's country changed to an EEA country (Germany): settings, then Chrome ----
step country-de
gsh "luna-send -n 1 -w 5000 $SET/setSystemSettings '{\"category\":\"option\",\"settings\":{\"country\":\"DEU\",\"smartServiceCountryCode2\":\"DE\",\"smartServiceCountryCode3\":\"DEU\"}}'" > "$B/set-de.txt"
res set_de "$(tr -d '\n' < "$B/set-de.txt" | tr -s ' ' | cut -c1-200)"
res de_read "$(gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" | tr -d '\n' | tr -s ' ' | cut -c1-400)"
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' --search-engine-choice-country=DE > $T/browser.flags" >/dev/null
launch de
sleep 10
chrome_state de
close; webdata de
# and back to the TV's country with the same profile (the list must follow)
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' --search-engine-choice-country=$CCF > $T/browser.flags" >/dev/null
launch back
chrome_state "back_$CCF"
close; webdata back
# and without the flag again (what a user who goes back to an older version would see)
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$NMDIR' > $T/browser.flags" >/dev/null
launch noflag
chrome_state noflag
close; webdata noflag

step country-cleanup
kill $SSLOOP 2>/dev/null
pkill -f 'ssh .*-L 9222' 2>/dev/null
python3 - "$B/root-option.txt" > "$B/set-back.json" <<'EOF'
import json, re, sys
t = open(sys.argv[1]).read()
keys = "country|smartServiceCountryCode2|smartServiceCountryCode3"
s = dict(re.findall(r'"(' + keys + r')": *"([^"]*)"', t))
print(json.dumps({"category": "option", "settings": s}, separators=(",", ":")))
EOF
gsh "luna-send -n 1 -w 5000 $SET/setSystemSettings '$(cat "$B/set-back.json")'" > "$B/set-back.txt"
res set_back "$(tr -d '\n' < "$B/set-back.txt" | tr -s ' ' | cut -c1-200) now $(gsh "luna-send -n 1 -w 5000 $SET/getSystemSettings '$KEYS'" | grep -o '"smartServiceCountryCode2": *"[^"]*"')"
gsh "rm -f $T/browser.flags $T/media.opts $APPDIR/bin/nmtest.sh; rm -rf $H/profile/NativeMessagingHosts $NMDIR" >/dev/null
res country_result done
