# Sourced by run.sh (MODE=issues). Probes for WebOS-Chromium issues:
#   #44 downloads: where the profile and download folder are, a download link and a navigation to a file, what
#       chrome://downloads and browser.log say;
#   #45 screen saver during video: for several kinds of playback (plain mp4, hls.js live, live in a cross-origin
#       iframe, muted video, Web Audio + muted video, a short "ad" video next to the main one) the playstate the
#       launcher's screen saver guard reads; then the live stream in the cross-origin iframe for 4.5 minutes while
#       webOS's power state is polled (screen saver interval 180 s).
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/issues; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
XLIVE=https://raw.githack.com/sarahahzub/beanjar-runner/429a8c698651ab30e4ff04f795819b5d2e84373e/lab/live.html  # a commit, not the branch: githack caches branch files
# a 300 s HLS playlist without EXT-X-ENDLIST (hls.js plays it as live, Infinity duration), started 70 segments before
# its end; made on Oracle with ffmpeg from avsync.mp4 (the Akamai test stream failed to load in Beanjar)
LIVE_SRC=${LAB}hls/live.m3u8
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
J() { timeout ${2:-100} python3 /w/iss.py eval "$1" ${3:-90} 2>&1 | tail -1 | cut -c1-900; }
playstate() { gsh "cat $T/playstate 2>/dev/null || echo none" | tail -1; }
power() { gsh "luna-send -n 1 luna://com.webos.service.tvpower/power/getPowerState '{}'" | grep -o '"state": *"[^"]*"' | head -1 | cut -d'"' -f4; }

step issues-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
res guest_release "$(gsh 'head -1 /etc/starfish-release' | tail -1)"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 45
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 10
gsh "echo --remote-debugging-port=9222 > $T/browser.flags; : > $T/media.opts; chmod 644 $T/browser.flags $T/media.opts; chown \$(stat -c %u $T) $T/browser.flags $T/media.opts"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 20; fwd
cdp_up 150 && res cdp up || res cdp never
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!

# ---- #44 downloads ----
step issues-downloads
CP=$(gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1)
H=$(gsh "tr '\\0' '\\n' < /proc/$CP/environ | sed -n 's/^HOME=//p'" | tail -1)
res dl_home "$H"
gsh "ls -ld $APPDIR $APPDIR/data /media/developer/$ID $H $H/Downloads $H/downloads 2>&1; echo uid \$(awk '/^Uid/{print \$2}' /proc/$CP/status); grep -o '\"download\":{[^}]*}' $H/profile/Default/Preferences; grep -o '\"savefile\":{[^}]*}' $H/profile/Default/Preferences" > "$B/dl-state.txt" 2>&1
res dl_state "$(tr '\n' '|' < "$B/dl-state.txt" | cut -c1-900)"
J "(()=>{const a=document.createElement('a');a.href='dl.bin';a.download='cn-dl-link.bin';document.body.appendChild(a);a.click();return 'clicked'})()" > "$B/dl-click.txt"
sleep 15
res dl_after_link "$(gsh "ls -la $H/Downloads $H/downloads 2>&1; find $H $T /media/developer/$ID -maxdepth 3 -name 'cn-dl*' 2>/dev/null; find $H -maxdepth 3 -name '*.crdownload' 2>/dev/null" | tr '\n' '|' | cut -c1-600)"
timeout 60 python3 /w/iss.py nav "${LAB}dl2.bin" > "$B/dl-nav.txt" 2>&1; sleep 15
res dl_after_nav "$(gsh "ls -la $H/Downloads $H/downloads 2>&1; find $H $T -maxdepth 3 -name 'dl2*' 2>/dev/null" | tr '\n' '|' | cut -c1-600)"
timeout 60 python3 /w/iss.py downloads > "$B/dl-page.txt" 2>&1
res dl_page "$(tail -1 "$B/dl-page.txt" | cut -c1-700)"
shot issues-downloads >/dev/null
res dl_browser_log "$(gsh "grep -a -i -E 'download|select_file|selectfile|file dialog|portal|save' $T/browser.log | cut -c1-200 | tail -n 12" | tr '\n' '|' | cut -c1-1500)"
# a file input: does the browser log anything when a page opens a file chooser
timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1
J "(()=>{const i=document.createElement('input');i.type='file';document.body.appendChild(i);i.click();return 'clicked'})()" > /dev/null; sleep 5
shot issues-filechooser >/dev/null
res filechooser_log "$(gsh "grep -a -i -E 'select_file|selectfile|file dialog|portal|gtk|kde|chooser' $T/browser.log | cut -c1-200 | tail -n 6" | tr '\n' '|' | cut -c1-800)"

# "Ask where to save each file" (download.prompt_for_download) on: Chrome asks the system's file dialog, which
# webOS doesn't have (xdg-desktop-portal over D-Bus). Does the download then fail without a word?
step issues-downloads-prompt
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; sleep 10
P="$H/profile/Default/Preferences"
gsh "grep -q '\"prompt_for_download\"' $P && sed -i 's/\"prompt_for_download\":false/\"prompt_for_download\":true/' $P || { grep -q '\"download\":{' $P && sed -i 's/\"download\":{/\"download\":{\"prompt_for_download\":true,/' $P || sed -i '1s/^{/{\"download\":{\"prompt_for_download\":true},/' $P; }; grep -o '\"download\":{[^}]*}' $P" > "$B/dl-prompt-pref.txt" 2>&1
res dl_prompt_pref "$(tr '\n' '|' < "$B/dl-prompt-pref.txt" | cut -c1-300)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 20; fwd; cdp_up 150
J "(()=>{const a=document.createElement('a');a.href='dl.bin';a.download='cn-dl-prompt.bin';document.body.appendChild(a);a.click();return 'clicked'})()" > /dev/null
sleep 15; shot issues-download-prompt >/dev/null
res dl_prompt_result "$(gsh "find $H $T -maxdepth 3 -name 'cn-dl-prompt*' 2>/dev/null; ls $H/Downloads 2>&1" | tr '\n' '|' | cut -c1-400)"
res dl_prompt_log "$(gsh "grep -a -i -E 'portal|select_file|selectfile|dbus|download' $T/browser.log | cut -c1-200 | tail -n 6" | tr '\n' '|' | cut -c1-900)"
gsh "sed -i 's/\"prompt_for_download\":true/\"prompt_for_download\":false/' $P" >/dev/null
[ -n "${ISS_DL_ONLY:-}" ] && { pkill -f 'ssh .*-L 9222' 2>/dev/null; kill $SSLOOP 2>/dev/null; gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags $T/media.opts" >/dev/null; res issues_result done; return 0; }

# ---- #45 what the screen saver guard sees ----
step issues-playstate
case_run() { # $1 name, $2 JS that starts playback and resolves after ~15 s with a status object
	timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1; sleep 2
	local r=$(J "$2" 120 100)
	sleep 2
	res "ps_$1" "playstate=$(playstate) page=$r"
}
WAIT15="await new Promise(r=>setTimeout(r,15000));"
VID="v=document.createElement('video');v.src='avsync.mp4';v.loop=true;v.style.width='960px';document.body.prepend(v);"
case_run mp4 "(async()=>{const $VID await v.play().catch(e=>0);const t0=v.currentTime;$WAIT15 return {t:+(v.currentTime-t0).toFixed(1),muted:v.muted}})()"
case_run mp4_muted "(async()=>{const $VID v.muted=true;await v.play().catch(e=>0);const t0=v.currentTime;$WAIT15 return {t:+(v.currentTime-t0).toFixed(1),muted:v.muted}})()"
case_run mp4_muted_webaudio "(async()=>{const $VID v.muted=true;await v.play().catch(e=>0);const ac=new AudioContext();const o=ac.createOscillator();const g=ac.createGain();g.gain.value=0.05;o.connect(g).connect(ac.destination);o.start();await ac.resume();const t0=v.currentTime;$WAIT15 return {t:+(v.currentTime-t0).toFixed(1),ac:ac.state}})()"
case_run mp4_with_ad "(async()=>{const $VID await v.play().catch(e=>0);const ad=document.createElement('video');ad.src='avsync.mp4';ad.muted=true;ad.style.width='320px';document.body.appendChild(ad);await ad.play().catch(e=>0);await new Promise(r=>setTimeout(r,5000));ad.pause();ad.remove();const t0=v.currentTime;await new Promise(r=>setTimeout(r,10000));return {t:+(v.currentTime-t0).toFixed(1)}})()"
case_run live_iframe_same "(async()=>{const f=document.createElement('iframe');f.src='live.html?muted=0&sync=70&src='+encodeURIComponent('$LIVE_SRC');f.allow='autoplay; fullscreen';f.style.cssText='width:960px;height:540px';document.body.prepend(f);$WAIT15 const L=f.contentWindow.LIVE;const fv=f.contentDocument.querySelector('video');return {state:L&&L.state,err:L&&L.err,t:fv&&+fv.currentTime.toFixed(1),muted:fv&&fv.muted}})()"
case_run live_iframe_cross "(async()=>{const f=document.createElement('iframe');f.src='$XLIVE?muted=0&sync=70&src='+encodeURIComponent('$LIVE_SRC');f.allow='autoplay; fullscreen';f.style.cssText='width:960px;height:540px';document.body.prepend(f);$WAIT15 return {iframe:f.src.slice(0,60)}})()"
res ps_media_log "$(gsh "grep -a -E 'open codec|screensaver' $T/media.log | cut -c1-120 | tail -n 14" | tr '\n' '|' | cut -c1-1400)"

# ---- #45 the screen saver itself: live in a cross-origin iframe, 4.5 min, no key presses ----
step issues-screensaver
kill $SSLOOP 2>/dev/null
timeout 60 python3 /w/iss.py nav "$LAB" >/dev/null 2>&1; sleep 2
J "(()=>{const f=document.createElement('iframe');f.src='$XLIVE?muted=0&sync=70&src='+encodeURIComponent('$LIVE_SRC');f.allow='autoplay; fullscreen';f.style.cssText='width:1280px;height:720px';document.body.prepend(f);return 'started'})()" >/dev/null
t=$(date +%s)
while [ $(( $(date +%s) - t )) -lt 270 ]; do
	echo "t=$(( $(date +%s) - t )) power=$(power) playstate=$(playstate) fg=$(fg | tail -1)" >> "$B/ss-live.txt"
	sleep 30
done
shot issues-ss-live-4min >/dev/null
res ss_live "$(tr '\n' '|' < "$B/ss-live.txt" | cut -c1-900)"
res ss_live_launcher "$(gsh "grep -a 'screensaver' $T/media.log | sed 's/.*screensaver: //' | cut -c1-110 | tail -n 8" | tr '\n' '|' | cut -c1-900)"

pkill -f 'ssh .*-L 9222' 2>/dev/null
gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'; rm -f $T/browser.flags $T/media.opts" >/dev/null
res issues_result done
