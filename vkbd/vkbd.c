// vkbd: a virtual USB keyboard through /dev/uinput (root), for pressing browser shortcuts in Beanjar.
//   vkbd COMBO [WAIT]   creates "CN Test Keyboard", waits WAIT seconds (default 4) for webOS to take it, presses
//                       COMBO (modifiers ctrl, shift, alt, then one letter a-z, e.g. ctrl+s), waits 3 s and
//                       removes the keyboard. Prints the event node it got (from /proc/bus/input/devices).
// Shortcuts sent through DevTools (Input.dispatchKeyEvent) never reach Chrome's own shortcuts here, so the saveas
// mode uses a keyboard the TV sees as real for Ctrl+S ("Save page as").
// Build (static, ARMv7): zig cc -target arm-linux-musleabi -Os -static -s -o vkbd vkbd.c
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static void emit(int fd, int type, int code, int value) {
  struct input_event ev;
  memset(&ev, 0, sizeof ev);
  ev.type = type;
  ev.code = code;
  ev.value = value;
  if (write(fd, &ev, sizeof ev) != sizeof ev) perror("write");
}

static void key(int fd, int code, int value) {
  emit(fd, EV_KEY, code, value);
  emit(fd, EV_SYN, SYN_REPORT, 0);
  usleep(60000);
}

static const int letters[26] = {KEY_A, KEY_B, KEY_C, KEY_D, KEY_E, KEY_F, KEY_G, KEY_H, KEY_I,
                                KEY_J, KEY_K, KEY_L, KEY_M, KEY_N, KEY_O, KEY_P, KEY_Q, KEY_R,
                                KEY_S, KEY_T, KEY_U, KEY_V, KEY_W, KEY_X, KEY_Y, KEY_Z};

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: vkbd COMBO [WAIT]\n");
    return 2;
  }
  int wait = argc > 2 ? atoi(argv[2]) : 4;
  int mods[3], nmods = 0, letter = -1;
  char combo[64];
  snprintf(combo, sizeof combo, "%s", argv[1]);
  for (char *t = strtok(combo, "+"); t; t = strtok(NULL, "+")) {
    if (!strcmp(t, "ctrl")) mods[nmods++] = KEY_LEFTCTRL;
    else if (!strcmp(t, "shift")) mods[nmods++] = KEY_LEFTSHIFT;
    else if (!strcmp(t, "alt")) mods[nmods++] = KEY_LEFTALT;
    else if (strlen(t) == 1 && t[0] >= 'a' && t[0] <= 'z') letter = letters[t[0] - 'a'];
    if (nmods == 3) break;
  }
  if (letter < 0) {
    fprintf(stderr, "vkbd: no letter in %s\n", argv[1]);
    return 2;
  }
  int fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
  if (fd < 0) {
    perror("open /dev/uinput");
    return 1;
  }
  ioctl(fd, UI_SET_EVBIT, EV_KEY);
  ioctl(fd, UI_SET_EVBIT, EV_SYN);
  ioctl(fd, UI_SET_EVBIT, EV_REP);
  for (int k = KEY_ESC; k <= KEY_KPDOT; k++) ioctl(fd, UI_SET_KEYBIT, k);  // a full main block, like a keyboard
  struct uinput_user_dev u;
  memset(&u, 0, sizeof u);
  snprintf(u.name, sizeof u.name, "CN Test Keyboard");
  u.id.bustype = BUS_USB;
  u.id.vendor = 0x046d;
  u.id.product = 0xc31c;
  u.id.version = 0x0110;
  if (write(fd, &u, sizeof u) != sizeof u) {
    perror("write uinput_user_dev");
    return 1;
  }
  if (ioctl(fd, UI_DEV_CREATE) < 0) {
    perror("UI_DEV_CREATE");
    return 1;
  }
  sleep(1);
  FILE *p = fopen("/proc/bus/input/devices", "r");
  char line[512], cur[512] = "";
  while (p && fgets(line, sizeof line, p)) {
    if (!strncmp(line, "N: Name=", 8)) snprintf(cur, sizeof cur, "%s", line + 8);
    if (!strncmp(line, "H: Handlers=", 12) && strstr(cur, "CN Test Keyboard"))
      printf("vkbd: handlers %s", line + 12);
  }
  if (p) fclose(p);
  fflush(stdout);
  sleep(wait > 0 ? wait - 1 : 0);
  for (int i = 0; i < nmods; i++) key(fd, mods[i], 1);
  key(fd, letter, 1);
  key(fd, letter, 0);
  for (int i = nmods - 1; i >= 0; i--) key(fd, mods[i], 0);
  printf("vkbd: pressed %s\n", argv[1]);
  fflush(stdout);
  sleep(3);
  ioctl(fd, UI_DEV_DESTROY);
  close(fd);
  return 0;
}
