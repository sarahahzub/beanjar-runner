// Helpers for the saveas mode (sv.sh), called through DevTools in this page. Each returns a short object.
//   dl(url, filename, saveAs, ms)  chrome.downloads.download, then waits until it is no longer in progress
//   resume(id, ms)                 chrome.downloads.resume, then waits the same way
//   find(query)                    chrome.downloads.search
const sleep = ms => new Promise(r => setTimeout(r, ms));

function brief(d) {
  if (!d) return null;
  return {id: d.id, file: d.filename, state: d.state, error: d.error || '', bytes: d.bytesReceived,
          total: d.totalBytes, exists: d.exists, canResume: d.canResume, danger: d.danger};
}

async function waitDone(id, ms) {
  const end = Date.now() + ms;
  let d;
  while (Date.now() < end) {
    [d] = await chrome.downloads.search({id});
    if (d && d.state !== 'in_progress') break;
    await sleep(500);
  }
  return d;
}

window.dl = async (url, filename, saveAs, ms = 30000) => {
  let id;
  try {
    id = await chrome.downloads.download({url, filename, saveAs, conflictAction: 'uniquify'});
  } catch (e) {
    return {err: String(e)};
  }
  if (id === undefined) return {err: 'no id'};
  return brief(await waitDone(id, ms));
};

window.resume = async (id, ms = 30000) => {
  try {
    await chrome.downloads.resume(id);
  } catch (e) {
    return {err: String(e)};
  }
  return brief(await waitDone(id, ms));
};

window.find = async query => (await chrome.downloads.search(query)).map(brief);
