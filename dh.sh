# Sourced by run.sh (MODE=dolbyhdr) once the TV has booted (helpers res, step, gsh, shot, fg come from run.sh).
# WebOS-Chromium #51, patches 0076 (Dolby Digital / Dolby Digital Plus to the TV's decoder) and 0077 (HDR video).
# Three browser starts, each with its own media.opts:
#   def    nothing set: what run.sh and the launcher decide on this firmware (webOS's tv.model.supportHDR, the
#          compressed audio codecs offered), what pages are told (isTypeSupported, canPlayType, media queries,
#          mediaCapabilities), and playback of Dolby 5.1 clips (MP4, MKV, MSE) and HDR clips (VP9 profile 2 PQ/HLG,
#          HEVC Main 10 PQ): does the clip play, and what the launcher logged (AUDIOCFG, the BUFFERSTREAM load,
#          the first audio feeds, setHdrInfo)
#   hdron  media.opts hdr=on: HDR on without asking the TV (Beanjar's firmware may not call itself an HDR model)
#   off    media.opts "dolby=off hdr=off": everything as in 1.1.26 (no Dolby or HDR offered; a Dolby-only file plays
#          without sound instead of failing)
# Beanjar has no sound and no real decoder: this checks the plumbing (messages, load JSON, LG's answers), not what a
# sound bar or panel does.
LS=luna://com.webos.applicationManager
ID=$(ar p /w/brave.ipk data.tar.gz | tar tzf - | sed -n 's#^\(\./\)\{0,1\}usr/palm/applications/\([^/]*\)/appinfo.json$#\2#p' | head -1)
T=/tmp/$ID
B=$OUT/logs/dolbyhdr; mkdir -p "$B"
LAB=${LAB_URL:-https://zora.tail662e72.ts.net/webapp/cnlab/}
fwd() { pkill -f 'ssh .*-L 9222' 2>/dev/null; sleep 1
	(${SSH_ROOT/ssh /ssh -o BatchMode=yes -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -N -L 9222:127.0.0.1:9222 } > "$B/fwd.log" 2>&1 &); sleep 4; }
cdp_up() { local t=$(date +%s); while [ $(( $(date +%s) - t )) -lt $1 ]; do
	curl -s -m 3 http://127.0.0.1:9222/json/version >/dev/null 2>&1 && return 0; fwd >/dev/null 2>&1; sleep 2; done; return 1; }
J() { timeout ${2:-100} python3 /w/iss.py eval "$1" ${3:-90} 2>&1 | tail -1 | cut -c1-1400; }
cpid() { gsh "pgrep -o -f '$ID/browser/chrome --'" | tail -1 | tr -dc 0-9; }
close() { gsh "luna-send -n 1 $LS/closeByAppId '{\"id\":\"$ID\"}'" >/dev/null; local t=$(date +%s)
	while [ -n "$(cpid)" ] && [ $(( $(date +%s) - t )) -lt 40 ]; do sleep 3; done; local p=$(cpid); [ -n "$p" ] && gsh "kill -9 $p" >/dev/null; sleep 8; }
start() { # $1 run name, $2 media.opts
	close
	gsh "echo --remote-debugging-port=9222 > $T/browser.flags; printf '%s\n' '$2' > $T/media.opts; chmod 644 $T/browser.flags $T/media.opts; chown \$(stat -c %u $T) $T/browser.flags $T/media.opts"
	gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\",\"params\":{\"target\":\"$LAB\"}}'" >/dev/null; sleep 25; fwd
	cdp_up 150 && res "cdp_$1" up || res "cdp_$1" never
	local p=$(cpid)
	res "env_$1" "$(gsh "tr '\\0' '\\n' < /proc/$p/environ | grep -E '^CN_(TV_HDR|MEDIA_HDR|MEDIA_ES_AUDIO|NDL_API|MEDIA_BUFFERED)='" | tr '\n' ' ')"
	res "hdrtxt_$1" "$(gsh "cat $T/hdr.txt 2>&1; echo '|kept:'; cat $APPDIR/data/tvhdr /media/developer/$ID/tvhdr 2>/dev/null; echo '|reply:'; tr -d '\\n' < $T/hdr.reply 2>/dev/null | cut -c1-200" | tr '\n' ' ' | tr -s ' ')"
	res "launcher_$1" "$(gsh "grep -a -E 'compressed audio:|hdr:|buffered player:|ndl api:' $T/media.log | sed 's/^[^]]*] *//' | cut -c1-120 | head -n 8" | tr '\n' '|' | cut -c1-700)"
}
# what pages are told
CAPS='(async()=>{const M=window.MediaSource,v=document.createElement("video"),o={};
const t={ac3:"audio/mp4; codecs=\"ac-3\"",ec3:"audio/mp4; codecs=\"ec-3\"",ac3mp4a:"audio/mp4; codecs=\"mp4a.a5\"",
avc_ec3:"video/mp4; codecs=\"avc1.4d401e, ec-3\"",vp92:"video/webm; codecs=\"vp09.02.10.10.01.09.16.09.01\"",
vp92hlg:"video/webm; codecs=\"vp09.02.10.10.01.09.18.09.01\"",vp90:"video/webm; codecs=\"vp09.00.10.08\"",
hevc10:"video/mp4; codecs=\"hvc1.2.4.L120.B0\"",av1_10:"video/mp4; codecs=\"av01.0.08M.10.0.110.09.16.09.0\""};
for(const k in t){o["mse_"+k]=M?M.isTypeSupported(t[k]):null;o["cpt_"+k]=v.canPlayType(t[k]);}
o.mq_hdr=matchMedia("(dynamic-range: high)").matches;o.mq_vhdr=matchMedia("(video-dynamic-range: high)").matches;
o.colorDepth=screen.colorDepth;
const di=async c=>{try{const r=await navigator.mediaCapabilities.decodingInfo(c);return r.supported}catch(e){return "err "+e.name}};
o.mc_vp92pq=await di({type:"media-source",video:{contentType:t.vp92,width:1920,height:1080,bitrate:8e6,framerate:30,hdrMetadataType:"smpteSt2086",colorGamut:"rec2020",transferFunction:"pq"}});
o.mc_hevcpq=await di({type:"file",video:{contentType:t.hevc10,width:1920,height:1080,bitrate:8e6,framerate:30,hdrMetadataType:"smpteSt2086",colorGamut:"rec2020",transferFunction:"pq"}});
o.mc_ec3=await di({type:"media-source",audio:{contentType:t.ec3,channels:"6",bitrate:384000,samplerate:48000}});
return JSON.stringify(o)})()'
# play one clip: $1 file under dh/, $2 "file" or an MSE type; answers when 3 s have played, on error, or after 25 s
PLAY='(async(u,mse)=>{document.querySelectorAll("video.dh").forEach(e=>{e.pause();e.remove()});
const v=document.createElement("video");v.className="dh";v.style.cssText="position:fixed;left:0;top:0;width:640px;height:360px;z-index:9";
document.body.appendChild(v);let err="";v.onerror=()=>{err="media error "+(v.error&&v.error.code)+" "+(v.error&&v.error.message)};
try{if(mse==="file"){v.src=u}else{const ms=new MediaSource();v.src=URL.createObjectURL(ms);
await new Promise(r=>ms.addEventListener("sourceopen",r,{once:true}));const sb=ms.addSourceBuffer(mse);
const b=await (await fetch(u)).arrayBuffer();sb.appendBuffer(b);await new Promise(r=>sb.addEventListener("updateend",r,{once:true}));
ms.endOfStream();if(sb.buffered.length&&sb.buffered.start(0)>0)v.currentTime=sb.buffered.start(0)}}catch(e){return JSON.stringify({setup:e.name+": "+e.message})}
v.volume=0.5;try{const r=await Promise.race([v.play().then(()=>1),new Promise(r=>setTimeout(()=>r(0),20000))]);if(!r)err=err||"play: no start in 20 s"}catch(e){err=err||("play: "+e.name)}
const s0=v.currentTime,t0=Date.now();while(Date.now()-t0<25000&&!err&&v.currentTime-s0<3)await new Promise(r=>setTimeout(r,250));
const o={t:Math.round(v.currentTime*10)/10,err,rs:v.readyState,w:v.videoWidth,h:v.videoHeight,paused:v.paused,
audio:v.webkitAudioDecodedByteCount,vq:(v.getVideoPlaybackQuality?v.getVideoPlaybackQuality().totalVideoFrames:-1)};
v.pause();return JSON.stringify(o)})'
play() { # $1 run, $2 key, $3 file, $4 file|MSE type
	local n=$(gsh "wc -l < $T/media.log" | tail -1 | tr -dc 0-9) m=$(gsh "wc -l < $T/browser.log" | tail -1 | tr -dc 0-9)
	res "play_$1_$2" "$(J "$PLAY('${LAB}dh/$3','$4')" 60 50)"
	sleep 2
	res "ml_$1_$2" "$(gsh "tail -n +$(( ${n:-0} + 1 )) $T/media.log | grep -a -E 'audio cfg|smp load|setHdrInfo|hdr:|smp audio feed 1|not offered|refused|fatal|still in' | sed 's/^[^]]*] *//' | cut -c1-260 | head -n 8" | tr '\n' '|' | cut -c1-1500)"
	res "bl_$1_$2" "$(gsh "tail -n +$(( ${m:-0} + 1 )) $T/browser.log | grep -a 'cn-ndl' | sed 's/.*cn-ndl/cn-ndl/' | cut -c1-200 | head -n 6" | tr '\n' '|' | cut -c1-900)"
	shot "dh-$1-$2" >/dev/null
}
clips() { # $1 run
	play "$1" ac3mp4 ac3.mp4 file
	play "$1" eac3mp4 eac3.mp4 file
	play "$1" ac3mkv ac3.mkv file
	play "$1" mse_eac3 eac3-frag.mp4 'video/mp4; codecs="avc1.4d401e, ec-3"'
	play "$1" mse_ac3 ac3-frag.mp4 'video/mp4; codecs="avc1.4d401e, ac-3"'
	play "$1" hdrvp9 hdr-vp9.webm file
	play "$1" hlgvp9 hlg-vp9.webm file
	play "$1" hdrhevc hdr-hevc.mp4 file
	play "$1" mse_hdrvp9 hdr-vp9.webm 'video/webm; codecs="vp09.02.10.10.01.09.16.09.01"'
}

step dolbyhdr-prep
(timeout 5400 beanjar vnc start tv1 >"$OUT/logs/vnc.log" 2>&1 &); sleep 15
REL=$(gsh 'head -1 /etc/starfish-release' | tail -1); res guest_release "$REL"
npm install -g --silent @webos-tools/cli >"$OUT/logs/npm.log" 2>&1
timeout 900 beanjar ares-install -d tv1 /w/brave.ipk > "$B/ares-install.txt" 2>&1; res install "rc=$? $(tail -1 "$B/ares-install.txt" | cut -c1-80)"
APPDIR=/media/developer/apps/usr/palm/applications/$ID
res version "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/appinfo.json" | tail -1)"
res run_sh_has_hdr "$(gsh "grep -c CN_TV_HDR $APPDIR/bin/run.sh" | tail -1)"
res tv_config "$(gsh "luna-send -n 1 -w 5000 luna://com.webos.service.config/getConfigs '{\"configNames\":[\"tv.model.supportHDR\",\"tv.model.edidType\"]}'" | tr -d '\n ' | cut -c1-300)"
res setHdrInfo_symbol "$(gsh "for l in /usr/lib/libplayerAPIs.so.1 /usr/lib/libplayerAPIs.so*; do [ -f \$l ] && { strings \$l | grep -c _ZN17StarfishMediaAPIs10setHdrInfoEPKc; break; }; done" | tail -1)"
gsh "luna-send -n 1 $LS/launch '{\"id\":\"$ID\"}'" >/dev/null; sleep 45   # first start makes $T
case "$REL" in
	*" 7."*) res firstuse_wait skipped ;;   # webOS 7's SSH dies about 5 min after boot when it waits here
	*) while [ "$(gsh "cut -d. -f1 /proc/uptime" | tail -1 | tr -dc 0-9)" -lt 380 ] 2>/dev/null; do sleep 10; done ;;
esac
( while sleep 45; do timeout 40 beanjar screensaver stop tv1 >/dev/null 2>&1; done ) & SSLOOP=$!

step dolbyhdr-def
start def ""
res caps_def "$(J "$CAPS")"
clips def

step dolbyhdr-hdron
start hdron "hdr=on"
res caps_hdron "$(J "$CAPS")"
play hdron hdrvp9 hdr-vp9.webm file
play hdron hlgvp9 hlg-vp9.webm file
play hdron hdrhevc hdr-hevc.mp4 file
play hdron mse_hdrvp9 hdr-vp9.webm 'video/webm; codecs="vp09.02.10.10.01.09.16.09.01"'

step dolbyhdr-off
start off "dolby=off hdr=off"
res caps_off "$(J "$CAPS")"
play off ac3mp4 ac3.mp4 file
play off mse_eac3 eac3-frag.mp4 'video/mp4; codecs="avc1.4d401e, ec-3"'
play off hdrvp9 hdr-vp9.webm file

kill $SSLOOP 2>/dev/null
close
gsh "rm -f $T/browser.flags $T/media.opts" >/dev/null
gsh "cp $T/media.log /tmp/dh-media.log; cp $T/browser.log /tmp/dh-browser.log" >/dev/null
gsh "cat $T/media.log" > "$B/media.log" 2>&1; gsh "cat $T/browser.log" > "$B/browser.log" 2>&1
res crash_lines "$(gsh "grep -a -c -E 'Received signal|fatal signal|SIGSEGV|Check failed' $T/browser.log $T/media.log" | tr '\n' ' ')"
res dolbyhdr_result done
