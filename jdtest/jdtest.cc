// jdtest: checks patch 0072's joydev emulation (webos-joydev-core in gamepad_device_linux.cc) against the kernel's
// own joydev. Creates uinput pads, reads each pad's js node (the reference) and its event node (translated with the
// patch's code), drives buttons and axes over their whole range, and compares every value. Run as root on a host
// with joydev and uinput: g++ -std=c++17 -O1 -o jdtest jdtest.cc && sudo ./jdtest
#include <fcntl.h>
#include <linux/input.h>
#include <linux/joystick.h>
#include <linux/uinput.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <random>
#include <string>
#include <vector>

namespace {
#include "core.inc"  // the patch's code between "webos-joydev-core begin" and "end"
}

struct Axis { int code, min, max, flat, fuzz; };
struct PadDef { const char *name; std::vector<int> keys; std::vector<Axis> axes; };

static int fails;
#define CHECK(c, ...) do { if (!(c)) { fails++; printf("FAIL: "); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void emit(int fd, int type, int code, int value) {
  input_event ev{}; ev.type = type; ev.code = code; ev.value = value;
  if (write(fd, &ev, sizeof ev) != sizeof ev) perror("write");
}

static std::string nodes_for(const char *name, int *js, int *event) {
  FILE *p = fopen("/proc/bus/input/devices", "r"); char line[1024]; bool match = false; *js = *event = -1;
  while (p && fgets(line, sizeof line, p)) {
    if (!strncmp(line, "N: Name=", 8)) match = strstr(line, name) != nullptr;
    if (match && !strncmp(line, "H: Handlers=", 12)) {
      const char *j = strstr(line, "js"), *e = strstr(line, "event");
      if (j) *js = atoi(j + 2);
      if (e) *event = atoi(e + 5);
    }
  }
  if (p) fclose(p);
  return "";
}

static void run(const PadDef &d, unsigned seed) {
  printf("== %s: %zu keys, %zu axes\n", d.name, d.keys.size(), d.axes.size());
  int u = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
  if (u < 0) { perror("uinput"); fails++; return; }
  ioctl(u, UI_SET_EVBIT, EV_KEY); ioctl(u, UI_SET_EVBIT, EV_ABS); ioctl(u, UI_SET_EVBIT, EV_SYN);
  for (int k : d.keys) ioctl(u, UI_SET_KEYBIT, k);
  uinput_user_dev ud{}; snprintf(ud.name, sizeof ud.name, "%s", d.name);
  ud.id.bustype = BUS_USB; ud.id.vendor = 0x1234; ud.id.product = 0x5678; ud.id.version = 1;
  for (const Axis &a : d.axes) {
    ioctl(u, UI_SET_ABSBIT, a.code);
    ud.absmin[a.code] = a.min; ud.absmax[a.code] = a.max; ud.absflat[a.code] = a.flat; ud.absfuzz[a.code] = a.fuzz;
  }
  if (write(u, &ud, sizeof ud) != sizeof ud || ioctl(u, UI_DEV_CREATE) < 0) { perror("create"); fails++; close(u); return; }
  usleep(400000);
  int jsn, evn; nodes_for(d.name, &jsn, &evn);
  CHECK(jsn >= 0 && evn >= 0, "%s: nodes js%d event%d", d.name, jsn, evn);
  if (jsn < 0 || evn < 0) { ioctl(u, UI_DEV_DESTROY); close(u); return; }
  int jf = open(("/dev/input/js" + std::to_string(jsn)).c_str(), O_RDONLY | O_NONBLOCK);
  int ef = open(("/dev/input/event" + std::to_string(evn)).c_str(), O_RDONLY | O_NONBLOCK);
  CHECK(jf >= 0 && ef >= 0, "open js/event");

  // the patch's maps and corrections, from the event node's bitmaps and absinfo (as OpenEvdevAsJoydevWebos)
  unsigned long keybit[(KEY_CNT + 63) / 64] = {}, absbit[(ABS_CNT + 63) / 64] = {};
  ioctl(ef, EVIOCGBIT(EV_KEY, sizeof keybit), keybit); ioctl(ef, EVIOCGBIT(EV_ABS, sizeof absbit), absbit);
  auto bit = [](const unsigned long *b, int i) { return (b[i / (8 * sizeof(long))] >> (i % (8 * sizeof(long)))) & 1; };
  std::vector<bool> has_key(KEY_CNT), has_abs(ABS_CNT);
  for (int i = 0; i < KEY_CNT; i++) has_key[i] = bit(keybit, i);
  for (int i = 0; i < ABS_CNT; i++) has_abs[i] = bit(absbit, i);
  std::vector<int> kmap = WebosJoydevKeyMap(has_key), amap = WebosJoydevAbsMap(has_abs);
  std::vector<WebosJoydevCorr> corr(ABS_CNT);
  for (int i = 0; i < ABS_CNT; i++) {
    input_absinfo ai{};
    if (has_abs[i] && ioctl(ef, EVIOCGABS(i), &ai) >= 0) corr[i] = WebosJoydevCorrection(ai.minimum, ai.maximum, ai.flat);
  }

  // joydev's INIT events: the number of buttons and axes, and the start values
  std::map<int, int> jbtn, jaxis;  // index -> value
  js_event je;
  while (read(jf, &je, sizeof je) == sizeof je) {
    if (je.type & JS_EVENT_BUTTON) jbtn[je.number] = je.value;
    if (je.type & JS_EVENT_AXIS) jaxis[je.number] = je.value;
  }
  int nk = 0, na = 0;
  for (int v : kmap) nk += v >= 0;
  for (int v : amap) na += v >= 0;
  CHECK((int)jbtn.size() == nk, "buttons: joydev %zu, ours %d", jbtn.size(), nk);
  CHECK((int)jaxis.size() == na, "axes: joydev %zu, ours %d", jaxis.size(), na);
  for (const Axis &a : d.axes) {
    input_absinfo ai{}; ioctl(ef, EVIOCGABS(a.code), &ai);
    int ours = WebosJoydevCorrect(ai.value, corr[a.code]);
    CHECK(jaxis[amap[a.code]] == ours, "init axis 0x%x: joydev %d ours %d (raw %d)", a.code, jaxis[amap[a.code]], ours, ai.value);
  }
  input_event ee;
  while (read(ef, &ee, sizeof ee) == sizeof ee) {}

  // drive: every key down/up, every axis through its range edges, centre, flat edges and random values
  std::mt19937 rng(seed);
  int steps = 0, compared = 0;
  std::vector<int> want_btn(64, 0), want_axis(64, 0), got_btn(64, 0), got_axis(64, 0);
  for (auto &kv : jbtn) got_btn[kv.first] = want_btn[kv.first] = kv.second;
  for (auto &kv : jaxis) got_axis[kv.first] = want_axis[kv.first] = kv.second;
  auto settle_and_compare = [&](const char *what) {
    usleep(3000);
    while (read(jf, &je, sizeof je) == sizeof je) {
      if (je.type & JS_EVENT_BUTTON) want_btn[je.number] = je.value;
      if (je.type & JS_EVENT_AXIS) want_axis[je.number] = je.value;
    }
    while (read(ef, &ee, sizeof ee) == sizeof ee) {
      if (ee.type == EV_KEY && ee.value != 2 && ee.code >= BTN_MISC && ee.code <= KEY_MAX && kmap[ee.code - BTN_MISC] >= 0)
        got_btn[kmap[ee.code - BTN_MISC]] = ee.value;
      if (ee.type == EV_ABS && ee.code < ABS_CNT && amap[ee.code] >= 0)
        got_axis[amap[ee.code]] = WebosJoydevCorrect(ee.value, corr[ee.code]);
    }
    for (int i = 0; i < 64; i++) {
      CHECK(want_btn[i] == got_btn[i], "%s: button %d joydev %d ours %d", what, i, want_btn[i], got_btn[i]);
      CHECK(want_axis[i] == got_axis[i], "%s: axis %d joydev %d ours %d", what, i, want_axis[i], got_axis[i]);
    }
    compared++;
  };
  for (int k : d.keys) {
    emit(u, EV_KEY, k, 1); emit(u, EV_SYN, SYN_REPORT, 0); settle_and_compare("key down");
    emit(u, EV_KEY, k, 0); emit(u, EV_SYN, SYN_REPORT, 0); settle_and_compare("key up");
    steps += 2;
  }
  for (const Axis &a : d.axes) {
    const int mid = (a.min + a.max) / 2;
    std::vector<int> vals = {a.min, a.max, mid, mid + a.flat, mid - a.flat, mid + a.flat + 1, mid - a.flat - 1,
                             a.min + 1, a.max - 1, mid + 1, mid - 1};
    std::uniform_int_distribution<int> dist(a.min, a.max);
    for (int i = 0; i < 40; i++) vals.push_back(dist(rng));
    vals.push_back(a.max + 5); vals.push_back(a.min - 5);  // outside the range: the kernel passes them on
    for (int v : vals) {
      emit(u, EV_ABS, a.code, v); emit(u, EV_SYN, SYN_REPORT, 0); settle_and_compare("axis"); steps++;
    }
  }
  printf("   %d steps, %d comparisons\n", steps, compared);
  close(jf); close(ef); ioctl(u, UI_DEV_DESTROY); close(u);
}

int main() {
  // an Xbox 360-like pad (xpad's buttons and axes), as Beanjar's vpad
  PadDef xbox{"JD Xbox", {BTN_SOUTH, BTN_EAST, BTN_NORTH, BTN_WEST, BTN_TL, BTN_TR, BTN_SELECT, BTN_START, BTN_MODE,
                          BTN_THUMBL, BTN_THUMBR},
              {{ABS_X, -32768, 32767, 128, 16}, {ABS_Y, -32768, 32767, 128, 16}, {ABS_RX, -32768, 32767, 128, 16},
               {ABS_RY, -32768, 32767, 128, 16}, {ABS_Z, 0, 255, 0, 0}, {ABS_RZ, 0, 255, 0, 0},
               {ABS_HAT0X, -1, 1, 0, 0}, {ABS_HAT0Y, -1, 1, 0, 0}}};
  // a generic HID joystick: BTN_TRIGGER.. plus BTN_MISC-range buttons (BTN_0..) that joydev numbers last, plus
  // extra keys above BTN_THUMBR (BTN_TRIGGER_HAPPY), throttle, wheel, an axis with min == max, odd ranges
  PadDef generic{"JD Generic", {BTN_TRIGGER, BTN_THUMB, BTN_THUMB2, BTN_TOP, BTN_TOP2, BTN_PINKIE, BTN_BASE, BTN_BASE2,
                                BTN_BASE3, BTN_BASE4, BTN_BASE5, BTN_BASE6, BTN_DEAD, BTN_0, BTN_1, BTN_9,
                                BTN_TRIGGER_HAPPY1, BTN_TRIGGER_HAPPY2, BTN_TRIGGER_HAPPY40},
                 {{ABS_X, 0, 1023, 15, 3}, {ABS_Y, 0, 1023, 15, 3}, {ABS_THROTTLE, 0, 255, 0, 0},
                  {ABS_RUDDER, -127, 127, 0, 0}, {ABS_WHEEL, 0, 65535, 4095, 0}, {ABS_MISC, 5, 5, 0, 0},
                  {ABS_HAT1X, -1, 1, 0, 0}, {ABS_TILT_X, -100, 100, 99, 0}}};
  // a pad with a very small range and a big flat zone, and an odd-width range
  PadDef small{"JD Small", {BTN_A, BTN_B, BTN_X, BTN_Y, BTN_TL2, BTN_TR2},
               {{ABS_X, -10, 10, 3, 0}, {ABS_Y, 0, 3, 1, 0}, {ABS_GAS, 0, 1, 0, 0}, {ABS_BRAKE, -2, 1, 0, 0}}};
  run(xbox, 1); run(generic, 2); run(small, 3);
  printf(fails ? "jdtest: %d failures\n" : "jdtest: all ok\n", fails);
  return fails ? 1 : 0;
}
