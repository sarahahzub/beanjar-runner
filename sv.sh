# Sourced by run.sh (MODE=saveas) once the TV has booted (helpers res, step, gsh, gsh_in, shot, fg come from run.sh).
# WebOS-Chromium #44, patch 0074: every way Chrome saves a file, now without a file dialog on webOS.
#   plain     a link download that asks nothing: lands in Downloads, as before
#   saveas    chrome.downloads.download({saveAs:true}) from a test extension, Chrome's "Save link as" path (also
#             Save image as, a PDF's download button): lands in Downloads; the same name again gets " (1)"
#   pickers   a site's showSaveFilePicker() rejects with AbortError, <input type=file> does nothing, no crash
#   savepage  Ctrl+S on the lab page ("Save page as") from a virtual USB keyboard (vkbd/, uinput): <title>.html
#             and its _files folder in Downloads; again " (1)". DevTools key events never reach Chrome's shortcuts
#   ro        Downloads not writable: where the download goes, or the error it ends with
#   full      the disk full: the download fails with FILE_NO_SPACE; after freeing space, Resume completes it
#   pref      "Ask where to save each file" on: a link download and two extension downloads of one name (" (1)").
#             (A second link download from the same page waits for Chrome's "download multiple files" permission.)
#   stray     no file the tests made lands outside Downloads
# Builds before 1.1.22 cancel saveas, savepage, the resume after full, and pref without a word.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/saveas; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
EXTDIR=/media/developer/temp/svext
EID=$(python3 -c "import hashlib,sys;print(''.join(chr(97+int(c,16)) for c in hashlib.sha256(sys.argv[1].encode()).hexdigest()[:32]))" "$EXTDIR")
res app_id "$ID"; res ext_id "$EID"
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
J() { timeout ${2:-100} python3 /w/iss.py eval "$1" ${3:-90} 2>&1 | tail -1 | cut -c1-700; }   # in the lab tab
X() { timeout ${2:-120} python3 /w/sv.py ext "$EID" "$1" ${3:-90} 2>&1 | tail -1 | cut -c1-700; }   # in the test extension
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
launch() { # $1 name. Launches with the lab page; once more if no browser came up within 60 s
	local n t
	for n in 1 2; do
		gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >> "$B/launch-$1.txt"
		t=$(date +%s); while [ -z "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 60 ]; do sleep 5; done
		[ -n "$(cpid)" ] && break
		res "launch_$1_try$n" "no browser after 60 s, front $(fg | tail -1), $(gsh "tail -n 3 $T/browser.log $T/start-check.log 2>/dev/null" | tr '\n' ' ' | cut -c1-300)"
	done
	sleep 15; fwd
	cdp_up 150 && res "cdp_$1" up || res "cdp_$1" never; sleep 5; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
ls_dl() { gsh "cd '$DL' 2>/dev/null && for f in *; do [ -e \"\$f\" ] || continue; if [ -d \"\$f\" ]; then echo \"\$f/ (dir, \$(ls \"\$f\" | wc -l) files)\"; else echo \"\$f \$(stat -c %s \"\$f\")\"; fi; done" | tr '\n' '|' | cut -c1-900; }
alive() { local p=$(cpid); [ "$p" = "$1" ] && echo "same pid $p" || echo "CHANGED: was $1, now ${p:-none}"; }

step saveas-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 50
TVT=$(gsh "for p in /proc/[0-9]*; do tr '\\0' '\\n' < \$p/cmdline 2>/dev/null | grep -m1 '^--load-extension=' ; done" | grep -m1 '^--load-extension=' | sed 's/^--load-extension=//')
CP=$(cpid)
H=$(gsh "tr '\\0' '\\n' < /proc/$CP/environ | sed -n 's/^HOME=//p'" | tail -1)
DL=$H/Downloads
P=$(gsh "find $H -maxdepth 4 -path '*profile/Default/Preferences' 2>/dev/null | head -1" | grep ^/ | head -1)
res tvtools_path "${TVT:-not found}"; res home "$H"; res prefs "${P:-none}"
close
tar -C /w/svext -cf - . | gsh_in "exec cat > /tmp/svext.tar" >/dev/null
gsh_in "cat > /tmp/vkbd && chmod 755 /tmp/vkbd" < /w/vkbd/vkbd >/dev/null
gsh "rm -rf $EXTDIR && mkdir -p $EXTDIR && tar -xf /tmp/svext.tar -C $EXTDIR && chmod -R a+rX /media/developer/temp && ls $EXTDIR" > "$B/extdir.txt"
gsh "printf '%s\n' --remote-debugging-port=9222 '--load-extension=$TVT,$EXTDIR' > $T/browser.flags; : > $T/media.opts; chmod 644 $T/browser.flags $T/media.opts; chown \$(stat -c %u $T) $T/browser.flags $T/media.opts; cat $T/browser.flags" > "$B/flags.txt"
res flags "$(tr '\n' ' ' < "$B/flags.txt")"
# LG's first-use overlay starts about 5 min after a fresh firmware boots and takes the front: let it pass first
while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done
launch 1
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!
P1=$(cpid); res chrome_pid_1 "$P1"
res ext_page "$(X "typeof chrome.downloads" 60)"
res dl_before "$(ls_dl)"

step saveas-plain
J "(()=>{const a=document.createElement('a');a.href='dl.bin';a.download='cn-plain.bin';document.body.appendChild(a);a.click();return 'clicked'})()" >/dev/null
sleep 12
res plain "$(gsh "stat -c %s '$DL/cn-plain.bin' 2>&1" | tail -1)"

step saveas-saveas
res saveas_1 "$(X "dl('${LAB}dl.bin','cn-saveas.bin',true)")"
res saveas_2 "$(X "dl('${LAB}dl.bin','cn-saveas.bin',true)")"
shot saveas-after-saveas >/dev/null

step saveas-pickers
res picker_save "$(J "(async()=>{try{await window.showSaveFilePicker({suggestedName:'cn-site.txt'});return 'opened'}catch(e){return e.name+': '+e.message}})()" 60 40)"
res picker_open "$(J "(async()=>{try{await window.showOpenFilePicker();return 'opened'}catch(e){return e.name+': '+e.message}})()" 60 40)"
res picker_input "$(J "(()=>{const i=document.createElement('input');i.type='file';document.body.appendChild(i);i.click();return 'clicked'})()")"
sleep 5
res pickers_alive "$(alive "$P1")"

step saveas-savepage
# Ctrl+S three ways: QEMU's keyboard (QMP send-key, a USB keyboard to the guest like Beanjar's VNC keyboard), then
# vkbd (uinput). DevTools key events can't reach Chrome's shortcuts on Linux (no native event). A key logger on
# the page shows which keys arrive there.
timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1; sleep 3
timeout 60 python3 /w/sv.py savepage cnlab >/dev/null 2>&1   # brings the lab tab to the front
J "(()=>{window.KEYS=[];addEventListener('keydown',e=>KEYS.push((e.ctrlKey?'C-':'')+e.key),true);return 'logging'})()" >/dev/null
res savepage_front "$(fg | tail -1)"
res qemu_usb "$(qmp '{"execute":"human-monitor-command","arguments":{"command-line":"info usb"}}' 2>&1 | tr '\n' ' ' | cut -c1-300)"
qkey() { qmp "{\"execute\":\"send-key\",\"arguments\":{\"keys\":[{\"type\":\"qcode\",\"data\":\"ctrl\"},{\"type\":\"qcode\",\"data\":\"$1\"}],\"hold-time\":150}}" 2>&1 | tail -1 | cut -c1-120; }
TABS0=$(curl -s -m 5 http://127.0.0.1:9222/json/list | grep -c '"type": "page"')
res savepage_qmp_1 "$(qkey s)"
sleep 20
res savepage_1 "$(ls_dl)"
res savepage_keys_1 "$(J "JSON.stringify(window.KEYS)")"
res savepage_qmp_2 "$(qkey s)"
sleep 20
res savepage_2 "$(ls_dl)"
res shortcut_probe_qmp "$(qkey t); pages $TABS0 -> $(curl -s -m 5 http://127.0.0.1:9222/json/list | grep -c '"type": "page"')"
res savepage_vkbd "$(gsh "/tmp/vkbd ctrl+s 4" | tr '\n' ' ')"
sleep 20
res savepage_3 "$(ls_dl)"
res savepage_keys_all "$(J "JSON.stringify(window.KEYS)")"
for t in $(curl -s -m 5 http://127.0.0.1:9222/json/list | python3 -c 'import json,sys;[print(t["id"]) for t in json.load(sys.stdin) if t.get("type")=="page" and "newtab" in t.get("url","")]' 2>/dev/null); do curl -s -m 5 "http://127.0.0.1:9222/json/close/$t" >/dev/null; done
res savepage_alive "$(alive "$P1")"
shot saveas-after-savepage >/dev/null

step saveas-readonly
O=$(gsh "stat -c '%u:%g %a' '$DL'" | tail -1)
gsh "chown 0:0 '$DL' && chmod 555 '$DL'" >/dev/null
res ro "$(X "dl('${LAB}dl.bin','cn-ro.bin',true,20000)")"
res ro_where "$(gsh "find $H /media/developer/temp -maxdepth 3 -name 'cn-ro*' 2>/dev/null" | tr '\n' ' ' | cut -c1-300)"
gsh "chown ${O%% *} '$DL' && chmod ${O##* } '$DL' && stat -c '%u:%g %a' '$DL'" > "$B/ro-restore.txt"
res ro_restored "$(tail -1 "$B/ro-restore.txt") (was $O)"

step saveas-full
F=$H/.cn-filler
AV=$(gsh "df -k '$DL' | tail -1" | tail -1 | awk '{print $(NF-2)}' | tr -dc 0-9)   # Available (df may wrap lines)
res full_free_kb "${AV:-unknown}"
if [ -n "$AV" ] && [ "$AV" -gt 6000 ] && [ "$AV" -lt 12000000 ]; then
	N=$((AV - 2500))   # leave 2.5 MB: the 5 MB test file doesn't fit
	gshl "fallocate -l ${N}k '$F' 2>/dev/null || dd if=/dev/zero of='$F' bs=1024k count=$((N / 1024)) 2>/dev/null; sync; df -k '$DL' | tail -1" > "$B/full-df.txt"
	res full_df "$(tail -1 "$B/full-df.txt")"
	R1=$(X "dl('${LAB}dl5m.bin','cn-full.bin',false,60000)" 120 100)
	res full_1 "$R1"
	gsh "rm -f '$F'; sync" >/dev/null
	FID=$(echo "$R1" | python3 -c 'import json,sys;print(json.loads(sys.stdin.read()).get("id",""))' 2>/dev/null)
	if [ -n "$FID" ]; then res full_2 "$(X "resume($FID,60000)" 120 100)"; fi
	res full_size "$(gsh "stat -c %s '$DL/cn-full.bin' 2>&1" | tail -1)"
else
	res full "skipped: free ${AV:-unknown} KB"
fi
gsh "rm -f '$F'" >/dev/null
res full_alive "$(alive "$P1")"

step saveas-pref
res log_1 "$(gsh "grep -a 'cn-dl:' $T/browser.log | cut -c1-160 | tail -n 12" | tr '\n' '|' | cut -c1-1200)"
res crash_1 "$(gsh "grep -a -c -E 'Received signal|Check failed|FATAL|fatal signal' $T/browser.log $T/media.log" | tr '\n' ' ')"
close
gsh "grep -q '\"prompt_for_download\"' '$P' && sed -i 's/\"prompt_for_download\":false/\"prompt_for_download\":true/' '$P' || { grep -q '\"download\":{' '$P' && sed -i 's/\"download\":{/\"download\":{\"prompt_for_download\":true,/' '$P' || sed -i '1s/^{/{\"download\":{\"prompt_for_download\":true},/' '$P'; }; grep -o '\"download\":{[^}]*}' '$P'" > "$B/pref.txt" 2>&1
res pref_set "$(tr '\n' '|' < "$B/pref.txt" | cut -c1-300)"
launch 2
P2=$(cpid); res chrome_pid_2 "$P2"
J "(()=>{const a=document.createElement('a');a.href='dl.bin';a.download='cn-pref.bin';document.body.appendChild(a);a.click();return 'clicked'})()" >/dev/null
sleep 12
res pref_link "$(gsh "stat -c %s '$DL/cn-pref.bin' 2>&1" | tail -1)"
res pref_ext_1 "$(X "dl('${LAB}dl.bin','cn-pref-ext.bin',false)")"
res pref_ext_2 "$(X "dl('${LAB}dl.bin','cn-pref-ext.bin',false)")"
res pref_alive "$(alive "$P2")"
res downloads_all "$(X "find({}).then(a=>a.map(d=>[d.file.split('/').pop(),d.state,d.error].join(' ')))" | cut -c1-900)"
res log_2 "$(gsh "grep -a 'cn-dl:' $T/browser.log | cut -c1-160 | tail -n 8" | tr '\n' '|' | cut -c1-900)"
res crash_2 "$(gsh "grep -a -c -E 'Received signal|Check failed|FATAL|fatal signal' $T/browser.log $T/media.log" | tr '\n' ' ')"
res dl_after "$(ls_dl)"
res stray "$(gsh "cd '$H' && ls -1p | grep -v / | grep -v -x -E 'mem.json|lastlog.*|.*\\.txt|.*\\.json|.*\\.log'" | tr '\n' ' ' | cut -c1-300)"
shot saveas-end >/dev/null

kill $SSLOOP 2>/dev/null
pkill -f 'ssh .*-L 9222' 2>/dev/null
close
gsh "sed -i 's/\"prompt_for_download\":true/\"prompt_for_download\":false/' '$P'; rm -f $T/browser.flags $T/media.opts '$F'; rm -rf $EXTDIR" >/dev/null
res saveas_result done
