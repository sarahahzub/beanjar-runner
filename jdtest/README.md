# jdtest

Checks WebOS-Chromium patch 0072's joydev emulation (the code between `webos-joydev-core begin` and `end` in
`src/device/gamepad/gamepad_device_linux.cc`) against the kernel's own joydev, with uinput pads.

    awk '/webos-joydev-core begin/,/webos-joydev-core end/' <patched gamepad_device_linux.cc> > core.inc
    g++ -std=c++17 -O1 -o jdtest jdtest.cc && sudo ./jdtest

Needs a Linux host with joydev and uinput (Oracle: kernel 7.0). Result 2026-11-29: 1132 comparisons, all equal;
two deliberate changes to the core (flat zone, BTN_MISC buttons) gave 434 and 4 failures.
