# Sourced by dpad-parity.sh (full and smoke suites). Brave parity with WebOS-Chromium 1.1.8 (1.99.5859 and newer):
# - start-up state from the new run.sh: memory pressure thresholds (patch 0064), Lite mode, session decision, memory
#   guard, TV Tools 2.5.0 (mem.json), fonts.conf;
# - 157 ports: no caption buttons (0053, screenshot), full screen survives a late bubble frame (0069), exit with the
#   GPU on leaves no gpu.state (0066);
# - Settings > On startup > "Continue where you left off" keeps the tabs over a restart (#42).
# Only CDP sets up state (settings radio, navigation); the checks read files, logs, CDP state and screenshots.
st p118 "parity 1.1.8: start-up state (cn-mem, lite, session, guard, TV Tools, fonts), caption buttons"
fresh; sleep 20; blog p118; snap "$OUT/shots/p118-start.png"
CP=$(procs)
obs p118_cnmem "$(grep -a 'cn-mem:' "$B/browser-p118.log" | head -3 | tr '\n' ';')"
obs p118_lite "$(gsh "cat $T/lite.txt 2>&1")"
obs p118_session "$(gsh "cat $T/session.txt 2>&1")"
obs p118_memjson "$(gsh "cat $T/mem.json 2>&1")"
obs p118_hwjson "$(gsh "find $APPDIR/data -name hw.json 2>/dev/null | head -1 | xargs cat 2>/dev/null")"
obs p118_tvtools "$(gsh "grep -o '\"version\": *\"[^\"]*\"' $APPDIR/ext/tvtools/manifest.json")"
obs p118_env "$(gsh "for p in $CP; do tr '\\0' '\\n' < /proc/\$p/environ 2>/dev/null | grep -E '^(FONTCONFIG_FILE|CN_MEM_[A-Z_]+|CN_PLAYSTATE_FILE)='; done" | sort -u | tr '\n' ' ')"
obs p118_guard "$(gsh "ls -la $T/guard.log 2>&1 | cut -c1-90")"
obs p118_fonts "$(gsh "ls -la $APPDIR/fonts.conf 2>&1 | cut -c1-90")"
obs p118_launcher "$(gsh "strings $APPDIR/bin/run 2>/dev/null | grep -E '^Brave (needs|crashed)' | tr '\n' ';'")"

st fs "full screen from the page (CDP user gesture): still full screen after 2 s and 12 s? BACK leaves it"
fresh; nav $W/a.html; sleep 3
obs fs_enter "$(timeout 60 python3 /w/cdp.py ugeval "document.documentElement.requestFullscreen().then(()=>'ok',e=>'err '+e)" 2>&1 | tail -1)"
sleep 2; snap "$OUT/shots/fs-2s.png"; obs fs_2s "$(cdp eval '!!document.fullscreenElement')"
sleep 10; snap "$OUT/shots/fs-12s.png"; obs fs_12s "$(cdp eval '!!document.fullscreenElement')"
blog fs; obs fs_log "$(grep -a -E 'cn-fs:' "$B/browser-fs.log" | tail -3 | tr '\n' ';' | cut -c1-300)"
k BACK; sleep 3; obs fs_after_back "$(cdp eval '!!document.fullscreenElement')"
obs p118_gpustate "$(gsh "ls -la $APPDIR/data/gpu.state 2>&1 | cut -c1-90")"

st session "Continue where you left off (#42): set it in Settings, open 2 pages, restart: are they back?"
RADIOS="(function(want){const w=(r,a)=>{for(const e of r.querySelectorAll('*')){if(e.shadowRoot)w(e.shadowRoot,a);if(/RADIO-BUTTON\$/.test(e.tagName))a.push(e)}return a};const b=w(document,[]);const lab=e=>(e.label||e.getAttribute('label')||e.innerText||'').trim();const out=[];for(const t of want){const e=b.find(x=>lab(x).includes(t));if(!e){out.push(t+':missing');continue}e.click();out.push(t+':'+(e.checked===undefined?'?':e.checked))}return out.join('|')+' all='+b.map(lab).join('/')})"
fresh; nav $SCH://settings/onStartup 8; sleep 5
obs session_set "$(CDP_MATCH=settings cdp eval "$RADIOS(['New Tab','Continue'])")"
sleep 3; obs session_pref "$(gsh "grep -o '\"restore_on_startup\":[0-9]*' $PREF")"
nav $W/a.html; timeout 200 python3 /w/memcdp.py newtab $W/b.html 60 > "$B/session-t2.json" 2>&1; sleep 20
obs session_before "$(cdp pages)"
fresh; sleep 10; snap "$OUT/shots/session-after.png"
obs session_after "$(cdp pages) | $(gsh "cat $T/session.txt")"
nav $SCH://settings/onStartup 8; sleep 5
obs session_reset "$(CDP_MATCH=settings cdp eval "$RADIOS(['New Tab'])") pref=$(sleep 3; gsh "grep -o '\"restore_on_startup\":[0-9]*' $PREF")"
