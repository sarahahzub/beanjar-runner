#!/bin/bash
set -euo pipefail
[[ $FILEID =~ ^[a-zA-Z0-9_-]+$ ]]
[[ $KERNEL = x86-64 || $KERNEL = arm64 ]]
mkdir -p out/evidence
fetch() {
    curl --retry 4 --retry-all-errors -fsSL --max-time 600 -o "$1" "$2"
    echo "$3  $1" | sha256sum -c -
}
fetch run.sh https://raw.githubusercontent.com/sarahahzub/beanjar-runner/916823ed522883f0cfb4f386564f1776ec563c97/run.sh 4ac0c4a33ef62786e3c4c206620cec78eb27b9674f2408e40d99deb824850925
fetch manager.ipk https://github.com/sarahahzub/WebOS-ATL/releases/download/v0.2.235/io.github.sarahahzub.webosatl_0.2.235_arm.ipk 24965463a586836e2456f02ba175953c13b73acaa143d814abd74ef905251a32
fetch smart.apk https://github.com/yuliskov/SmartTube/releases/download/32.93/SmartTube_beta_32.93_armeabi-v7a.apk f7b75bee44b006e653a3f006cfaa293c523a6a414219c46651326f76e821f94d
fetch vlc.apk https://download.videolan.org/pub/videolan/vlc-android/3.7.1/VLC-Android-3.7.1-armeabi-v7a.apk a6a7f940e4bd190c9a70f3f0dc97c1c402c10200af20edac7a1d452b24abd8a0
curl --retry 3 -fsSL --max-time 1500 -o firmware.zip "https://gscs-b2c.lge.com/downloadFile?fileId=$FILEID"
unzip -Z1 firmware.zip | grep -Ei '[.]epk$'
# Reuse only the VM setup and boot sequence from the pinned public runner.
sed -i '/^if .*booted.* = brave /,$d;s/binutils procps/binutils patchelf procps/;s/timeout 300 /timeout 900 /' run.sh
grep -q '^shot booted' run.sh
echo '[ -n "$booted" ] || exit 1; source /w/lifecycle.sh' >>run.sh
sudo docker run --rm --privileged --device /dev/kvm -v "$PWD:/w" -e KERNEL="$KERNEL" \
    -e OUT=/w/out -e FW_ZIP=/w/firmware.zip -e BOOT_MIN=50 debian:trixie bash /w/run.sh
grep -q '^sequence=complete' out/results.txt
