// Helper for the country mode (country.sh), called through DevTools in this page.
//   nm(host, msg, ms)  chrome.runtime.sendNativeMessage; resolves with the answer or the error text and the time taken
window.nm = (host, msg, ms = 15000) => new Promise(resolve => {
  const t0 = Date.now();
  const timer = setTimeout(() => resolve({err: 'no answer in ' + ms + ' ms'}), ms);
  try {
    chrome.runtime.sendNativeMessage(host, msg, resp => {
      clearTimeout(timer);
      const e = chrome.runtime.lastError;
      resolve({resp: resp === undefined ? null : resp, err: e ? e.message : '', ms: Date.now() - t0});
    });
  } catch (e) {
    clearTimeout(timer);
    resolve({err: 'threw: ' + e});
  }
});
window.dl = window.nm;  // sv.py's "ext" command waits until window.dl is a function
