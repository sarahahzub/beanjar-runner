# Sourced by run.sh (MODE=startmem) once the TV has booted (helpers res, step, el, gsh, gsh_in, fg, SSH_ROOT come
# from run.sh). What the browser's first page costs at start (WebOS-Chromium #55: webOS 4.5 TVs close the app, or
# restart, when free memory falls below about 120 MB in the first seconds).
#   ntp     the app started without a URL: Chrome's New Tab page (Google's, as on a TV)
#   blank   about:blank
#   static  a small static start page (lab start.html: a search box and six links, no scripts)
# Per round: browser closed, 25 s to settle, idle MemAvailable, start, then every 0.5 s for 60 s inside the guest:
# MemAvailable, the summed RSS of the browser's processes, their number and the renderers among them. Rounds rotate
# the variants (3 each) after an uncounted first start that makes the profile.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
B=$OUT/logs/startmem; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
SM_S=${SM_S:-60}
res app_id "$ID"
gsh true >/dev/null

step startmem-prep
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
res guest_mem "$(gsh "grep -E 'MemTotal|SwapTotal' /proc/meminfo | tr -s ' ' | tr '\\n' ' '" | tail -1)"
res guest_swaps "$(gsh "tail -n +2 /proc/swaps | tr -s ' ' | tr '\\n' '|'" | tail -1)"
res static_page "$(curl -s -m 20 -o /dev/null -w '%{http_code} %{size_download} B' "${LAB}start.html")"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
t=$(date +%s); timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1
res install "rc=$? s=$(( $(date +%s) - t )) $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' /media/developer/apps/usr/palm/applications/$ID/appinfo.json" | tail -1)"
# LG's first-use overlay starts about 5 min after a fresh firmware boots and takes the front: let it pass first
while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done

# the sampler, inside the guest: one line per 0.5 s, "ms avail_kb rss_kb procs renderers"
gsh_in "cat > /tmp/sm.sh && chmod 755 /tmp/sm.sh" <<EOF
#!/bin/sh
end=\$(( \$(cut -d. -f1 /proc/uptime) + \$1 ))
while [ \$(cut -d. -f1 /proc/uptime) -lt \$end ]; do
	ms=\$(awk '{printf "%d", \$1*1000}' /proc/uptime); av=\$(awk '/^MemAvailable/{print \$2}' /proc/meminfo)
	rss=0; n=0; r=0
	for p in \$(pgrep -f '$ID/[b]rowser/chrome'); do
		k=\$(awk '/^VmRSS/{print \$2}' /proc/\$p/status 2>/dev/null); [ -n "\$k" ] || continue
		rss=\$((rss + k)); n=\$((n + 1))
		tr '\\0' ' ' < /proc/\$p/cmdline 2>/dev/null | grep -q -- '--type=renderer' && r=\$((r + 1))
	done
	echo "\$ms \$av \$rss \$n \$r"
	sleep 0.5 2>/dev/null || usleep 500000
done
EOF
gsh "ls -l /tmp/sm.sh" > "$B/sampler.txt"

running() { gsh "pgrep -f '$ID/[b]rowser/chrome --' >/dev/null && echo yes || echo no" | tail -1; }
stop_app() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null
	local t=$(date +%s); while [ "$(running)" = yes ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done
	gsh "pkill -9 -f '$ID/[b]rowser/chrome'" >/dev/null; sleep 3; }
launch() { # $1 variant
	case $1 in
		ntp) gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" ;;
		blank) gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"about:blank\"}}'" ;;
		static) gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"${LAB}start.html\"}}'" ;;
	esac >/dev/null; }

step startmem-warmup
stop_app; launch ntp; sleep 60; res warmup "fg=$(fg | tail -1) running=$(running)"; stop_app

echo -e "round\tvariant\tidle_mb\tmin_mb\tdrop_mb\tmin_at_s\trss_peak_mb\tprocs_peak\trenderers_peak\tfg_end\tgone" > "$B/rounds.tsv"
n=0
for v in ntp blank static static blank ntp ntp blank static; do
	n=$((n + 1)); step "startmem-round $n ($v)"
	stop_app; sleep 25
	idle=$(gsh "for i in 1 2 3 4 5; do awk '/^MemAvailable/{print \$2}' /proc/meminfo; sleep 1; done" | awk '{s+=$1; c++} END{printf "%d", s/c/1024}')
	gsh "nohup /tmp/sm.sh $SM_S > /tmp/sm.out 2>&1 < /dev/null &" >/dev/null
	launch $v
	sleep $((SM_S + 3))
	f=$(fg | tail -1)
	gsh "cat /tmp/sm.out" > "$B/samples-$n-$v.txt"
	line=$(python3 - "$B/samples-$n-$v.txt" "$idle" <<'PY'
import sys
rows=[l.split() for l in open(sys.argv[1]) if len(l.split())==5]
idle=int(sys.argv[2])
if not rows: print("-\t-\t-\t-\t-\t-\t-"); raise SystemExit
t0=int(rows[0][0]); av=[int(r[1])//1024 for r in rows]
i=min(range(len(av)),key=lambda k:av[k])
started=[r for r in rows if int(r[3])>0]
gone="yes" if started and int(rows[-1][3])==0 else "no"
print(f"{min(av)}\t{idle-min(av)}\t{(int(rows[i][0])-t0)/1000:.1f}\t{max(int(r[2]) for r in rows)//1024}\t{max(int(r[3]) for r in rows)}\t{max(int(r[4]) for r in rows)}\t{gone}")
PY
)
	set -- $line
	echo -e "$n\t$v\t$idle\t$1\t$2\t$3\t$4\t$5\t$6\t$f\t$7" >> "$B/rounds.tsv"
	res round_$n "$v idle=${idle}MB min=${1}MB drop=${2}MB at=${3}s rss_peak=${4}MB procs=$5 renderers=$6 fg=$f gone=$7"
done
stop_app
kill $SSLOOP 2>/dev/null
res startmem_summary "$(python3 - "$B/rounds.tsv" <<'PY'
import csv, statistics, sys
rows=[r for r in csv.DictReader(open(sys.argv[1]),delimiter="\t") if r["drop_mb"] not in ("-","")]
out=[]
for v in ("ntp","blank","static"):
    rs=[r for r in rows if r["variant"]==v]
    if not rs: out.append(f"{v}: n/a"); continue
    m=lambda k: statistics.median(float(r[k]) for r in rs)
    out.append(f"{v}: drop {m('drop_mb'):g} MB (" + ",".join(r["drop_mb"] for r in rs) + f"), rss {m('rss_peak_mb'):g} MB, procs {m('procs_peak'):g}, renderers {m('renderers_peak'):g}, gone {sum(r['gone']=='yes' for r in rs)}/{len(rs)}")
print(" | ".join(out))
PY
)"
