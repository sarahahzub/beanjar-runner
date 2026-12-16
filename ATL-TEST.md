# ATL on BeanJar

Run the BeanJar ATL workflow manually on GitHub Actions with an array of LG firmware file IDs. Each entry boots one disposable VM. The default tests webOS 9.2.2. Set kernel to x86-64 for accelerated emulation or arm64 for a slower control.

The test installs the public ATL 0.2.235 release and checks its HTTP endpoint. If bundled Python exits 139 on x86-64, a second attempt uses a different ELF interpreter invocation inside the VM. This is labelled assisted and cannot establish stock compatibility.

SmartTube beta 32.93 and VLC 3.7.1 install sequentially through the manager. A launch observation requires a Skia frame and twelve consecutive foreground polls. Review screenshots for loading screens. This does not verify playback or physical TV behavior. A software rendering retry is diagnostic only.

Only the manager is removed. The workflow checks both registry entries and package directories for up to three minutes. A green job means the sequence finished with both default launches and cleanup verified. Check the mode field separately. The summary remains available if artifact storage fails. No firmware or raw guest logs are published.
