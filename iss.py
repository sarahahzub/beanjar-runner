#!/usr/bin/env python3
# CDP helper for MODE=issues (iss.sh). Prints one JSON line.
#   iss.py eval JS            Runtime.evaluate with a user gesture, awaitPromise
#   iss.py nav URL            navigate the page, wait for load
#   iss.py downloads          chrome://downloads: the text of each item (through the shadow roots)
import json, sys, time
sys.path.insert(0, "/w")
from cdp import Conn, page

c = Conn(page()["webSocketDebuggerUrl"])
def ev(js, t=90):
    r = c.call("Runtime.evaluate", {"expression": js, "userGesture": True, "awaitPromise": True, "returnByValue": True}, t)
    res = r.get("result", {})
    if "exceptionDetails" in res:
        return {"exception": res["exceptionDetails"].get("text", "")[:200]}
    return res.get("result", {}).get("value", r.get("error"))
cmd = sys.argv[1]
if cmd == "eval":
    print(json.dumps(ev(sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 90))[:1500])
elif cmd == "nav":
    c.call("Page.enable")
    c.call("Page.navigate", {"url": sys.argv[2]})
    for _ in range(40):
        time.sleep(1)
        try:
            if ev("document.readyState") == "complete":
                break
        except Exception:
            pass
    print(json.dumps({"url": ev("location.href"), "ready": ev("document.readyState")}))
elif cmd == "downloads":
    c.call("Page.navigate", {"url": "chrome://downloads"})
    time.sleep(4)
    print(json.dumps(ev("""(() => { const out = [];
  const walk = n => { if (!n) return; if (n.tagName === 'DOWNLOADS-ITEM') { out.push((n.shadowRoot || n).textContent.replace(/\\s+/g, ' ').trim().slice(0, 300)); return; }
    if (n.shadowRoot) walk(n.shadowRoot); for (const k of n.children || []) walk(k); };
  walk(document.body); return out.length ? out : 'no items: ' + document.body.innerText.slice(0, 200); })()""")))
