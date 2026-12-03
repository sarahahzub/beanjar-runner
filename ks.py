#!/usr/bin/env python3
# CDP helper for MODE=keepscreen (ks.sh). Prints one JSON line.
#   ks.py page PAGE JS   Runtime.evaluate (awaitPromise, user gesture) in TV Tools' PAGE (options.html, popup.html),
#                        opened as a tab when it isn't open yet
#   ks.py worker JS      Runtime.evaluate in TV Tools' service worker (started through its options page if needed)
#   ks.py nm EID JS      Runtime.evaluate in the test extension nmext's t.html (as sv.py ext)
import json, sys, time
sys.path.insert(0, "/w")
from cdp import Conn, get

TVT = "ikkplgnegbekkbamfelhaeahnaddgnma"


def find(prefix, kind="page"):
    for t in get("/json/list"):
        if t.get("type") == kind and t.get("url", "").startswith(prefix) and t.get("webSocketDebuggerUrl"):
            return t
    return None


def ensure_page(url):
    t = find(url)
    if t:
        return t
    b = Conn(get("/json/version")["webSocketDebuggerUrl"])
    b.call("Target.createTarget", {"url": url})
    for _ in range(30):
        time.sleep(1)
        t = find(url)
        if t:
            return t
    return None


def ev(t, js, timeout=60):
    c = Conn(t["webSocketDebuggerUrl"])
    r = c.call("Runtime.evaluate", {"expression": js, "userGesture": True, "awaitPromise": True,
                                    "returnByValue": True}, timeout)
    res = r.get("result", {})
    if "exceptionDetails" in res:
        return {"exception": res["exceptionDetails"].get("text", "")[:200],
                "detail": str(res.get("result", {}).get("description", ""))[:300]}
    return res.get("result", {}).get("value", r.get("error"))


cmd = sys.argv[1]
if cmd == "page":
    t = ensure_page("chrome-extension://%s/%s" % (TVT, sys.argv[2]))
    if not t:
        print(json.dumps({"error": "page not found"}))
        sys.exit(0)
    time.sleep(2)
    print(json.dumps(ev(t, sys.argv[3]))[:1500])
elif cmd == "worker":
    t = find("chrome-extension://%s/bg.js" % TVT, "service_worker")
    if not t:
        ensure_page("chrome-extension://%s/options.html" % TVT)
        for _ in range(20):
            time.sleep(1)
            t = find("chrome-extension://%s/bg.js" % TVT, "service_worker")
            if t:
                break
    if not t:
        print(json.dumps({"error": "worker not found", "targets": [(x.get("type"), x.get("url", "")[:70]) for x in get("/json/list")]})[:1500])
        sys.exit(0)
    print(json.dumps(ev(t, sys.argv[2]))[:1500])
elif cmd == "nm":
    t = ensure_page("chrome-extension://%s/t.html" % sys.argv[2])
    if not t:
        print(json.dumps({"error": "nmext page not found"}))
        sys.exit(0)
    for _ in range(20):
        if ev(t, "typeof window.nm", 10) == "function":
            break
        time.sleep(1)
    print(json.dumps(ev(t, sys.argv[3]))[:1500])
