#!/usr/bin/env python3
# Session restore checks for WebOS Chromium issue #42 (CDP on 127.0.0.1:9222). Every command retries a few times:
# the emulator's debug port drops connections while a page loads.
#   sess.py setpref N      session.restore_on_startup = N (1 = Continue where you left off, 5 = New Tab page)
#   sess.py open URL...    opens each URL as a new tab
#   sess.py tabs           the page tabs' URLs (no extension pages)
#   sess.py close          Chrome's own exit (Browser.close, as the menu's Exit)
import json, sys, time
sys.path.insert(0, "/w")
from cdp import Conn, get, page, evaluate


def retry(fn, tries=4):
    err = None
    for _ in range(tries):
        try:
            return fn()
        except Exception as e:
            err = e; time.sleep(4)
    return "error " + type(err).__name__


def setpref(n):
    c = Conn(page()["webSocketDebuggerUrl"]); c.call("Page.enable")
    c.call("Page.navigate", {"url": "chrome://settings/onStartup"}); c.pump(6)
    return evaluate(c, "new Promise(r=>chrome.settingsPrivate.setPref('session.restore_on_startup',%d,'',ok=>"
                       "chrome.settingsPrivate.getPref('session.restore_on_startup',p=>r('set '+ok+' now '+p.value))))" % n)


def open_tabs(urls):
    b = Conn(get("/json/version")["webSocketDebuggerUrl"])
    for u in urls:
        b.call("Target.createTarget", {"url": u}); time.sleep(10)
    return "opened %d" % len(urls)


def tabs():
    return json.dumps(sorted(t.get("url", "")[:50] for t in get("/json/list") if t.get("type") == "page"
                             and not t.get("url", "").startswith(("chrome-extension://", "devtools://"))))


cmd = sys.argv[1]
if cmd == "setpref":
    print(retry(lambda: setpref(int(sys.argv[2]))))
elif cmd == "open":
    print(retry(lambda: open_tabs(sys.argv[2:]), tries=2))
elif cmd == "tabs":
    print(retry(tabs))
elif cmd == "close":
    print(retry(lambda: json.dumps(Conn(get("/json/version")["webSocketDebuggerUrl"]).call("Browser.close", timeout=20))[:80], tries=2))
