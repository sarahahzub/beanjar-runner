// vpad: a virtual gamepad through /dev/uinput (root), for testing the browser's Gamepad API in Beanjar.
//   vpad NAME SECONDS   creates "NAME" (vendor 045e, product 028e, like an Xbox 360 pad), then for SECONDS presses
//                       A (BTN_SOUTH) for 0.5 s every 2 s and moves the left stick to the right while A is down.
// Prints the event and js nodes it got (from /proc/bus/input/devices).
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

static void emit(int fd, int type, int code, int value) {
  struct input_event ev;
  memset(&ev, 0, sizeof ev);
  ev.type = type; ev.code = code; ev.value = value;
  if (write(fd, &ev, sizeof ev) != sizeof ev) perror("write");
}

int main(int argc, char **argv) {
  const char *name = argc > 1 ? argv[1] : "CN Test Pad";
  int secs = argc > 2 ? atoi(argv[2]) : 30;
  int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
  if (fd < 0) { perror("open /dev/uinput"); return 1; }
  ioctl(fd, UI_SET_EVBIT, EV_KEY); ioctl(fd, UI_SET_EVBIT, EV_ABS); ioctl(fd, UI_SET_EVBIT, EV_SYN);
  int keys[] = { BTN_SOUTH, BTN_EAST, BTN_NORTH, BTN_WEST, BTN_TL, BTN_TR, BTN_SELECT, BTN_START, BTN_MODE,
                 BTN_THUMBL, BTN_THUMBR };
  for (unsigned i = 0; i < sizeof keys / sizeof keys[0]; i++) ioctl(fd, UI_SET_KEYBIT, keys[i]);
  int axes[] = { ABS_X, ABS_Y, ABS_RX, ABS_RY, ABS_Z, ABS_RZ, ABS_HAT0X, ABS_HAT0Y };
  struct uinput_user_dev u;
  memset(&u, 0, sizeof u);
  snprintf(u.name, sizeof u.name, "%s", name);
  u.id.bustype = BUS_USB; u.id.vendor = 0x045e; u.id.product = 0x028e; u.id.version = 0x0114;
  for (unsigned i = 0; i < sizeof axes / sizeof axes[0]; i++) {
    int a = axes[i];
    ioctl(fd, UI_SET_ABSBIT, a);
    if (a == ABS_HAT0X || a == ABS_HAT0Y) { u.absmin[a] = -1; u.absmax[a] = 1; }
    else if (a == ABS_Z || a == ABS_RZ) { u.absmin[a] = 0; u.absmax[a] = 255; }
    else { u.absmin[a] = -32768; u.absmax[a] = 32767; u.absflat[a] = 128; u.absfuzz[a] = 16; }
  }
  if (write(fd, &u, sizeof u) != sizeof u) { perror("write uinput_user_dev"); return 1; }
  if (ioctl(fd, UI_DEV_CREATE) < 0) { perror("UI_DEV_CREATE"); return 1; }
  sleep(1);
  FILE *p = fopen("/proc/bus/input/devices", "r");
  char line[512], cur[512] = "";
  while (p && fgets(line, sizeof line, p)) {
    if (!strncmp(line, "N: Name=", 8)) snprintf(cur, sizeof cur, "%s", line + 8);
    if (!strncmp(line, "H: Handlers=", 12) && strstr(cur, name)) printf("vpad: created \"%s\" handlers %s", name, line + 12);
  }
  if (p) fclose(p);
  fflush(stdout);
  time_t end = time(NULL) + secs;
  while (time(NULL) < end) {
    emit(fd, EV_KEY, BTN_SOUTH, 1); emit(fd, EV_ABS, ABS_X, 30000); emit(fd, EV_SYN, SYN_REPORT, 0);
    usleep(500000);
    emit(fd, EV_KEY, BTN_SOUTH, 0); emit(fd, EV_ABS, ABS_X, 0); emit(fd, EV_SYN, SYN_REPORT, 0);
    usleep(1500000);
  }
  ioctl(fd, UI_DEV_DESTROY);
  close(fd);
  return 0;
}
