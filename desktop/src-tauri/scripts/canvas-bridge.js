// canvas-bridge.js, the desktop app's: lets the Simeon extension's mapper.js run in the app's
// Canvas window, with nothing in extension/ changed (local/mac-app/Resources/canvas-bridge.js is
// the Mac app's, for WebKit's message handlers; this one goes through Tauri's invoke).
//
// mapper.js is a Chrome content script: it expects a `chrome.runtime` to carry messages, and a
// browser that saves a file when an <a download> is clicked. This stands in for both. The only
// thing it may send the app is `canvas_message`, and only from this window (capabilities/canvas.json).
(() => {
  if (window.__simeonBridge) return;
  window.__simeonBridge = true;

  const post = body => window.__TAURI_INTERNALS__.invoke('canvas_message', { body });

  const listeners = [];
  const waiting = new Map();
  let nextId = 1;

  // added to, never replaced: on Windows, window.chrome.webview is how the app's window talks
  window.chrome = window.chrome || {};
  window.chrome.storage = { local: { set() {}, get(_keys, cb) { if (cb) cb({}); } } };
  window.chrome.runtime = {
    lastError: null,
    onMessage: { addListener: fn => listeners.push(fn) },
    sendMessage(msg, cb) {
      // a file hosted off Canvas: the page can't fetch it (CORS), so the app does, with no cookies
      if (msg && msg.type === 'FETCH_EXTERNAL') {
        const id = nextId++;
        waiting.set(id, cb);
        post({ kind: 'fetchExternal', id, url: msg.url });
        return;
      }
      if (msg && msg.type === 'SIMEON_EVENT') {
        // all of it: its step or code with their numbers (worded in the app), and a done's problems (review D-2)
        const { type, to, id, ...said } = msg;
        post(Object.assign({ text: '', name: '', file: '' }, said, { kind: msg.kind }));
      }
      return Promise.resolve();
    },
  };

  window.__simeonReply = (id, resp) => {
    const cb = waiting.get(id);
    waiting.delete(id);
    if (cb) cb(resp);
  };

  // A Canvas file (/files/<id>/download): Canvas sends it on to Amazon's S3, which this window's
  // Chromium won't let the page read (the extension can, with its host permission). The app
  // fetches it instead, with this window's Canvas sign-in, and hands back the bytes in pieces;
  // mapper.js gets an ordinary Response.
  const parts = new Map();
  window.__simeonPart = (id, b64) => {
    const s = atob(b64), bytes = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i);
    if (!parts.has(id)) parts.set(id, []);
    parts.get(id).push(bytes);
  };
  const realFetch = window.fetch.bind(window);
  const FILE_RE = /^\/(courses\/\d+\/)?files\/\d+\/download/;
  window.fetch = function (input, init) {
    let url;
    try { url = new URL(typeof input === 'string' ? input : input.url, location.href); } catch (_) { return realFetch(input, init); }
    const method = ((init && init.method) || (input && input.method) || 'GET').toUpperCase();
    if (method !== 'GET' || url.host !== location.host || !FILE_RE.test(url.pathname)) return realFetch(input, init);
    return new Promise((resolve, reject) => {
      const id = nextId++;
      waiting.set(id, r => {
        const got = parts.get(id) || [];
        parts.delete(id);
        if (!r || !r.ok) return reject(new TypeError('Failed to fetch'));
        const headers = { 'Content-Type': r.contentType || 'application/octet-stream' };
        if (r.rateLimit) headers['X-Rate-Limit-Remaining'] = r.rateLimit;
        const ok = r.status >= 200 && r.status < 300;
        resolve(new Response(ok ? new Blob(got) : null, { status: r.status, headers }));
      });
      post({ kind: 'fetchFile', id, url: url.href });
    });
  };

  // a request from the app, handed to mapper.js's listener; the answer goes back as a message
  window.__simeonAsk = (id, msg) => new Promise(resolve => {
    let answered = false;
    const reply = r => { if (!answered) { answered = true; resolve(r); } };
    for (const fn of listeners) {
      let kept;
      try { kept = fn(msg, {}, reply); } catch (e) { reply({ ok: false, error: String(e) }); break; }
      if (kept === true || answered) break;
    }
    if (!answered && !listeners.length) resolve({ ok: false, error: 'Nothing answered ' + msg.type + '.' });
  }).then(data => post({ kind: 'answer', id, data }));

  // the finished zip: mapper.js clicks an <a download>; the bytes go to the app instead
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

  async function ship(blob, filename) {
    try {
      const bytes = new Uint8Array(await blob.arrayBuffer());
      const CHUNK = 3 * 1024 * 1024;
      const chunks = Math.max(1, Math.ceil(bytes.length / CHUNK));
      await post({ kind: 'zipStart', file: filename, size: bytes.length, chunks });
      for (let i = 0; i < chunks; i++) {
        const slice = bytes.subarray(i * CHUNK, (i + 1) * CHUNK);
        let s = '';
        for (let j = 0; j < slice.length; j += 0x8000) s += String.fromCharCode.apply(null, slice.subarray(j, j + 0x8000));
        await post({ kind: 'zipChunk', index: i, data: btoa(s) });
      }
      await post({ kind: 'zipEnd' });
    } catch (e) {
      post({ kind: 'error', text: 'The export could not be handed over: ' + ((e && e.message) || e) });
    }
  }

  post({ kind: 'ready', host: location.host });
})();
