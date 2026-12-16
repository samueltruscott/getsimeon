// canvas-bridge.js — lets the Simeon Chrome extension's mapper.js run here, in the
// Mac app's web view, with nothing in extension/ changed.
//
// mapper.js is written as a Chrome content script. It expects two things this is not:
// a `chrome.runtime` to carry messages, and a browser that will save a file when an
// <a download> is clicked. This stands in for both. Everything else — every Canvas
// API call, the whole export — is mapper.js's own code, running on Canvas's origin
// with the session you signed in with.
//
// It lives in an isolated content world, so none of the overrides below are visible
// to Canvas's own scripts.
(() => {
  if (window.__simeonBridge) return;
  window.__simeonBridge = true;

  const post = body => window.webkit.messageHandlers.simeon.postMessage(body);

  // ── chrome.*, as much of it as mapper.js touches ────────────────────────────
  const listeners = [];
  const waiting = new Map();
  let nextId = 1;

  window.chrome = {
    storage: { local: { set() {}, get(_keys, cb) { if (cb) cb({}); } } },
    runtime: {
      lastError: null,
      onMessage: { addListener: fn => listeners.push(fn) },
      sendMessage(msg, cb) {
        // A file hosted somewhere other than Canvas. The page cannot fetch it (CORS),
        // so the app does, without sending any of your cookies along.
        if (msg && msg.type === 'FETCH_EXTERNAL') {
          const id = nextId++;
          waiting.set(id, cb);
          post({ kind: 'fetchExternal', id, url: msg.url });
          return;
        }
        // Progress, while an export runs.
        if (msg && msg.type === 'SIMEON_EVENT') {
          // all of it: its step or code with their numbers (worded in the app), and a done's problems (review D-2)
        const { type, to, id, ...said } = msg;
        post(Object.assign({ text: '', name: '', file: '' }, said, { kind: msg.kind }));
        }
        return Promise.resolve();
      },
    },
  };

  // The app's answer to a FETCH_EXTERNAL.
  window.__simeonReply = (id, resp) => {
    const cb = waiting.get(id);
    waiting.delete(id);
    if (cb) cb(resp);
  };

  // A request from the app, handed to mapper.js's listener in the shape it expects.
  window.__simeonAsk = msg => new Promise(resolve => {
    let answered = false;
    const reply = r => { if (!answered) { answered = true; resolve(r); } };
    for (const fn of listeners) {
      let kept;
      try { kept = fn(msg, {}, reply); } catch (e) { reply({ ok: false, error: String(e) }); return; }
      if (kept === true) return;                  // the listener will reply later
      if (answered) return;
    }
    if (!answered) resolve({ ok: false, error: 'Nothing answered ' + msg.type + '.' });
  });

  // ── the finished zip ────────────────────────────────────────────────────────
  // mapper.js hands it to the browser by clicking an <a download>. Here that would
  // do nothing, so the click is caught and the bytes go to the app, which writes the
  // file. Only anchors pointing at a blob this bridge made are caught; everything
  // else on the page clicks as usual.
  const blobs = new Map();
  const makeURL = URL.createObjectURL.bind(URL);
  URL.createObjectURL = blob => {
    const url = makeURL(blob);
    if (blob instanceof Blob) blobs.set(url, blob);
    return url;
  };
  const realClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    const blob = blobs.get(this.href);
    if (blob && this.download) { blobs.delete(this.href); ship(blob, this.download); return; }
    return realClick.call(this);
  };

  // Base64 in slices: a course with its files runs to tens of megabytes, and one
  // string that size across the bridge is asking for trouble.
  async function ship(blob, filename) {
    try {
      const bytes = new Uint8Array(await blob.arrayBuffer());
      const CHUNK = 3 * 1024 * 1024;
      const chunks = Math.max(1, Math.ceil(bytes.length / CHUNK));
      post({ kind: 'zipStart', file: filename, size: bytes.length, chunks });
      for (let i = 0; i < chunks; i++) {
        const slice = bytes.subarray(i * CHUNK, (i + 1) * CHUNK);
        let s = '';
        for (let j = 0; j < slice.length; j += 0x8000) {
          s += String.fromCharCode.apply(null, slice.subarray(j, j + 0x8000));
        }
        post({ kind: 'zipChunk', index: i, data: btoa(s) });
      }
      post({ kind: 'zipEnd' });
    } catch (e) {
      post({ kind: 'error', text: 'The export could not be handed over: ' + ((e && e.message) || e) });
    }
  }

  post({ kind: 'ready', host: location.host });
})();
