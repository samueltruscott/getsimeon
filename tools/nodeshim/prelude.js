// The bit of Node that Simeon's checks use, on JavaScriptCore (see ./node). Loaded first, in the same
// global scope as the script; arguments = [script, …args].
(function(g){
  const script = arguments.length ? arguments[0] : "";
  const argv = Array.prototype.slice.call(g.arguments || []);
  const norm = p => { const out = []; p.split("/").forEach((s, i) => { if(s === "..") { if(out.length > 1) out.pop(); } else if(s !== "." && (s !== "" || i === 0)) out.push(s); }); return out.join("/") || "/"; };
  const path = {
    join: (...a) => norm(a.filter(Boolean).join("/")),
    resolve: (...a) => { let r = ""; a.forEach(x => { r = x.startsWith("/") ? x : r + "/" + x; }); return norm(r); },
    dirname: p => { const n = norm(p); const i = n.lastIndexOf("/"); return i <= 0 ? "/" : n.slice(0, i); },
    basename: (p, ext) => { let b = p.split("/").pop(); return ext && b.endsWith(ext) ? b.slice(0, -ext.length) : b; },
    extname: p => { const b = p.split("/").pop(); const i = b.lastIndexOf("."); return i > 0 ? b.slice(i) : ""; },
    sep: "/",
  };
  const fs = {
    readFileSync: (p, enc) => g.readFile(String(p)),
    writeFileSync: (p, d) => g.writeFile(String(p), typeof d === "string" ? d : String.fromCharCode.apply(null, Array.from(d))),
    existsSync: p => { try{ g.readFile(String(p)); return true; }catch(e){ return false; } },
  };
  class Buf extends Uint8Array {
    toString(enc){ let s = ""; for(let i = 0; i < this.length; i++) s += String.fromCharCode(this[i]); return s; }
  }
  const Buffer = { from: x => typeof x === "string" ? Buf.from(Array.from(x, c => c.charCodeAt(0) & 255)) : Buf.from(x),
                   isBuffer: x => x instanceof Buf };
  const fmt = a => a.map(x => typeof x === "string" ? x : (() => { try{ return JSON.stringify(x); }catch(e){ return String(x); } })()).join(" ");
  g.console = { log: (...a) => g.print(fmt(a)), info: (...a) => g.print(fmt(a)), warn: (...a) => g.print(fmt(a)), error: (...a) => g.print(fmt(a)) };
  g.process = { argv: ["node"].concat(argv), env: {}, exit: c => { if(c){ throw new Error("SIMEON_EXIT " + c); } g.quit(0); }, platform: "darwin", stdout: { write: s => g.print(String(s).replace(/\n$/, "")) } };
  g.Buffer = Buffer;
  g.global = g;
  if(typeof g.TextEncoder !== "function") g.TextEncoder = class { encode(str){ const out = [];
      for(const ch of String(str)){ let c = ch.codePointAt(0);
        if(c < 0x80) out.push(c);
        else if(c < 0x800) out.push(0xc0 | c >> 6, 0x80 | c & 63);
        else if(c < 0x10000) out.push(0xe0 | c >> 12, 0x80 | c >> 6 & 63, 0x80 | c & 63);
        else out.push(0xf0 | c >> 18, 0x80 | c >> 12 & 63, 0x80 | c >> 6 & 63, 0x80 | c & 63); }
      return new Uint8Array(out); } };
  if(typeof g.TextDecoder !== "function") g.TextDecoder = class { decode(b){ b = b || []; let s = "", i = 0;
      while(i < b.length){ const c = b[i++];
        if(c < 0x80) s += String.fromCharCode(c);
        else if(c < 0xe0) s += String.fromCharCode((c & 31) << 6 | b[i++] & 63);
        else if(c < 0xf0) s += String.fromCharCode((c & 15) << 12 | (b[i++] & 63) << 6 | b[i++] & 63);
        else s += String.fromCodePoint((c & 7) << 18 | (b[i++] & 63) << 12 | (b[i++] & 63) << 6 | b[i++] & 63); }
      return s; } };
  g.__filename = argv[0] || "";
  g.__dirname = argv[0] ? path.dirname(argv[0]) : ".";
  const mods = { fs, path, "node:fs": fs, "node:path": path };
  g.require = m => { if(mods[m]) return mods[m]; throw new Error("node (Simeon's stand-in): no module " + m); };
  if(typeof g.setTimeout !== "function") g.setTimeout = (f) => 0;
  if(typeof g.setInterval !== "function") g.setInterval = () => 0;
  if(typeof g.clearTimeout !== "function") g.clearTimeout = () => {};
})(this);
