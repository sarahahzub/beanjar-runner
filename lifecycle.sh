#!/bin/bash
# Sourced after BeanJar boot. Only use the disposable guest.
MID=io.github.sarahahzub.webosatl
smart=$MID.app.orgsmarttubebeta
vlc=$MID.app.orgvideolanvlc
root=/media/developer/apps/usr/palm/applications
m=$root/$MID
sam=luna://com.webos.applicationManager
api=http://127.0.0.1:8792
check_guest() { gsh true >/dev/null || { res failure guest_unreachable; exit 1; }; }
call_app() {
    gsh "luna-send -n 1 $1 '{\"id\":\"$2\"}'" | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 print("ok" if d.get("returnValue") else int(d.get("errorCode",-1)))
except Exception: print("unknown")'
}
registered() {
    gsh "luna-send -n 1 $sam/dev/listApps '{}'" | python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 assert d.get("returnValue") and isinstance(d["apps"],list)
 print("yes" if any(a.get("id")==sys.argv[1] for a in d["apps"]) else "no")
except Exception: print("unknown")' "$1"
}
disk() { gsh "if test -d $root/$1; then echo yes; else echo no; fi" | grep -xE 'yes|no' || echo unknown; }
close_app() { call_app "$sam/closeByAppId" "$1" >/dev/null; sleep 6; }
wait_page() {
    local i
    for i in {1..18}; do
        sleep 5
        gsh "curl -sm 6 -o /dev/null -w '%{http_code}' $api/" | grep -qx 200 && return 0
    done
    return 1
}
check_guest
res release "$(gsh 'head -1 /etc/starfish-release' | cut -c1-100)"
res arch "$(gsh 'uname -m')"
npm install -g --silent @webos-tools/cli >/tmp/npm.log 2>&1 || { res failure cli;exit 1; }
timeout 5400 beanjar vnc start tv1 >/tmp/vnc.log 2>&1 &
sleep 15
timeout 90 beanjar screensaver stop tv1 --json >/dev/null 2>&1
press HOME
sleep 8
for attempt in 1 2; do
    timeout 900 beanjar ares-install -d tv1 /w/manager.ipk >/tmp/install.log 2>&1
    res install_rc_$attempt "$?"
    for i in {1..18}; do
        sleep 10
        reg=$(registered "$MID")
        [ "$reg" = yes ] && break
        [ "$i" = 2 ] && [ "$reg" = unknown ] && break
    done
    res manager_registry_$attempt "$reg"
    res manager_disk_$attempt "$(disk "$MID")"
    result=$(call_app "$sam/launch" "$MID")
    res manager_launch_$attempt "$result"
    [ "$result" = -101 ] || break
    check_guest
    res info_$attempt "$(call_app "$sam/getAppInfo" "$MID")"
done
mode=stock
if wait_page; then
    res stock_http 200
else
    res stock_http unavailable
    check_guest
    py=$(gsh "ulimit -c 0; $m/bin/py3/bin/python3 --version >/dev/null 2>&1; echo \$?" | grep -xE '[0-9]+')
    res python_exit "$py"
    [[ $py = 139 && $KERNEL = x86-64 && $result = ok ]] || exit 1
    mode=assisted
    close_app "$MID"
    p=$m/bin/py3
    ar p /w/manager.ipk data.tar.gz | tar xzO --wildcards '*/bin/py3/bin/python3.13.bin' >/tmp/py || exit 1
    patchelf --set-interpreter "$p/lib/ld-linux.so.3" /tmp/py || exit 1
    gsh_in "cat >$p/bin/pythonfix && chmod 755 $p/bin/pythonfix" </tmp/py || exit 1
    gsh "cd $p/bin && sed -i '/^exec /d' python3 && echo 'export LD_LIBRARY_PATH=\$P/lib;exec \"\$P/bin/pythonfix\" \"\$@\"' >>python3 && ./python3 --version" || exit 1
    res assisted_launch "$(call_app "$sam/launch" "$MID")"
    wait_page || { res assisted_http unavailable;exit 1; }
    res assisted_http 200
fi
res mode "$mode"
gsh "umask 077;curl -sm 15 -o /dev/null -w '%{http_code}' -c /tmp/bjcookie --data-urlencode pin=\$(cat $m/run/pin) $api/pin" | grep -qx 303 || { res failure login;exit 1; }
idle() {
    gsh "curl -sm 10 -b /tmp/bjcookie $api/api/state" | python3 -c 'import sys,json;sys.exit(json.load(sys.stdin).get("busy")!="")' 2>/dev/null
}
upload() {
    local name=$1 app=$2 rc i trial
    gsh_in "mkdir -p /media/developer/temp && cat >/media/developer/temp/bj.apk" <"/w/$name.apk" >/dev/null || return 1
    for trial in 1 2; do
        for i in {1..60}; do idle && break; sleep 5; done
        idle || return 1
        rc=$(gshl "curl -sm 900 -X POST --data-binary @/media/developer/temp/bj.apk -b /tmp/bjcookie '$api/api/upload?name=$name.apk'" | python3 -c '
import sys,json
try:
 d=json.load(sys.stdin)
 print("accepted" if d.get("ok") else "busy" if "busy" in d.get("msg","") else "rejected")
except Exception: print("unknown")')
        res "$name-upload-$trial" "$rc"
        [ "$rc" = busy ] || break
        sleep 10
    done
    for i in {1..60}; do
        if idle && [ "$(disk "$app")" = yes ] && [ "$(registered "$app")" = yes ]; then return 0; fi
        sleep 5
    done
    return 1
}
for name in smart vlc; do
    check_guest
    if [ "$name" = smart ]; then app=$smart; else app=$vlc; fi
    if upload "$name" "$app"; then res "$name-install" verified; else
        res "$name-registry" "$(registered "$app")"
        res "$name-disk" "$(disk "$app")"
        check_guest
        res failure "$name-install"; exit 1
    fi
done
gsh 'rm -f /tmp/bjcookie /media/developer/temp/bj.apk' >/dev/null
for i in {1..24}; do
    gsh "grep -q 'cleanup helper armed, 2 apps' $m/run/nrmgr.log" >/dev/null && break
    sleep 5
done
for pattern in 'cleanup helper armed, 2 apps' 'marker service did not answer' 'not running'; do
    res "$pattern" "$(gsh "grep -c '$pattern' $m/run/nrmgr.log 2>/dev/null" | grep -xE '[0-9]+')"
done
close_app "$MID"
test_app() {
    local name=$1 app=$2 d=$root/$2/run i stable=0 state frame=0 pic
    res "$name-launch" "$(call_app "$sam/launch" "$app")"
    for i in {1..48}; do
        sleep 5
        state=$(fg)
        if [ "$state" = "$app" ]; then
            if [ "$frame" = 0 ] && gsh "grep -q 'frame .* drawn by Skia' $d/app.log" >/dev/null; then
                frame=$i
                res "$name-frame-poll" "$i"
            fi
            if [ "$frame" != 0 ]; then stable=$((stable+1)); fi
        else
            stable=0
            if [ "$i" -ge 12 ]; then check_guest; break; fi
        fi
        if [ "$stable" -ge 12 ]; then
            shot "$name" >/dev/null
            pic=$(find "$OUT/shots" -name "*-$name.png" | head -1)
            if [ "$(fg)" = "$app" ]; then
                [ -s "$pic" ] && cp "$pic" "$OUT/evidence/$name.png"
                res "$name-status" foreground_after_frame
                return 0
            fi
            break
        fi
    done
    res "$name-status" unverified
    res "$name-fatal-lines" "$(gsh "grep -cE 'SIGSEGV|SIGABRT|FATAL|undefined symbol|OutOfMemory' $d/app.log 2>/dev/null" | grep -xE '[0-9]+')"
    return 1
}
passed=yes
for name in smart vlc; do
    if [ "$name" = smart ]; then app=$smart; else app=$vlc; fi
    if ! test_app "$name" "$app"; then
        passed=no
        close_app "$app"
        check_guest
        gsh "cd $root/$app/run && mv app.log original.log && echo ENV_ATL_GL=sw >>settings.conf" >/dev/null && test_app "$name-sw" "$app"
    fi
    close_app "$app"
done
check_guest
res remove_manager "$(call_app luna://com.webos.appInstallService/dev/remove "$MID")"
start_remove=$SECONDS
for t in 10 75 180; do
    delay=$((start_remove+t-SECONDS))
    if [ "$delay" -gt 0 ]; then sleep "$delay"; fi
    check_guest
    gone=yes
    for id in "$MID" "$smart" "$vlc"; do
        reg=$(registered "$id")
        files=$(disk "$id")
        res "after-$((SECONDS-start_remove))s-$id" "registered=$reg disk=$files"
        [[ $reg = no && $files = no ]] || gone=no
    done
    [ "$gone" = yes ] && break
done
res automatic_cleanup "$gone"
res both_default_launches "$passed"
res sequence complete
[[ $gone = yes && $passed = yes ]]
