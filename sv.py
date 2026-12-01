#!/usr/bin/env python3
# DevTools helper for the saveas mode (sv.sh). Prints one JSON line.
#   sv.py ext EID JS [SECONDS]   evaluate JS (awaitPromise, user gesture) in the test extension's page
#                                chrome-extension://EID/t.html, opening it in a new tab first if needed
#   sv.py savepage MATCH         bring the tab whose URL contains MATCH to the front and press Ctrl+S in it. With a
#                                nativeKeyCode the key event goes back to the browser when the page doesn't use it,
#                                so Chrome's Save page shortcut runs (InputHandler::DispatchKeyEvent)
#   sv.py targets                type and url of every target
import json, sys, time
sys.path.insert(0, "/w")
from cdp import Conn, get, tab_like


def ext_target(eid):
    want = "chrome-extension://%s/t.html" % eid
    for t in get("/json/list"):
        if t.get("type") == "page" and t.get("url", "").startswith(want):
            return t
    return None


def evaluate(t, js, timeout):
    c = Conn(t["webSocketDebuggerUrl"])
    r = c.call("Runtime.evaluate", {"expression": js, "userGesture": True, "awaitPromise": True,
                                    "returnByValue": True}, timeout)
    res = r.get("result", {})
    if "exceptionDetails" in res:
        return {"exception": res["exceptionDetails"].get("text", "")[:200],
                "detail": str(res.get("result", {}).get("description", ""))[:300]}
    return res.get("result", {}).get("value", r.get("error"))


cmd = sys.argv[1]
if cmd == "ext":
    eid, js = sys.argv[2], sys.argv[3]
    timeout = float(sys.argv[4]) if len(sys.argv) > 4 else 90
    t = ext_target(eid)
    if not t:
        b = Conn(get("/json/version")["webSocketDebuggerUrl"])
        b.call("Target.createTarget", {"url": "chrome-extension://%s/t.html" % eid})
        for _ in range(30):
            time.sleep(1)
            t = ext_target(eid)
            if t:
                break
    if not t:
        print(json.dumps({"error": "extension page not found"}))
        sys.exit(0)
    for _ in range(20):  # t.js loaded
        if evaluate(t, "typeof window.dl", 10) == "function":
            break
        time.sleep(1)
    print(json.dumps(evaluate(t, js, timeout))[:1500])
elif cmd == "savepage":
    m = sys.argv[2]
    ts = [t for t in get("/json/list") if tab_like(t) and m in t.get("url", "")]
    if not ts:
        print(json.dumps({"error": "no tab matching " + m}))
        sys.exit(0)
    c = Conn(ts[0]["webSocketDebuggerUrl"])
    c.call("Page.bringToFront")
    time.sleep(1)
    ctrl = {"key": "Control", "code": "ControlLeft", "windowsVirtualKeyCode": 17, "nativeKeyCode": 37}
    s = {"key": "s", "code": "KeyS", "windowsVirtualKeyCode": 83, "nativeKeyCode": 39}
    out = []
    for ev in (dict(ctrl, type="rawKeyDown", modifiers=2), dict(s, type="rawKeyDown", modifiers=2),
               dict(s, type="keyUp", modifiers=2), dict(ctrl, type="keyUp", modifiers=0)):
        r = c.call("Input.dispatchKeyEvent", ev, 20)
        out.append("error" not in r)
    print(json.dumps({"url": ts[0].get("url"), "sent": out}))
elif cmd == "targets":
    print(json.dumps([[t.get("type"), t.get("url", "")[:100]] for t in get("/json/list")]))
