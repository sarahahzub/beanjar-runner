# Sourced by run.sh (MODE=perfab) once the TV has booted (helpers res, step, el, gsh, gsh_in, shot, fg, press,
# SSH_ROOT come from run.sh). Speed A/B of two builds of the browser on one VM, for #43/#49 (PGO).
#   B = /w/brave.ipk (the build under test, installed with ares-install)
#   A = /w/base.ipk  (the previous build: only its browser/ folder is copied next to B's)
# Both builds have the same files; only the browser/ folder's contents differ (chrome, crashpad, EGL/GLES stubs, V8
# snapshot). Each round renames the wanted browser/ folder into place, so both run with the same launcher, profile,
# flags and HTTP cache. Round order A B B A, repeated while time is left (PERF_END_S after run.sh's start).
# Per round: micro JS/DOM timings (3 runs, in the page through CDP), then Speedometer 3.1 (browserbench.org,
# PERF_ITER iterations), with the summed RSS of the browser's processes sampled every 30 s, the foreground app and
# the page's visibility (a round where the browser lost the front is marked, not counted).
# Beanjar runs the TV's ARM programs under qemu-user (TCG): absolute numbers mean nothing for a TV, and code-layout
# effects of PGO are mostly lost in translation. Only the ratio between the builds is of interest.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/perfab; mkdir -p "$B"
SP=${PERF_SP:-https://browserbench.org/Speedometer3.1/}
PERF_ITER=${PERF_ITER:-1}
PERF_END_S=${PERF_END_S:-19500}
SP_MAX_S=${SP_MAX_S:-3000}
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res app_id "$ID"
gsh true >/dev/null
gshx() { timeout "${2:-1200}" ${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ConnectTimeout=10 } "$1" 2>&1; }  # long, stdin passed
procs() { gsh "for p in /proc/[0-9]*; do tr '\\0' ' ' < \$p/cmdline 2>/dev/null | grep -q '[$(echo ${ID:0:1})]${ID:1}/browser/chrome' && echo \${p#/proc/}; done" | grep -E '^[0-9]+$' | tr '\n' ' '; }
rss_mb() { local p; p=$(procs); [ -n "$p" ] || { echo 0; return; }
	gsh "for p in $p; do grep -s VmRSS /proc/\$p/status; done" | awk '/VmRSS/{s+=$2} END{print int(s/1024)}'; }
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 3; done; return 1; }
X() { CDP_MATCH="$1" timeout "${3:-90}" python3 /w/cdp.py eval "$2" 2>/dev/null; }   # page whose URL has $1
stop_app() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null
	local t=$(date +%s); while [ -n "$(procs)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done
	local p=$(procs); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 6; }
active() { gsh "stat -c %s $APPDIR/browser/chrome" | tail -1 | tr -dc 0-9; }
set_build() { # $1 A|B: rename that build's browser/ folder into place
	local want=$1 cur
	cur=$(active); [ "$cur" = "$SZ_A" ] && cur=A || { [ "$cur" = "$SZ_B" ] && cur=B || cur=?; }
	if [ "$cur" != "$want" ]; then
		gsh "mv $APPDIR/browser $APPDIR/.ab$cur/browser && mv $APPDIR/.ab$want/browser $APPDIR/browser" >/dev/null
	fi
	cur=$(active); { [ $want = A ] && [ "$cur" = "$SZ_A" ]; } || { [ $want = B ] && [ "$cur" = "$SZ_B" ]; }
}
MICRO='(()=>{function fib(n){return n<2?n:fib(n-1)+fib(n-2)}const r={};let a=performance.now();fib(25);r.fib=Math.round(performance.now()-a);
a=performance.now();const x=[];for(let i=0;i<200000;i++)x.push(Math.random());x.sort((p,q)=>p-q);r.sort=Math.round(performance.now()-a);
a=performance.now();let s="";for(let i=0;i<200000;i++)s+=i;r.str=Math.round(performance.now()-a);
a=performance.now();const o=[];for(let i=0;i<20000;i++)o.push({i,s:"v"+i,a:[i,i+1]});const j=JSON.stringify(o);JSON.parse(j);r.json=Math.round(performance.now()-a);
a=performance.now();const d=document.createElement("div");for(let i=0;i<2000;i++){const e=document.createElement("span");e.textContent=i;d.appendChild(e)}
document.body.appendChild(d);d.offsetHeight;d.remove();r.dom=Math.round(performance.now()-a);return JSON.stringify(r)})()'
jv() { python3 -c 'import json,sys
v=sys.stdin.read().strip()
try:
  v=json.loads(v)
  if isinstance(v,str): v=json.loads(v)
  print(" ".join(f"{k}:{v[k]}" for k in v) if isinstance(v,dict) else v)
except Exception: print("err:"+v[:80].replace(" ","_"))'; }

step perfab-prep
(timeout 21000 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
res guest_mem "$(gsh "grep -E 'MemTotal|MemAvailable|SwapTotal' /proc/meminfo | tr -s ' ' | tr '\\n' ' '" | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
t=$(date +%s); timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1
res install "rc=$? s=$(( $(date +%s) - t )) $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res version_B "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
SZ_B=$(active)
mkdir -p /tmp/abA && (cd /tmp/abA && ar p /w/base.ipk data.tar.gz | tar xzf - "./usr/palm/applications/$ID/browser" 2>/dev/null || ar p /w/base.ipk data.tar.gz | tar xzf - "usr/palm/applications/$ID/browser")
SRC_A=/tmp/abA/usr/palm/applications/$ID
SZ_A=$(stat -c %s "$SRC_A/browser/chrome" 2>/dev/null)
res base_version "$(ar p /w/base.ipk control.tar.gz | tar xzOf - ./control 2>/dev/null | sed -n 's/^Version: //p')"
res chrome_size "A=$SZ_A B=$SZ_B"
res disk_before "$(gsh "df -k /media/developer | tail -1" | tail -1 | tr -s ' ')"
OWN=$(gsh "stat -c %u:%g $APPDIR/browser/chrome" | tail -1)
t=$(date +%s)
tar -C "$SRC_A" -cf - browser | gshx "mkdir -p $APPDIR/.abA $APPDIR/.abB && tar -xf - -C $APPDIR/.abA && chown -R $OWN $APPDIR/.abA && chmod a+rx $APPDIR/.abA/browser && echo copied" > "$B/copyA.txt"
res copy_A "s=$(( $(date +%s) - t )) $(tail -1 "$B/copyA.txt") size=$(gsh "stat -c %s $APPDIR/.abA/browser/chrome" | tail -1)"
rm -rf /tmp/abA
[ -n "$SZ_A" ] && [ -n "$SZ_B" ] && [ "$SZ_A" != "$SZ_B" ] && [ "$(tail -1 "$B/copyA.txt")" = copied ] || {
	res perfab_result "setup failed (A=$SZ_A B=$SZ_B)"; kill $SSLOOP 2>/dev/null; return 0; }
# LG's first-use overlay starts about 5 min after a fresh firmware boots and takes the front: let it pass first
# (not on webOS 7: its SSH stopped answering during this wait, sv.sh 2026-12-01)
case "$(gsh 'head -1 /etc/starfish-release' | tail -1)" in
	*" 7."*) res firstuse_wait skipped ;;
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac

launch_on() { # $1 URL: start the browser with the debug port; 0 when the page answers
	stop_app
	# $T is made by the app's first start (made by root, the app's own user couldn't write it: launch.sh)
	gsh "[ -d $T ] && printf '%s\n' --remote-debugging-port=9222 > $T/browser.flags && chmod 644 $T/browser.flags && chown \$(stat -c %u $T) $T/browser.flags; true" >/dev/null
	gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$1\"}}'" > /dev/null
	sleep 15; fwd; cdp_up 240 || return 1
	local n=0; while [ $n -lt 40 ]; do
		[ "$(X browserbench 'document.readyState')" = '"complete"' ] && return 0; sleep 5; n=$((n + 1)); done; return 1; }

# warm-up (not counted): B, first start makes the profile and caches Speedometer's files
step perfab-warmup
set_build B
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$SP\"}}'" >/dev/null; sleep 60
res first_start "fg=$(fg | tail -1) chrome=[$(procs)] tmpdir=$(gsh "stat -c %U $T" | tail -1)"
launch_on "$SP"; res warmup "page=$? micro=$(X browserbench "$MICRO" | jv)"

echo -e "round\tbuild\tsp\tsp_s\tfib\tsort\tstr\tjson\tdom\trss_peak_mb\trss_end_mb\tvalid\tnote" > "$B/rounds.tsv"
ORDER="A B B A A B B A A B B A A B B A"
n=0; last=0
for b in $ORDER; do
	[ $last -gt 0 ] && [ $(( $(el) + last * 115 / 100 )) -gt "$PERF_END_S" ] && { res perfab_stop "time: el=$(el)s, last round ${last}s"; break; }
	[ $last -eq 0 ] && [ $(( $(el) + 600 )) -gt "$PERF_END_S" ] && { res perfab_stop "no time for one round: el=$(el)s"; break; }
	n=$((n + 1)); r0=$(date +%s)
	step "perfab-round $n ($b)"
	stop_app
	set_build $b || { res round_$n "build=$b swap failed (active=$(active))"; break; }
	note=""; valid=1
	launch_on "$SP" || { note="no page"; valid=0; }
	pid=$(procs | awk '{print $1}')
	m=""; for k in 1 2 3; do m="$m|$(X browserbench "$MICRO" | jv)"; done
	# median of the 3 micro runs per item
	med=$(echo "$m" | python3 -c 'import sys,statistics
runs=[dict(kv.split(":") for kv in p.split()) for p in sys.stdin.read().strip().strip("|").split("|") if ":" in p and "err" not in p]
ks=["fib","sort","str","json","dom"]; print("\t".join(str(int(statistics.median(float(r[k]) for r in runs))) if runs else "-" for k in ks))' 2>/dev/null)
	[ -n "$med" ] || med="-	-	-	-	-"
	echo "$m" >> "$B/micro-raw.txt"
	X browserbench "location.href='${SP}?startAutomatically&iterationCount=$PERF_ITER';1" >/dev/null
	t=$(date +%s); peak=0; score=""; rss=0
	while [ $(( $(date +%s) - t )) -lt "$SP_MAX_S" ] && [ $(( $(el) + 60 )) -lt "$PERF_END_S" ]; do
		sleep 30
		score=$(X browserbench "(document.querySelector('#result-number')||{}).textContent||''" 30 | tr -d '"')
		rss=$(rss_mb); [ "$rss" -gt "$peak" ] 2>/dev/null && peak=$rss
		f=$(fg | tail -1); vis=$(X browserbench 'document.visibilityState' 20 | tr -d '"')
		echo "round=$n build=$b t=$(( $(date +%s) - t )) score=[$score] rss=$rss fg=$f vis=$vis" >> "$B/timeline.txt"
		[ -z "$f" ] || [ "$f" = "$ID" ] || { valid=0; note="${note:+$note,}fg=$f"; }
		[ -z "$vis" ] || [ "$vis" = visible ] || { valid=0; note="${note:+$note,}vis=$vis"; }
		[ -n "$(procs)" ] || { valid=0; note="${note:+$note,}chrome gone"; break; }
		echo "$score" | grep -q -E '^[0-9]+(\.[0-9]+)?$' && break
	done
	sp_s=$(( $(date +%s) - t ))
	echo "$score" | grep -q -E '^[0-9]+(\.[0-9]+)?$' || { valid=0; note="${note:+$note,}no score"; score=-; }
	[ "$(procs | awk '{print $1}')" = "$pid" ] || { valid=0; note="${note:+$note,}pid changed"; }
	note=$(echo "$note" | tr ',' '\n' | sort -u | tr '\n' ',' | sed 's/,$//')
	echo -e "$n\t$b\t$score\t$sp_s\t$med\t$peak\t$rss\t$valid\t${note:--}" >> "$B/rounds.tsv"
	res round_$n "build=$b sp=$score sp_s=$sp_s micro=[$(echo "$med" | tr '\t' ' ')] rss_peak_mb=$peak valid=$valid ${note:+note=$note}"
	[ $n = 1 ] && shot perfab-round1 >/dev/null
	last=$(( $(date +%s) - r0 ))
done
stop_app
shot perfab-end >/dev/null
gsh "grep -a -c 'cn-mem:' $T/browser.log 2>/dev/null; grep -a -E 'cn-mem:' $T/browser.log 2>/dev/null | tail -n 5" > "$B/cnmem.txt"
res cnmem "$(tr '\n' ' ' < "$B/cnmem.txt" | cut -c1-400)"
res crash_lines "$(gsh "grep -a -c -E 'SIGSEGV|Received signal|crashpad' $T/browser.log 2>/dev/null" | tail -1)"
gsh "rm -rf $APPDIR/.abA $APPDIR/.abB" >/dev/null   # leave B (the IPK as installed) in place
kill $SSLOOP 2>/dev/null
# summary: valid rounds only; medians per build and B/A ratios (Speedometer: higher is better; micro and RSS: lower)
res perfab_summary "$(python3 - "$B/rounds.tsv" <<'EOF'
import csv, statistics, sys
rows = [r for r in csv.DictReader(open(sys.argv[1]), delimiter="\t") if r["valid"] == "1"]
out = []
for k in ["sp", "fib", "sort", "str", "json", "dom", "rss_peak_mb"]:
    v = {b: [float(r[k]) for r in rows if r["build"] == b and r[k] not in ("-", "")] for b in "AB"}
    if not v["A"] or not v["B"]:
        out.append(f"{k}: n/a"); continue
    a, b = statistics.median(v["A"]), statistics.median(v["B"])
    rng = lambda x: f"{min(x):g}-{max(x):g}"
    out.append(f"{k}: A {a:g} ({rng(v['A'])}, n={len(v['A'])}) B {b:g} ({rng(v['B'])}, n={len(v['B'])}) B/A {b / a:.3f}" if a else f"{k}: A 0")
print(" | ".join(out))
EOF
)"
res perfab_result "rounds=$n valid=$(awk -F'\t' 'NR>1 && $12==1' "$B/rounds.tsv" | wc -l)"
