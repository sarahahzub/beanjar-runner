#!/usr/bin/env python3
# CDP helper for MODE=country (country.sh). Prints one JSON line.
#   cc.py engines     chrome://settings/searchEngines: the search engines Chrome offers (defaults, * = the default
#                     one), the other entries' count, through the settings page's own message (getSearchEnginesList)
#   cc.py internals   chrome://regional-capabilities-internals text (the country Chrome uses), if the page exists
#   cc.py targets     every target's type and URL (a search engine choice dialog shows up here)
import json, sys, time
sys.path.insert(0, "/w")
from cdp import Conn, get


def open_tab(url):
    b = Conn(get("/json/version")["webSocketDebuggerUrl"])
    r = b.call("Target.createTarget", {"url": url})
    tid = r.get("result", {}).get("targetId", "")
    for _ in range(30):
        time.sleep(1)
        for t in get("/json/list"):
            if t.get("id") == tid and t.get("webSocketDebuggerUrl"):
                return b, tid, t
    return b, tid, None


def ev(c, js, timeout=30):
    r = c.call("Runtime.evaluate", {"expression": js, "awaitPromise": True, "returnByValue": True}, timeout)
    res = r.get("result", {})
    if "exceptionDetails" in res:
        return {"exception": res["exceptionDetails"].get("text", "")[:200],
                "detail": str(res.get("result", {}).get("description", ""))[:300]}
    return res.get("result", {}).get("value", r.get("error"))


def close(b, tid):
    try:
        b.call("Target.closeTarget", {"targetId": tid}, 10)
    except Exception:
        pass


cmd = sys.argv[1]
if cmd == "engines":
    b, tid, t = open_tab("chrome://settings/searchEngines")
    if not t:
        print(json.dumps({"error": "settings tab not found"}))
        sys.exit(0)
    c = Conn(t["webSocketDebuggerUrl"])
    out = None
    for _ in range(15):
        time.sleep(1)
        out = ev(c, """(async () => {
  const m = await import('chrome://resources/js/cr.js');
  const r = await m.sendWithPromise('getSearchEnginesList');
  const name = e => e.name + (e.default ? '*' : '');
  return {defaults: r.defaults.map(name), actives: r.actives.map(name), others: r.others.length};
})()""")
        if isinstance(out, dict) and "defaults" in out:
            break
    close(b, tid)
    print(json.dumps(out)[:1500])
elif cmd == "internals":
    b, tid, t = open_tab("chrome://regional-capabilities-internals")
    if not t:
        print(json.dumps({"error": "internals tab not found"}))
        sys.exit(0)
    time.sleep(4)
    c = Conn(t["webSocketDebuggerUrl"])
    txt = ev(c, "location.href + ' | ' + document.body.innerText.replace(/\\s+/g, ' ').slice(0, 600)")
    close(b, tid)
    print(json.dumps(txt)[:1500])
elif cmd == "targets":
    print(json.dumps([(t.get("type"), t.get("url", "")[:90]) for t in get("/json/list")])[:1500])
