# Sourced by run.sh (MODE=ssprobe). Why does webOS's screen saver never start on Beanjar 4.4.3, 5 and 6 (it does on
# 10.3.2 after ~150 s)? No app install. tvpowerd's config, then 7 idle minutes with Home in front and 7 with Settings in
# front: power state, and what tvpowerd and the screen saver app log meanwhile.
PW=luna://com.webos.service.tvpower/power
B=$OUT/logs/ssprobe; mkdir -p "$B"
power() { gsh "luna-send -n 1 $PW/getPowerState '{}'" | tr -d '\n' | grep -o -E '"(state|sub state|processing)": *"[^"]*"' | cut -d'"' -f4 | tr '\n' '/'; }
idle() { # $1 name, $2 app to put in front
	gsh "luna-send -n 1 luna://com.webos.applicationManager/launch '{\"id\":\"$2\"}'" >/dev/null; sleep 20
	timeout 60 beanjar screensaver stop tv1 >/dev/null 2>&1; sleep 5
	local n0=$(gsh "wc -l < /var/log/messages" | tail -1 | tr -dc 0-9) t=$(date +%s) first=
	while [ $(( $(date +%s) - t )) -lt 420 ]; do
		p=$(power); echo "t=$(( $(date +%s) - t )) $p fg=$(fg | tail -1)" >> "$B/idle-$1.txt"
		case "$p" in *[Ss]creen*[Ss]aver*) [ -n "$first" ] || first=$(( $(date +%s) - t )) ;; esac
		sleep 30
	done
	res "idle_$1" "first screen saver state: ${first:-never} s; $(tail -n 1 "$B/idle-$1.txt")"
	gsh "tail -n +${n0:-1} /var/log/messages" > "$B/messages-$1.txt"
	res "idle_$1_log" "$(grep -a -i -E 'tvpower|screensaver|screen saver|idle|inactiv' "$B/messages-$1.txt" | grep -a -v -E 'getPowerState|getForegroundApp' | sed -E 's/^[^ ]+ [^ ]+ //' | cut -c1-170 | tail -n 12 | tr '\n' '|' | cut -c1-2200)"
	shot "ssprobe-$1" >/dev/null; }

step ssprobe-config
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
gsh "cat /etc/tvpowerd/tvpowerd.json" > "$B/tvpowerd.json"
res tvpowerd_json_size "$(wc -c < "$B/tvpowerd.json")"
res tvpowerd_screensaver "$(python3 - "$B/tvpowerd.json" <<'EOF'
import json, re, sys
t = open(sys.argv[1]).read()
try:
    d = json.loads(re.sub(r'//.*', '', t))
except Exception as e:
    print("not json:", e, t[:300].replace("\n", " ")); sys.exit()
out = []
def walk(o, path):
    if isinstance(o, dict):
        for k, v in o.items(): walk(v, path + "." + k)
    elif isinstance(o, list):
        for i, v in enumerate(o): walk(v, path + "[%d]" % i)
    elif re.search(r'(?i)saver|idle|timeout|inactiv|timer', path):
        out.append("%s=%s" % (path.lstrip("."), o))
walk(d, "")
print(" ".join(out)[:2000] or "no matching keys; top keys: " + ",".join(d)[:500])
EOF
)"
res tvpowerd_proc "$(gsh 'ps -o pid,args 2>/dev/null | grep -E "[t]vpower" | cut -c1-120' | tr '\n' '|')"
res screensaver_app "$(gsh "ls -d /usr/palm/applications/com.webos.app.screensaver* /usr/palm/applications/com.webos.app.videoads* 2>&1" | tr '\n' ' ')"
case "$(gsh 'head -1 /etc/starfish-release' | tail -1)" in
	*" 7."*) ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
step ssprobe-home
idle home com.webos.app.home
step ssprobe-settings
idle settings com.palm.app.settings
res ssprobe_result done
