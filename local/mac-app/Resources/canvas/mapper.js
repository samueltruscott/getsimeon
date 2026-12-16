// mapper.js — exports a Canvas course as a folder of notes plus its files (content script)
//
// Runs in every Canvas tab. The Simeon app asks for a course list and exports through
// bridge.js → background.js → here, so every Canvas API call is made from Canvas's own
// origin with the user's own session. JSZip is loaded before this script (manifest).

(function () {
  // background.js may inject this into a Canvas tab that was open before the extension
  // was installed or reloaded. Never run twice in one tab.
  if (window.__simeonMapper) return;
  window.__simeonMapper = true;

  // Remember which Canvas this is, so Simeon can open it when no Canvas tab is open.
  try { chrome.storage.local.set({ canvasHost: location.host }); } catch {}

  // ── Utilities ──────────────────────────────────────────────────────────────

  // Polite to Canvas: at most three requests at a time across the whole export; when Canvas
  // says to slow down (429, or 403 "Rate Limit Exceeded"), wait longer each time and try again;
  // and when its X-Rate-Limit-Remaining runs low, pause before carrying on.
  const CANVAS_AT_ONCE = 3;
  let inFlight = 0;
  const waiting = [];
  const pause = ms => new Promise(r => setTimeout(r, ms));
  function slot() {
    if (inFlight < CANVAS_AT_ONCE) { inFlight++; return Promise.resolve(); }
    return new Promise(r => waiting.push(r));          // handed the slot directly on release
  }
  function release() { const next = waiting.shift(); if (next) next(); else inFlight--; }
  async function cfetch(url, opts) {
    for (let attempt = 0; ; attempt++) {
      await slot();
      let res;
      try { res = await fetch(url, opts); } finally { release(); }
      const limited = res.status === 429 ||
        (res.status === 403 && /rate limit/i.test(await res.clone().text().catch(() => '')));
      if (limited && attempt < 5) { await pause(Math.min(30000, 1000 * 2 ** attempt)); continue; }
      const left = parseFloat(res.headers.get('X-Rate-Limit-Remaining'));
      if (!isNaN(left) && left < 150) await pause(left < 50 ? 3000 : 1000);
      return res;
    }
  }

  // What went wrong during an export, so a partial one says so (course.json's export_problems, and the done
  // message). A list Canvas hides from the student (403/404 on its first page: the Files or Pages tab off) is
  // usual, and noted apart; one cut short part-way, or failing with anything else, is a problem. Canvas answers
  // 401 both when the sign-in ran out and when one thing is closed to the student, so a 401 is checked against
  // /users/self (stillSignedIn) before the export stops. Set by generateMap; null outside an export.
  let PROBLEMS = null;
  const signInError = () => Object.assign(new Error('Your Canvas sign-in has run out. Sign in to Canvas again, then get the course again.'), { login: true, code: 'login' });
  async function stillSignedIn() {
    if (!PROBLEMS || !PROBLEMS.saw401) return;
    PROBLEMS.saw401 = false;
    const me = await cfetch('/api/v1/users/self', { credentials: 'include' }).catch(() => null);
    if (me && me.status === 401) throw signInError();
  }

  async function fetchAll(path, label) {
    let url = path.startsWith('http') ? path : `https://${location.host}${path}`;
    const results = [];
    let page = 0;
    while (url) {
      const res = await cfetch(url, { credentials: 'include' });
      page++;
      if (!res.ok) {
        if (res.status === 401 && PROBLEMS) PROBLEMS.saw401 = true;
        if (PROBLEMS && label) {
          if (page === 1 && [401, 403, 404].includes(res.status)) PROBLEMS.hidden.push({ list: label, status: res.status });
          else PROBLEMS.lists_cut_short.push({ list: label, status: res.status, page, kept: results.length });
        }
        break;
      }
      const data = await res.json();
      if (Array.isArray(data)) results.push(...data);
      const link = res.headers.get('Link');
      url = link?.match(/<([^>]+)>;\s*rel="next"/)?.[1] ?? null;
    }
    return results;
  }

  function safeName(str) {
    return (str || 'Untitled')
      .replace(/[/\\:*?"<>|#]/g, '-')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 100);
  }

  // One segment of a path in the zip: no separators or characters Windows refuses, never "." or "..", no trailing
  // dot or space, not a name Windows reserves, and not too long (the extension kept). '#' is fine in a file name.
  const RESERVED = /^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$/i;
  function safeSegment(str, max = 100) {
    let s = String(str ?? '').replace(/[\u0000-\u001f/\\:*?"<>|]/g, '-').replace(/\s+/g, ' ').trim();
    if (s.length > max) {
      const dot = s.lastIndexOf('.'), ext = dot > 0 && s.length - dot <= 8 ? s.slice(dot) : '';
      s = s.slice(0, max - ext.length).trim() + ext;
    }
    s = s.replace(/[. ]+$/, '');
    if (!s || s === '.' || s === '..') s = '_';
    if (RESERVED.test(s)) s = '_' + s;
    return s;
  }

  // Names already used in one folder of the zip, case aside (JSZip replaces an entry of the same name, and a Mac
  // or Windows disk can't hold two that differ only in case): a clash gets " (2)", " (3)" before the extension.
  function namer(reserved = []) {
    const used = new Set(reserved.map(n => n.toLowerCase()));
    return name => {
      const dot = name.lastIndexOf('.'), stem = dot > 0 ? name.slice(0, dot) : name, ext = dot > 0 ? name.slice(dot) : '';
      let out = name;
      for (let n = 2; used.has(out.toLowerCase()); n++) out = `${stem} (${n})${ext}`;
      used.add(out.toLowerCase());
      return out;
    };
  }

  // The note each assignment, page, discussion and announcement was saved as, for links to it. Set by generateMap.
  let NOTES = { byId: new Map(), byTitle: new Map() };
  function noteLink(folder, title, id) {
    const n = (id != null && NOTES.byId.get(`${folder}:${id}`)) || NOTES.byTitle.get(`${folder}:${safeName(title).toLowerCase()}`);
    return `[[${folder}/${n || safeName(title)}]]`;
  }

  function fmtDate(iso) {
    if (!iso) return null;
    try {
      return new Date(iso).toLocaleDateString('en-US', {
        year: 'numeric', month: 'long', day: 'numeric',
        timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
      });
    } catch { return iso; }
  }

  // ── HTML → Markdown ────────────────────────────────────────────────────────

  function htmlToMd(html) {
    if (!html) return '';
    const doc = new DOMParser().parseFromString(html, 'text/html');
    return nodeToMd(doc.body).replace(/\n{3,}/g, '\n\n').trim();
  }

  function nodeToMd(node) {
    if (node.nodeType === Node.TEXT_NODE) return node.textContent;
    if (node.nodeType !== Node.ELEMENT_NODE) return '';

    const tag = node.tagName.toLowerCase();
    const ch = () => Array.from(node.childNodes).map(nodeToMd).join('');

    switch (tag) {
      case 'h1': return `\n# ${ch().trim()}\n\n`;
      case 'h2': return `\n## ${ch().trim()}\n\n`;
      case 'h3': return `\n### ${ch().trim()}\n\n`;
      case 'h4': return `\n#### ${ch().trim()}\n\n`;
      case 'h5': return `\n##### ${ch().trim()}\n\n`;
      case 'h6': return `\n###### ${ch().trim()}\n\n`;
      case 'p':  return `\n${ch().trim()}\n\n`;
      case 'br': return '\n';
      case 'hr': return '\n---\n\n';
      case 'strong':
      case 'b': { const t = ch().trim(); return t ? `**${t}**` : ''; }
      case 'em':
      case 'i':  { const t = ch().trim(); return t ? `*${t}*` : ''; }
      case 'a': {
        const href = node.getAttribute('href') || '';
        const text = ch().trim() || href;
        return href ? `[${text}](${href})` : text;
      }
      case 'ul': {
        const items = Array.from(node.children)
          .filter(c => c.tagName === 'LI')
          .map(li => `- ${nodeToMd(li).trim()}`)
          .join('\n');
        return `\n${items}\n\n`;
      }
      case 'ol': {
        const items = Array.from(node.children)
          .filter(c => c.tagName === 'LI')
          .map((li, i) => `${i + 1}. ${nodeToMd(li).trim()}`)
          .join('\n');
        return `\n${items}\n\n`;
      }
      case 'li': return ch();
      case 'blockquote': {
        const inner = ch().trim().split('\n').map(l => `> ${l}`).join('\n');
        return `\n${inner}\n\n`;
      }
      case 'code': {
        if (node.parentElement?.tagName === 'PRE') return ch();
        return `\`${ch()}\``;
      }
      case 'pre': {
        const lang = node.querySelector('code')?.className?.match(/language-(\w+)/)?.[1] || '';
        const inner = node.querySelector('code') ? nodeToMd(node.querySelector('code')) : ch();
        return `\n\`\`\`${lang}\n${inner}\n\`\`\`\n\n`;
      }
      case 'table': {
        const rows = Array.from(node.querySelectorAll('tr'));
        if (!rows.length) return '';
        const cell = td => nodeToMd(td).trim().replace(/\|/g, '\\|');
        const lines = rows.map((row, i) => {
          const cells = Array.from(row.querySelectorAll('th, td')).map(cell);
          const line = `| ${cells.join(' | ')} |`;
          return i === 0 ? `${line}\n| ${cells.map(() => '---').join(' | ')} |` : line;
        });
        return `\n${lines.join('\n')}\n\n`;
      }
      case 'img': {
        const alt = node.getAttribute('alt') || 'image';
        const src = node.getAttribute('src') || '';
        return `![${alt}](${src})`;
      }
      case 'script':
      case 'style':
      case 'noscript': return '';
      default: return ch();
    }
  }

  // ── Frontmatter ────────────────────────────────────────────────────────────

  function fm(obj) {
    const lines = ['---'];
    for (const [k, v] of Object.entries(obj)) {
      if (v === null || v === undefined) continue;
      if (Array.isArray(v)) lines.push(`${k}: [${v.map(i => `"${i}"`).join(', ')}]`);
      else lines.push(`${k}: ${typeof v === 'string' ? `"${v.replace(/"/g, '\\"')}"` : v}`);
    }
    lines.push('---\n');
    return lines.join('\n');
  }

  // ── Note builders ──────────────────────────────────────────────────────────

  function courseIndexMd(course, modules, assignments, pageDetails, discussions, announcements, files, externalCount = 0) {
    const out = [
      fm({ type: 'index', course: course.course_code || course.name, created: new Date().toISOString() }),
      `# ${course.name}\n`,
      `**Code:** ${course.course_code || '—'}  `,
      `**URL:** [Open in Canvas](https://${location.host}/courses/${course.id})\n`,
      '---\n',
    ];
    const section = (label, items, fn) => {
      if (!items.length) return;
      out.push(`## ${label} (${items.length})\n`);
      items.forEach(fn);
      out.push('');
    };
    section('Modules', modules, (m, i) =>
      out.push(`- [[Modules/${String(modules.indexOf(m) + 1).padStart(2, '0')} - ${safeName(m.name)}]]`));
    section('Assignments', assignments, a => {
      const due = a.due_at ? ` · Due ${fmtDate(a.due_at)}` : '';
      out.push(`- ${noteLink('Assignments', a.name, a.id)}${due}`);
    });
    section('Pages', pageDetails, p => out.push(`- ${noteLink('Pages', p.title, p.url)}`));
    section('Discussions', discussions, d => out.push(`- ${noteLink('Discussions', d.title, d.id)}`));
    section('Announcements', announcements, a => out.push(`- ${noteLink('Announcements', a.title, a.id)}`));
    if (files.length) out.push(`## Files (${files.length})\n\nSee [[Files/Files Index]]\n`);
    if (externalCount) out.push(`## External Files (${externalCount})\n\nSee [[Files/External Files]]\n`);
    return out.join('\n');
  }

  function mapMd(course, modules) {
    const lines = [
      `# Course Map — ${course.name}\n`,
      '```mermaid',
      'graph TD',
    ];
    const cNode = `Course["${course.name.replace(/"/g, "'").slice(0, 40)}"]`;
    modules.forEach((m, mi) => {
      const mId = `M${mi}`;
      lines.push(`  ${cNode} --> ${mId}["${m.name.replace(/"/g, "'").slice(0, 40)}"]`);
      (m.items || []).slice(0, 6).forEach((item, ii) => {
        const label = (item.title || item.type || 'Item').replace(/"/g, "'").slice(0, 35);
        lines.push(`  ${mId} --> ${mId}I${ii}["${label}"]`);
      });
      if ((m.items || []).length > 6)
        lines.push(`  ${mId} --> ${mId}X["…+${m.items.length - 6} more"]`);
    });
    lines.push('```\n');
    return lines.join('\n');
  }

  function moduleMd(course, mod, i) {
    const out = [
      fm({ type: 'module', course: course.course_code || course.name, position: i + 1,
           url: `https://${location.host}/courses/${course.id}/modules` }),
      `# ${mod.name}\n`,
      `**Module ${i + 1}** · [[Course Index]]\n\n---\n`,
    ];
    if (mod.items?.length) {
      out.push(`## Items (${mod.items.length})\n`);
      mod.items.forEach(item => {
        const title = item.title || item.type || 'Item';
        const type = (item.type || '').toLowerCase();
        let link = title;
        if (type === 'assignment') link = noteLink('Assignments', title, item.content_id);
        else if (type === 'quiz') link = noteLink('Assignments', title);
        else if (type === 'page' || type === 'wiki_page') link = noteLink('Pages', title, item.page_url);
        else if (type === 'discussion' || type === 'discussion_topic') link = noteLink('Discussions', title, item.content_id);
        const ext = item.external_url ? ` ([link](${item.external_url}))` : '';
        const indent = '  '.repeat(item.indent || 0);
        out.push(`${indent}- ${link}${ext}`);
      });
    }
    return out.join('\n') + '\n';
  }

  function assignmentMd(course, a) {
    const out = [
      fm({ type: 'assignment', course: course.course_code || course.name,
           points: a.points_possible ?? null, due: a.due_at ?? null,
           url: a.html_url || `https://${location.host}/courses/${course.id}/assignments/${a.id}`,
           tags: ['canvas', 'assignment'] }),
      `# ${a.name}\n`,
    ];
    const meta = [];
    if (a.points_possible != null) meta.push(`**Points:** ${a.points_possible}`);
    if (a.due_at) meta.push(`**Due:** ${fmtDate(a.due_at)}`);
    if (a.submission_types?.length) meta.push(`**Submit via:** ${a.submission_types.join(', ')}`);
    if (meta.length) out.push(meta.join(' | ') + '\n');
    out.push(`[[Course Index]]\n\n---\n`);
    out.push(a.description ? htmlToMd(a.description) : '*No description provided.*');
    // The rubric, when there is one: the lecturer's own marking scheme
    if (Array.isArray(a.rubric) && a.rubric.length) {
      out.push('\n## Rubric\n');
      a.rubric.forEach(c => {
        out.push(`- **${c.description || 'Criterion'}** (${c.points ?? '?'} pts)${c.long_description ? ': ' + c.long_description : ''}`);
        (c.ratings || []).forEach(r => out.push(`  - ${r.points ?? '?'} pts: ${r.description || ''}${r.long_description ? ' — ' + r.long_description : ''}`));
      });
    }
    return out.join('\n') + '\n';
  }

  // The course calendar's own events: the exam, its room, review sessions
  function calendarMd(course, events) {
    const out = [
      fm({ type: 'calendar', course: course.course_code || course.name, tags: ['canvas', 'calendar'] }),
      `# Calendar — ${course.name}\n`,
      `[[Course Index]]\n\n---\n`,
    ];
    // the same session booked in several rooms (one per seminar group) is one entry, with its rooms
    const byKey = new Map();
    events.slice().sort((a, b) => String(a.start_at).localeCompare(String(b.start_at))).forEach(e => {
      const k = `${e.title}|${String(e.start_at).slice(0, 10)}`;
      const cur = byKey.get(k) || byKey.set(k, { e, rooms: new Set(), notes: new Set() }).get(k);
      if (e.location_name) cur.rooms.add(e.location_name);
      const d = e.description ? htmlToMd(e.description).split('\n').filter(l => l.trim() && !/booking|TimeEdit|course staff/i.test(l)).join(' ').trim() : '';
      if (d) cur.notes.add(d);
    });
    const isExam = t => /exam(?!ple)|tenta|omtenta|resit|re-?take|tentamen|midterm|dugga/i.test(t || '');
    const all = [...byKey.values()], exams = all.filter(x => isExam(x.e.title)), rest = all.filter(x => !isExam(x.e.title));
    const entry = ({ e, rooms, notes }) => {
      const when = [fmtDate(e.start_at), e.end_at && String(e.end_at).slice(0, 10) !== String(e.start_at).slice(0, 10) ? fmtDate(e.end_at) : ''].filter(Boolean).join(' – ');
      const r = [...rooms].filter(x => !/not selected/i.test(x));
      return `- **${e.title || 'Event'}**${when ? ` · ${when}` : ''}${r.length ? ` · ${r.join(', ')}` : ''}${notes.size ? ` · ${[...notes].join('; ')}` : ''}`;
    };
    if (exams.length) { out.push('## Exams\n'); exams.forEach(x => out.push(entry(x))); out.push(''); }
    if (rest.length) { out.push('## Sessions\n'); rest.forEach(x => out.push(entry(x))); }
    return out.join('\n') + '\n';
  }

  // How the course is graded: each assignment group and its weight
  function gradingMd(course, groups) {
    const weighted = !!course.apply_assignment_group_weights;
    const out = [
      fm({ type: 'grading', course: course.course_code || course.name, weighted, tags: ['canvas', 'grading'] }),
      `# Grading — ${course.name}\n`,
      `[[Course Index]]\n\n---\n`,
      weighted ? 'The final grade is weighted by these groups.\n' : 'Canvas does not weight these groups: how the grade is made up is probably in the syllabus.\n',
    ];
    groups.filter(g => (g.assignments || []).length).sort((a, b) => (a.position || 0) - (b.position || 0)).forEach(g => {
      out.push(`## ${g.name}${weighted && g.group_weight != null ? ` — ${g.group_weight}%` : ''}\n`);
      (g.assignments || []).forEach(a => out.push(`- ${a.name}${a.points_possible != null ? ` (${a.points_possible} pts)` : ''}${a.due_at ? `, due ${fmtDate(a.due_at)}` : ''}`));
      out.push('');
    });
    return out.join('\n') + '\n';
  }

  // What a file is, from its name, folder and module: for course.json, so a build starts
  // knowing the lectures from the past papers. A guess, marked as one; "other" when unsure.
  const KINDS = [
    ['info', /syllabus|kursplan|kurs-?pm|course.?(outline|description|pm|guide)|exam.?info|studiehandleiding/i],
    ['solutions', /solution|answer|l[öo]sning|facit|suggested|marking|rättningsmall|antwoord|uitwerking|\bkey\b/i],
    ['exam', /exam(?!ple)|tenta|midterm|\bfinals?\b|resit|re-?exam|omtenta|past.?paper|\bmock\b|tentamen|\bprov\b|dugga|\bquiz/i],
    ['seminar', /seminar|tutorial|exercise|övning|problem.?set|workshop|\bcase\b|werkcollege|opgave/i],
    ['case', /annual.?(and.?sustainability.?)?report|sustainability.?report|[åa]rsredovisning|jaarverslag|10-?k\b|\.xlsx?$|\.csv$|\.dta$|\.do$|\.sav$|\.rds?$|\.ipynb$/i],
    ['reading', /reading|article|artikel|litteratur|literature|journal/i],
    ['assignment', /assignment|inl[äa]mning|uppgift|homework|problem.?set|opdracht/i],
    ['lecture', /lecture|f[öo]rel[äa]sning|slides|\blec\b|\bL\s?\d|\bF\s?\d|college|hoorcollege|chapter|kapitel/i],
  ];
  function classifyFile(name, path, moduleName) {
    for (const where of [name, path, moduleName || '']) {
      for (const [kind, re] of KINDS) if (re.test(where)) return kind;
    }
    return 'other';
  }
  // A name's stem without the words that tell an exam's solutions apart, for pairing them
  const pairWords = name => new Set(String(name).toLowerCase().replace(/\.[a-z0-9]+$/, '')
    .replace(/[^a-z0-9]+/g, ' ').replace(/\bs(\d+)\b/g, 'seminar $1').split(' ').filter(w => w && !/^(solutions?|answers?|l[öo]sningar?|facit|suggested|short|marking|scheme|with|med|key|uitwerkingen?|final|version|v\d+|be\d{3}|\d{3})$/.test(w)));
  // one name's words all in the other's (a year or course code on one side only is fine)
  const pairs = (a, b) => { const A = pairWords(a), B = pairWords(b); if (!A.size || !B.size) return false;
    const [x, y] = A.size <= B.size ? [A, B] : [B, A];
    return [...x].every(w => y.has(w)) && [...y].filter(w => !x.has(w)).every(w => /^(19|20)\d\d$/.test(w)); };
  // A name's stem without version marks, for finding older copies of the same file
  const versionStem = name => String(name).toLowerCase().replace(/\.[a-z0-9]+$/, '')
    .replace(/\(\d+\)|\bv\s?\d+\b|\bversion\s?\d+\b|updated|final|new|revised|corrected|correct|uppdaterad|with notes|med anteckningar|upload(ed)?|handout|print( and canvas)?/g, '')
    .replace(/[^a-z0-9]+/g, ' ').trim();

  async function sha256(buf) {
    try {
      const h = await crypto.subtle.digest('SHA-256', buf);
      return [...new Uint8Array(h)].map(b => b.toString(16).padStart(2, '0')).join('');
    } catch { return null; }
  }

  // course.json: the course as data, made while exporting, so a build doesn't have to work it
  // out from file names: each module in order, each file's module, dates, kind and fingerprint,
  // duplicates and older versions, each exam with its solutions, the calendar and the grading.
  function courseJson(course, modules, allFiles, filePaths, fileModule, hashes, downloadedIds, events, groups) {
    const files = allFiles.map(f => {
      const path = filePaths.get(f.id), m = fileModule.get(f.id);
      return {
        path: downloadedIds.has(f.id) ? `Files/${path}` : null,
        name: f.display_name || f.filename || `file-${f.id}`,
        canvas_id: f.id, module: m ? m.name : null, module_position: m ? m.module : null, item_position: m ? m.item : null,
        created_at: f.created_at || null, updated_at: f.updated_at || f.modified_at || null, size: f.size ?? null,
        kind: classifyFile(f.display_name || f.filename || '', path || '', m && m.name),
        sha256: hashes.get(f.id) || null, restricted: !!f.restricted,
      };
    });
    // the same bytes twice: later copies point at the first
    const firstByHash = new Map();
    files.forEach(f => { if (!f.sha256) return; if (firstByHash.has(f.sha256)) f.duplicate_of = firstByHash.get(f.sha256); else firstByHash.set(f.sha256, f.path || f.name); });
    // the same name in several versions: the newest is the one to read
    const byStem = new Map();
    files.filter(f => !f.duplicate_of).forEach(f => { const k = versionStem(f.name); if (k) (byStem.get(k) || byStem.set(k, []).get(k)).push(f); });
    byStem.forEach(group => {
      if (group.length < 2) return;
      // the annotated copy first, then the newest
      const notes = f => /with notes|med anteckningar|annotated/i.test(f.name) ? 1 : 0;
      group.sort((a, b) => notes(b) - notes(a) || String(b.updated_at).localeCompare(String(a.updated_at)));
      group.slice(1).forEach(f => { f.older_version_of = group[0].path || group[0].name; });
    });
    // each exam and seminar with its solutions, by name
    const found = [];
    const sols = files.filter(f => f.kind === 'solutions' && !f.duplicate_of);
    files.filter(f => (f.kind === 'exam' || f.kind === 'seminar') && !f.duplicate_of).forEach(ex => {
      const s = sols.find(x => pairs(ex.name, x.name));
      if (s) found.push({ kind: ex.kind, file: ex.path || ex.name, solutions: s.path || s.name });
    });
    return {
      v: 1, exported_at: new Date().toISOString(),
      course: { id: course.id, name: course.name, code: course.course_code || '', term: course.term?.name || '',
                start_at: course.start_at || null, end_at: course.end_at || null },
      modules: modules.map((m, i) => ({ position: i + 1, name: m.name, unlock_at: m.unlock_at || null,
        items: (m.items || []).map(it => ({ title: it.title, type: it.type })) })),
      files, solution_pairs: found,
      calendar: events.map(e => ({ title: e.title, start_at: e.start_at || null, end_at: e.end_at || null, location: e.location_name || null })),
      grading: { weighted: !!course.apply_assignment_group_weights,
                 groups: groups.map(g => ({ name: g.name, weight: g.group_weight ?? null, assignments: (g.assignments || []).map(a => a.name) })) },
      // names out (the default): how many teach it, not who; the engine replaces their names from _names.json
      ...(KEEP_NAMES ? { teachers: (course.teachers || []).map(t => t.display_name).filter(Boolean) }
                     : { teacher_count: TEACHERS.size }),
      note: 'kind (info = syllabus and course guides, case = company reports and data files, assignment = a task to hand in or prepare), duplicate_of, older_version_of and solution_pairs are guesses from names and fingerprints: check before relying on them.',
    };
  }

  function pageMd(course, p) {
    const out = [
      fm({ type: 'page', course: course.course_code || course.name,
           updated: p.updated_at ?? null,
           url: p.html_url || `https://${location.host}/courses/${course.id}/pages/${p.url}`,
           tags: ['canvas', 'page'] }),
      `# ${p.title}\n`,
      `[[Course Index]]\n\n---\n`,
      p.body ? htmlToMd(p.body) : '*No content.*',
    ];
    return out.join('\n') + '\n';
  }

  // Build a user_id → display name map from a discussion view's participants array
  // The course's teachers and TAs (ids), for marking their replies. Set by generateMap.
  let TEACHERS = new Set();
  // Names out, unless the student keeps them (Settings → Advanced in the app): a reply's author is
  // "The lecturer" or "Student A, B…", lettered per thread so a conversation still reads, and every
  // name seen goes in SEEN for _names.json, which the engine replaces and then deletes. Set by generateMap.
  let KEEP_NAMES = false;
  const SEEN = { lecturers: new Set(), students: new Set() };

  function participantMap(view) {
    const m = new Map();
    (view?.participants || []).forEach(p => {
      if (p && p.id != null) m.set(p.id, p.display_name || p.name || null);
      if (p) [p.display_name, p.name].filter(Boolean).forEach(n => SEEN[TEACHERS.has(p.id) ? 'lecturers' : 'students'].add(n));
    });
    return m;
  }

  // Who wrote a reply, as the export writes it: with names out, a role and a letter per thread.
  function authorLabel(e, names, letters) {
    if (KEEP_NAMES) {
      const author = names.get(e.user_id) || e.user_name || e.author?.display_name || 'Unknown user';
      return `${author}${TEACHERS.has(e.user_id) ? ' (teacher)' : ''}`;
    }
    [e.user_name, e.author?.display_name].filter(Boolean).forEach(n => SEEN[TEACHERS.has(e.user_id) ? 'lecturers' : 'students'].add(n));
    if (TEACHERS.has(e.user_id)) return 'The lecturer';
    const key = e.user_id ?? e.user_name ?? 'unknown';
    if (!letters.has(key)) {
      const n = letters.size;
      letters.set(key, `Student ${n < 26 ? String.fromCharCode(65 + n) : n + 1}`);
    }
    return letters.get(key);
  }

  // Count every entry + nested reply in a discussion view tree
  function countEntries(entries) {
    let n = 0;
    (entries || []).forEach(e => { if (e) { n += 1; n += countEntries(e.replies); } });
    return n;
  }

  // Recursively render threaded discussion entries as nested blockquotes.
  // Depth 0 → `> `, replies → `> > `, etc. Lines are pushed into `lines`.
  function renderEntries(entries, names, depth, lines, letters = new Map()) {
    const q = '> '.repeat(depth + 1);
    const blank = '>'.repeat(depth + 1);
    (entries || []).forEach(e => {
      if (!e) return;
      const author = authorLabel(e, names, letters);
      const date = fmtDate(e.created_at || e.updated_at);
      lines.push(`${q}**${author}**${date ? ` · ${date}` : ''}`);
      lines.push(blank);
      const body = e.deleted ? '*[deleted]*' : (e.message ? htmlToMd(e.message) : '*[no text]*');
      body.split('\n').forEach(l => lines.push(l ? q + l : blank));
      lines.push(blank);
      if (e.replies && e.replies.length) renderEntries(e.replies, names, depth + 1, lines, letters);
    });
  }

  function discussionMd(course, d, isAnnouncement) {
    const type = isAnnouncement ? 'announcement' : 'discussion';
    const out = [
      fm({ type, course: course.course_code || course.name,
           posted: d.posted_at ?? null,
           url: d.html_url || `https://${location.host}/courses/${course.id}/discussion_topics/${d.id}`,
           tags: ['canvas', type] }),
      `# ${d.title}\n`,
      `[[Course Index]]\n\n---\n`,
      d.message ? htmlToMd(d.message) : '*No content.*',
    ];

    // Threaded replies / comments (fetched into d._view via the topic view endpoint)
    const view = d._view;
    if (view && Array.isArray(view.view) && view.view.length) {
      const names = participantMap(view);
      const lines = [];
      renderEntries(view.view, names, 0, lines);
      out.push(`\n---\n\n## ${isAnnouncement ? 'Comments' : 'Replies'} (${countEntries(view.view)})\n`);
      out.push(lines.join('\n'));
    }

    return out.join('\n') + '\n';
  }

  function syllabusMd(course) {
    const out = [
      fm({ type: 'syllabus', course: course.course_code || course.name,
           url: `https://${location.host}/courses/${course.id}/assignments/syllabus`,
           tags: ['canvas', 'syllabus'] }),
      `# Syllabus — ${course.name}\n`,
      `[[Course Index]]\n\n---\n`,
      course.syllabus_body ? htmlToMd(course.syllabus_body) : '*No syllabus provided.*',
    ];
    return out.join('\n') + '\n';
  }

  function filesIndexMd(course, files, filePaths, includeFiles, downloadedIds) {
    const out = [
      fm({ type: 'files-index', course: course.course_code || course.name, tags: ['canvas', 'files'] }),
      `# Files — ${course.name}\n`,
      `[[Course Index]]\n\n---\n`,
      '| Name | Type | Size | Access |',
      '| --- | --- | --- | --- |',
    ];
    const esc = s => String(s).replace(/\|/g, '\\|');
    files.forEach(f => {
      const size = f.size ? formatBytes(f.size) : '—';
      const name = esc(f.display_name || f.filename || `file-${f.id}`);
      let type = f['content-type'] || f.mime_class || '—';
      let access;
      if (f.restricted) {
        // Embedded from a course the user can't access — link out to Canvas.
        type = 'restricted';
        const url = f.sourceCourseId
          ? `https://${location.host}/courses/${f.sourceCourseId}/files/${f.id}`
          : `https://${location.host}/files/${f.id}`;
        access = `⚠️ Access restricted — [open in Canvas](${url})`;
      } else if (includeFiles && downloadedIds?.has(f.id) && filePaths?.get(f.id)) {
        const encoded = filePaths.get(f.id).split('/').map(encodeURIComponent).join('/');
        access = `[Open](${encoded})`;
      } else {
        access = `[Open](${f.url || `https://${location.host}/files/${f.id}`})`;
      }
      out.push(`| ${name} | ${type} | ${size} | ${access} |`);
    });
    if (files.some(f => f.restricted)) {
      out.push('\n> ⚠️ **Access restricted** files are embedded in this course but stored in other Canvas courses you are not enrolled in, so they could not be downloaded. Use the Canvas link to view or request access.\n');
    }
    return out.join('\n') + '\n';
  }

  // ── Binary file helpers ────────────────────────────────────────────────────

  // Scrape Canvas file references out of any HTML body. Returns objects of shape
  //   { id, courseId, name }
  // capturing not just the numeric file ID but ALSO which course the file lives in
  // and a human-readable name from the link text. This matters because pages often
  // embed files that physically live in OTHER courses (instructors copy content
  // between course instances). Keeping the originating course lets us resolve and
  // download those files from the right place instead of 404-ing against this course.
  // Matches: /files/123, /courses/456/files/123, /files/123/download?…, …/preview
  function extractFileRefs(html) {
    if (!html || typeof html !== 'string') return [];
    const byId = new Map();
    const add = (rawId, rawCourse, rawName) => {
      const id = parseInt(rawId, 10);
      if (!id) return;
      const cur = byId.get(id) || { id, courseId: null, name: null };
      const courseId = rawCourse ? parseInt(rawCourse, 10) : null;
      if (courseId && !cur.courseId) cur.courseId = courseId;
      if (rawName && !cur.name) {
        const clean = String(rawName).replace(/^\s*download\s+/i, '').replace(/\s+/g, ' ').trim().slice(0, 150);
        if (clean) cur.name = clean;
      }
      byId.set(id, cur);
    };

    // DOM pass — pulls course context + names from links, images and embeds.
    try {
      const doc = new DOMParser().parseFromString(html, 'text/html');
      const sel = 'a[href],a[data-api-endpoint],img[src],img[data-api-endpoint],source[src],iframe[src],embed[src],object[data]';
      doc.querySelectorAll(sel).forEach(el => {
        const urls = [
          el.getAttribute('href'), el.getAttribute('src'),
          el.getAttribute('data-api-endpoint'), el.getAttribute('data'),
        ].filter(Boolean);
        const name = el.tagName === 'A'
          ? el.textContent
          : (el.getAttribute('alt') || el.getAttribute('title'));
        for (const u of urls) {
          const mc = u.match(/courses\/(\d+)\/files\/(\d+)(?![0-9])/);
          if (mc) { add(mc[2], mc[1], name); continue; }
          const mb = u.match(/\/files\/(\d+)(?![0-9])/);
          if (mb) add(mb[1], null, name);
        }
      });
    } catch {}

    // Regex fallback — plain-text URLs / attributes the DOM walk didn't cover
    // (e.g. module item external_url strings, which aren't HTML).
    const re = /\/(?:courses\/(\d+)\/)?files\/(\d+)(?![0-9])/g;
    let m;
    while ((m = re.exec(html)) !== null) add(m[2], m[1], null);

    return [...byId.values()];
  }

  // The folder and name a file goes under in Files/, each part cleaned (safeSegment). Unique names: generateMap.
  function getFilePath(file, folderMap) {
    const name = safeSegment(file.display_name || file.filename || `file-${file.id}`, 120);
    const folder = folderMap.get(file.folder_id);
    if (!folder) return name;
    // full_name looks like "course files/Lectures/Week 1" — strip the root prefix
    const parts = (folder.full_name || '').replace(/^course files\/?/, '').split('/').filter(Boolean).map(x => safeSegment(x, 60));
    return parts.length ? `${parts.join('/')}/${name}` : name;
  }

  // What came back is what was asked for: not Canvas's or a library's sign-in page, or an error page, saved
  // under a file's name. An HTML answer counts only for a file that is HTML; a .pdf must start "%PDF".
  function looksRight(bytes, contentType, name) {
    const isHtmlName = /\.(x?html?|htm)$/i.test(name || '');
    if (/text\/html|application\/xhtml/i.test(contentType || '') && !isHtmlName) return false;
    const head = new Uint8Array(bytes.slice ? bytes.slice(0, 512) : bytes).reduce((t, b) => t + String.fromCharCode(b), '');
    if (/\.pdf$/i.test(name || '') && !head.startsWith('%PDF') && !/^\s*%PDF/.test(head)) return false;
    if (!isHtmlName && /^\s*(<!doctype html|<html)/i.test(head)) return false;
    return true;
  }

  async function downloadFileBinary(file, courseId) {
    // Try multiple URL strategies: the pre-signed `file.url` (often a CDN URL),
    // then same-origin /files/:id/download redirects. When a file is embedded from
    // ANOTHER course, prefer that course's download route before the bare one.
    const urls = [];
    if (file.url) urls.push(file.url);
    if (file.sourceCourseId && file.id)
      urls.push(`https://${location.host}/courses/${file.sourceCourseId}/files/${file.id}/download?download_frd=1`);
    if (courseId && file.id)
      urls.push(`https://${location.host}/courses/${courseId}/files/${file.id}/download?download_frd=1`);
    if (file.id) urls.push(`https://${location.host}/files/${file.id}/download?download_frd=1`);

    for (const url of urls) {
      try {
        const res = await cfetch(url, { credentials: 'include' });
        if (res.ok) {
          const bytes = await res.arrayBuffer();
          if (looksRight(bytes, res.headers.get('content-type'), file.display_name || file.filename)) return bytes;
          console.warn(`Simeon file ${file.id}: a web page came back, not the file, from ${url.slice(0, 60)}…`);
          if (PROBLEMS) PROBLEMS.pages_instead_of_files++;
          continue;
        }
        console.warn(`Simeon file ${file.id} HTTP ${res.status} from ${url.slice(0, 60)}…`);
      } catch (err) {
        console.warn(`Simeon file ${file.id} fetch error from ${url.slice(0, 60)}…:`, err.message);
      }
    }
    return null;
  }

  // ── External (non-Canvas) file helpers ───────────────────────────────────
  // Pages frequently link straight to publisher / library PDFs (Blackwell, Sage,
  // journal sites, etc.). These aren't Canvas files, so the file-ID pipeline
  // never sees them. We capture them separately and pull them through the service
  // worker (the page's own fetch is blocked by CORS; the SW with host_permissions
  // is not).

  const EXT_FILE_RE = /\.(pdf|docx?|pptx?|xlsx?|csv|zip|epub|txt|rtf|odt|ods|odp)(?:$|[?#])/i;

  function extractExternalFiles(html) {
    if (!html || typeof html !== 'string') return [];
    // Bare URL (e.g. a module item's external_url) — not HTML, test it directly.
    const trimmed = html.trim();
    if (/^https?:\/\/\S+$/i.test(trimmed) && !trimmed.includes('<')) {
      if (!/instructure\.com/i.test(trimmed) && !/\/files\/\d+/.test(trimmed) && EXT_FILE_RE.test(trimmed)) {
        return [{ url: trimmed, name: null }];
      }
      return [];
    }
    const out = new Map();
    try {
      const doc = new DOMParser().parseFromString(html, 'text/html');
      doc.querySelectorAll('a[href]').forEach(a => {
        const href = a.getAttribute('href') || '';
        if (!/^https?:\/\//i.test(href)) return;          // skip relative / mailto / anchors
        if (/instructure\.com/i.test(href)) return;        // Canvas-hosted → handled elsewhere
        if (/\/files\/\d+/.test(href)) return;             // Canvas file link → handled elsewhere
        if (!(EXT_FILE_RE.test(href) || a.hasAttribute('download'))) return;
        if (!out.has(href)) out.set(href, (a.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 150) || null);
      });
    } catch {}
    return [...out.entries()].map(([url, name]) => ({ url, name }));
  }

  function extFromType(ct) {
    if (!ct) return null;
    const map = {
      'application/pdf': 'pdf', 'application/zip': 'zip', 'text/plain': 'txt',
      'application/msword': 'doc',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
      'application/vnd.ms-powerpoint': 'ppt',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'pptx',
      'application/vnd.ms-excel': 'xls',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
      'application/epub+zip': 'epub',
    };
    return map[ct.split(';')[0].trim().toLowerCase()] || null;
  }

  function externalFileName(url, name, contentType) {
    try {
      const u = new URL(url);
      let base = decodeURIComponent((u.pathname.split('/').filter(Boolean).pop() || ''))
        .replace(/[/\\:*?"<>|#]/g, '-').trim();
      if (base && /\.[a-z0-9]{2,5}$/i.test(base)) return base.slice(0, 120);
      const ext = extFromType(contentType)
        || (base.match(/\.([a-z0-9]{2,5})$/i) || [])[1]
        || (url.match(EXT_FILE_RE) || [])[1]
        || 'bin';
      return `${safeName(name || base || 'file')}.${ext}`.slice(0, 120);
    } catch {
      return `${safeName(name || 'file')}.bin`;
    }
  }

  // Ask the service worker to fetch an external URL; returns { bytes, contentType }
  // or null. Bytes come back base64-encoded (runtime messages can't carry an
  // ArrayBuffer), so we decode here.
  function fetchExternal(url) {
    return new Promise(resolve => {
      try {
        chrome.runtime.sendMessage({ type: 'FETCH_EXTERNAL', url }, (resp) => {
          if (chrome.runtime.lastError || !resp || !resp.ok) { resolve(null); return; }
          try {
            const bin = atob(resp.base64);
            const bytes = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            resolve({ bytes: bytes.buffer, contentType: resp.contentType || '' });
          } catch { resolve(null); }
        });
      } catch { resolve(null); }
    });
  }

  function externalFilesMd(course, results, includeFiles) {
    const esc = s => String(s).replace(/\|/g, '\\|');
    const out = [
      fm({ type: 'external-files', course: course.course_code || course.name, tags: ['canvas', 'files', 'external'] }),
      `# External Files — ${course.name}\n`,
      `[[Course Index]]\n\n---\n`,
      'Files linked from outside Canvas (publisher PDFs, library readings, shared docs, etc.).\n',
      '| Name | Source | Link |',
      '| --- | --- | --- |',
    ];
    results.forEach(r => {
      const host = (r.url.match(/^https?:\/\/([^/]+)/) || [])[1] || 'link';
      const name = esc(r.name || host);
      let link;
      if (includeFiles && r.localPath) {
        const enc = r.localPath.split('/').map(encodeURIComponent).join('/');
        link = `[Open](${enc})`;
      } else {
        link = `[Source](${r.url})${r.signIn ? ' (not downloaded: a sign-in or error page came back; needs your library sign-in)' : ''}`;
      }
      out.push(`| ${name} | ${esc(host)} | ${link} |`);
    });
    return out.join('\n') + '\n';
  }

  // Run `fn` over `items` with at most `concurrency` in flight at once
  async function pMap(items, concurrency, fn) {
    const results = new Array(items.length);
    let next = 0;
    async function worker() {
      while (next < items.length) {
        const idx = next++;
        results[idx] = await fn(items[idx], idx);
      }
    }
    const n = Math.min(concurrency, items.length || 1);
    await Promise.all(Array.from({ length: n }, worker));
    return results;
  }

  function formatBytes(n) {
    if (n >= 1e9) return `${(n / 1e9).toFixed(1)} GB`;
    if (n >= 1e6) return `${(n / 1e6).toFixed(0)} MB`;
    if (n >= 1e3) return `${(n / 1e3).toFixed(0)} KB`;
    return `${n} B`;
  }

  function triggerDownload(blob, filename) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    a.style.display = 'none';
    document.body.appendChild(a);
    a.click();
    setTimeout(() => {
      document.body.removeChild(a);
      URL.revokeObjectURL(url);
    }, 2000);
  }

  // ── Main generator ─────────────────────────────────────────────────────────

  // sendProgress(text, step): `text` is English, for the extension's own popup and older apps; `step` says the
  // same as data ({ step: 'files', done, total, failed }, …), so each app words it in the student's language
  // (canvasSays in build_app.py, CanvasExporter.says in the Mac app, exportSays in desktop/ui/app.js) and
  // Windows' bar works out how far it's got without reading English. Errors carry a `code` the same way.
  async function generateMap(courseId, sendProgress, { includeFiles = false, keepNames = false } = {}) {
    KEEP_NAMES = !!keepNames;
    SEEN.lecturers.clear(); SEEN.students.clear();
    PROBLEMS = { saw401: false, hidden: [], lists_cut_short: [], lists_failed: [], modules_without_items: 0,
                 pages_failed: 0, files_failed: 0, files_restricted: 0, external_failed: 0, pages_instead_of_files: 0 };
    NOTES = { byId: new Map(), byTitle: new Map() };
    sendProgress('Fetching course info…', { step: 'course' });
    // signed out, or a course that isn't the student's: say so in words, not as a programmer's error
    const courseRes = await cfetch(
      `/api/v1/courses/${courseId}?include[]=syllabus_body&include[]=term&include[]=teachers`,
      { credentials: 'include' });
    if (courseRes.status === 401) { PROBLEMS.saw401 = true; await stillSignedIn(); }
    if (!courseRes.ok) throw Object.assign(new Error(`Canvas wouldn’t open this course (${courseRes.status}).`), { code: 'course', status: courseRes.status });
    const course = await courseRes.json().catch(() => null);
    if (!course || typeof course.name !== 'string') throw Object.assign(new Error('Canvas didn’t send this course.'), { code: 'nocourse' });
    // a list that throws (the network dropped) is a problem too, not quietly nothing
    const list = (path, label) => fetchAll(path, label).catch(e => {
      PROBLEMS.lists_failed.push({ list: label, error: String((e && e.message) || e) });
      return [];
    });

    sendProgress(`Loading data for "${course.name}"…`, { step: 'load', name: course.name });

    const [modules, assignments, pageList, discussions, announcements, filesFromApi, folders, groups, events, staff] = await Promise.all([
      fetchAll(`/api/v1/courses/${courseId}/modules?include[]=items&per_page=100`, 'modules'),
      list(`/api/v1/courses/${courseId}/assignments?per_page=100`, 'assignments'),
      list(`/api/v1/courses/${courseId}/pages?per_page=100`, 'pages'),
      list(`/api/v1/courses/${courseId}/discussion_topics?per_page=100`, 'discussions'),
      list(`/api/v1/courses/${courseId}/discussion_topics?only_announcements=true&per_page=100`, 'announcements'),
      list(`/api/v1/courses/${courseId}/files?per_page=100`, 'files'),
      includeFiles ? list(`/api/v1/courses/${courseId}/folders?per_page=100`, 'folders') : Promise.resolve([]),
      // how the course is graded, its calendar, and who teaches it (each optional: a course may hide them)
      list(`/api/v1/courses/${courseId}/assignment_groups?include[]=assignments&per_page=100`, 'grading'),
      list(`/api/v1/calendar_events?context_codes[]=course_${courseId}&type=event&all_events=true&per_page=100`, 'calendar'),
      list(`/api/v1/courses/${courseId}/users?enrollment_type[]=teacher&enrollment_type[]=ta&per_page=100`, 'staff'),
    ]);
    await stillSignedIn();

    // Canvas may leave a big module's items out of the list ("too numerous"): ask for them on their own
    const short = modules.filter(m => m && !Array.isArray(m.items) && (m.items_count > 0 || m.items_url));
    if (short.length) {
      sendProgress(`Fetching the items of ${short.length} module(s)…`, { step: 'modules', n: short.length });
      await pMap(short, CANVAS_AT_ONCE, async (m) => {
        const url = m.items_url ? `${m.items_url}${m.items_url.includes('?') ? '&' : '?'}per_page=100`
                                : `/api/v1/courses/${courseId}/modules/${m.id}/items?per_page=100`;
        m.items = await list(url, `items of module "${m.name}"`);
      });
      PROBLEMS.modules_without_items = short.length;
      console.log(`Simeon modules: ${short.length} came without their items and were asked for on their own`);
      await stillSignedIn();
    }
    const staffList = [...(course.teachers || []), ...(Array.isArray(staff) ? staff : [])].filter(Boolean);
    TEACHERS = new Set(staffList.map(t => t.id).filter(x => x != null));
    staffList.forEach(t => [t.display_name, t.name, t.sortable_name].filter(Boolean).forEach(n => SEEN.lecturers.add(n)));

    // Build the set of page slugs to fetch — union of the global Pages list and
    // any pages referenced as module items. When instructors disable the Pages
    // tab, the list endpoint 404s but individual pages remain accessible by slug.
    const slugsFromList = new Set(pageList.map(p => p.url).filter(Boolean));
    const slugsFromModules = new Set();
    modules.forEach(m => (m.items || []).forEach(it => {
      if (it.type === 'Page' && it.page_url) slugsFromModules.add(it.page_url);
    }));
    const allPageSlugs = new Set([...slugsFromList, ...slugsFromModules]);
    const moduleOnlyCount = [...slugsFromModules].filter(s => !slugsFromList.has(s)).length;
    console.log(`Simeon pages: ${slugsFromList.size} from list + ${moduleOnlyCount} from modules → fetching ${allPageSlugs.size}`);

    sendProgress(`Fetching ${allPageSlugs.size} page(s)…`, { step: 'pages', n: allPageSlugs.size });
    const pageDetails = (await Promise.all(
      [...allPageSlugs].map(slug =>
        cfetch(`/api/v1/courses/${courseId}/pages/${slug}`, { credentials: 'include' })
          .then(r => r.ok ? r.json() : (r.status === 401 && (PROBLEMS.saw401 = true), PROBLEMS.pages_failed++, null))
          .catch(() => (PROBLEMS.pages_failed++, null))
      )
    )).filter(Boolean);
    await stillSignedIn();

    // Separate pure discussions from announcements
    const annIds = new Set(announcements.map(a => a.id));
    const pureDiscussions = discussions.filter(d => !annIds.has(d.id));

    // Some Canvas instances return discussion topics in the list without the full
    // `message` body. Backfill any with empty messages by fetching the topic directly.
    const topicsNeedingBody = [...announcements, ...pureDiscussions].filter(t => !t.message);
    if (topicsNeedingBody.length) {
      sendProgress(`Fetching ${topicsNeedingBody.length} topic body(ies)…`, { step: 'topics', n: topicsNeedingBody.length });
      await pMap(topicsNeedingBody, CANVAS_AT_ONCE, async (t) => {
        try {
          const res = await cfetch(`/api/v1/courses/${courseId}/discussion_topics/${t.id}`, { credentials: 'include' });
          if (res.ok) {
            const full = await res.json();
            if (full.message) t.message = full.message;
            if (Array.isArray(full.attachments)) t.attachments = full.attachments;
          }
        } catch {}
      });
    }

    // Fetch threaded replies/comments for every discussion + announcement. The
    // topic "view" endpoint returns the whole entry tree (with nested `replies`)
    // plus a `participants` array for resolving author names — all in one call.
    const topicsForReplies = [...pureDiscussions, ...announcements];
    if (topicsForReplies.length) {
      sendProgress(`Fetching comments for ${topicsForReplies.length} topic(s)…`, { step: 'replies', n: topicsForReplies.length });
      let withReplies = 0;
      await pMap(topicsForReplies, CANVAS_AT_ONCE, async (t) => {
        try {
          const res = await cfetch(`/api/v1/courses/${courseId}/discussion_topics/${t.id}/view`, { credentials: 'include' });
          if (res.ok) {
            const v = await res.json();
            if (v && Array.isArray(v.view) && v.view.length) { t._view = v; withReplies++; }
          }
        } catch {}
      });
      console.log(`Simeon discussion replies: ${withReplies}/${topicsForReplies.length} topics had comments`);
    }

    // ── Collect files from EVERY source ──────────────────────────────────
    // Instructors often disable the global "Files" tab — slides then live only
    // as module File items, topic attachments, or HTML-embedded links.
    const fileById = new Map();
    filesFromApi.forEach(f => fileById.set(f.id, f));

    // Direct attachments on assignments, discussions, and announcements
    let assignAttCount = 0, discAttCount = 0, annAttCount = 0;
    const attOwner = new Map();
    assignments.forEach(a => (a.attachments || []).forEach(att => {
      if (att?.id && !attOwner.has(att.id)) attOwner.set(att.id, `assignment:${a.id}`);
      if (att?.id) { assignAttCount++; if (!fileById.has(att.id)) fileById.set(att.id, att); }
    }));
    pureDiscussions.forEach(d => (d.attachments || []).forEach(att => {
      if (att?.id) { discAttCount++; if (!fileById.has(att.id)) fileById.set(att.id, att); }
    }));
    announcements.forEach(a => (a.attachments || []).forEach(att => {
      if (att?.id) { annAttCount++; if (!fileById.has(att.id)) fileById.set(att.id, att); }
    }));

    // Attachments uploaded directly onto a reply (entry.attachment in the view tree)
    let replyAttCount = 0;
    const collectEntryAttachments = (entries) => (entries || []).forEach(e => {
      if (!e) return;
      const atts = e.attachment ? [e.attachment] : (e.attachments || []);
      atts.forEach(att => { if (att?.id) { replyAttCount++; if (!fileById.has(att.id)) fileById.set(att.id, att); } });
      if (e.replies) collectEntryAttachments(e.replies);
    });
    topicsForReplies.forEach(t => collectEntryAttachments(t._view?.view));

    const moduleFileIds = new Set();
    modules.forEach(m => (m.items || []).forEach(it => {
      if (it.type === 'File' && it.content_id) moduleFileIds.add(it.content_id);
    }));

    // Scrape HTML bodies for /files/N references — catches links embedded in
    // pages, assignment descriptions, discussions, announcements, and syllabus.
    const scrapeCounts = { syllabus: 0, assignments: 0, pages: 0, discussions: 0, announcements: 0, moduleUrls: 0 };
    const scrapedRefs = new Map(); // id -> { id, courseId, name }
    const externalFiles = new Map(); // url -> name (non-Canvas file links)
    const fileOwner = new Map();   // file id -> 'page:<slug>' | 'assignment:<id>' | 'discussion:<id>', where it was first found
    const scrapeFrom = (src, bucket, owner) => {
      const refs = extractFileRefs(src);
      refs.forEach(r => {
        if (owner && !fileOwner.has(r.id)) fileOwner.set(r.id, owner);
        const cur = scrapedRefs.get(r.id);
        if (!cur) scrapedRefs.set(r.id, { ...r });
        else {
          if (!cur.courseId && r.courseId) cur.courseId = r.courseId;
          if (!cur.name && r.name) cur.name = r.name;
        }
      });
      extractExternalFiles(src).forEach(e => {
        if (!externalFiles.has(e.url)) externalFiles.set(e.url, e.name);
        else if (!externalFiles.get(e.url) && e.name) externalFiles.set(e.url, e.name);
      });
      if (bucket) scrapeCounts[bucket] += refs.length;
    };
    scrapeFrom(course.syllabus_body, 'syllabus');
    assignments.forEach(a => scrapeFrom(a.description, 'assignments', `assignment:${a.id}`));
    pageDetails.forEach(p => scrapeFrom(p.body, 'pages', `page:${p.url}`));
    pureDiscussions.forEach(d => scrapeFrom(d.message, 'discussions', `discussion:${d.id}`));
    announcements.forEach(a => scrapeFrom(a.message, 'announcements'));
    modules.forEach(m => (m.items || []).forEach(it => {
      if (it.external_url) scrapeFrom(it.external_url, 'moduleUrls');
    }));
    // Also scrape files linked inside discussion/announcement replies
    const scrapeEntries = (entries) => (entries || []).forEach(e => {
      if (e?.message) scrapeFrom(e.message, 'discussions');
      if (e?.replies) scrapeEntries(e.replies);
    });
    topicsForReplies.forEach(t => scrapeEntries(t._view?.view));

    // All IDs we still need metadata for
    const unknownIds = new Set();
    moduleFileIds.forEach(id => { if (!fileById.has(id)) unknownIds.add(id); });
    scrapedRefs.forEach((r, id) => { if (!fileById.has(id)) unknownIds.add(id); });

    if (unknownIds.size) {
      sendProgress(`Resolving ${unknownIds.size} additional file(s)…`, { step: 'resolve', n: unknownIds.size });
      await pMap([...unknownIds], CANVAS_AT_ONCE, async (id) => {
        const hint = scrapedRefs.get(id);
        // Try the file's originating course first (pages frequently embed files
        // that live in OTHER courses), then this course, then the global endpoint.
        const courseTries = [];
        if (hint?.courseId && hint.courseId !== Number(courseId)) courseTries.push(hint.courseId);
        courseTries.push(courseId);
        let f = null;
        for (const c of courseTries) {
          try {
            const r = await cfetch(`/api/v1/courses/${c}/files/${id}`, { credentials: 'include' });
            if (r.ok) { f = await r.json(); f.sourceCourseId = c; break; }
          } catch {}
        }
        if (!f) {
          try {
            const r = await cfetch(`/api/v1/files/${id}`, { credentials: 'include' });
            if (r.ok) f = await r.json();
          } catch {}
        }
        // Couldn't resolve from any course → the user lacks access (the file lives
        // in a course they're not enrolled in). Flag it restricted, keep the scraped
        // name + origin course so it's listed in the Files Index with a Canvas link
        // instead of silently vanishing as an unusable `file-<id>` stub.
        if (!f) f = {
          id,
          display_name: hint?.name || `file-${id}`,
          filename: hint?.name || `file-${id}`,
          restricted: true,
          sourceCourseId: hint?.courseId || null,
        };
        if (f.id) fileById.set(f.id, f);
      });
    }

    const allFiles = [...fileById.values()];
    console.log(
      `Simeon data: ${modules.length} modules · ${assignments.length} assignments · ` +
      `${pageDetails.length} pages · ${pureDiscussions.length} discussions · ${announcements.length} announcements`
    );
    console.log('Simeon file discovery:', {
      filesApi: filesFromApi.length,
      moduleFileItems: moduleFileIds.size,
      assignmentAttachments: assignAttCount,
      discussionAttachments: discAttCount,
      announcementAttachments: annAttCount,
      replyAttachments: replyAttCount,
      scrapedFromHtml: { ...scrapeCounts, totalUnique: scrapedRefs.size },
      crossCourseRefs: [...scrapedRefs.values()].filter(r => r.courseId && r.courseId !== Number(courseId)).length,
      restricted: allFiles.filter(f => f.restricted).length,
      externalFiles: externalFiles.size,
      totalUnique: allFiles.length,
    });

    sendProgress('Building notes…', { step: 'notes' });
    const vaultName = `Simeon - ${safeName(course.name)}`;
    const zip = new JSZip();
    const root = zip.folder(vaultName);

    root.file('Map.md', mapMd(course, modules));
    root.file('Syllabus.md', syllabusMd(course));
    if (Array.isArray(events) && events.length) root.file('Calendar.md', calendarMd(course, events));
    if (Array.isArray(groups) && groups.length) root.file('Grading.md', gradingMd(course, groups));


    const notes = [['Assignments', assignments, a => a.name, a => a.id, a => assignmentMd(course, a)],
                   ['Pages', pageDetails, p => p.title, p => p.url, p => pageMd(course, p)],
                   ['Discussions', pureDiscussions, d => d.title, d => d.id, d => discussionMd(course, d, false)],
                   ['Announcements', announcements, a => a.title, a => a.id, a => discussionMd(course, a, true)]];
    notes.forEach(([folder, items, title, id, md]) => {
      const f = root.folder(folder), name = namer();
      items.forEach(it => {
        const note = name(`${safeName(title(it))}.md`).slice(0, -3);
        NOTES.byId.set(`${folder}:${id(it)}`, note);
        const t = `${folder}:${safeName(title(it)).toLowerCase()}`;
        if (!NOTES.byTitle.has(t)) NOTES.byTitle.set(t, note);
        f.file(`${note}.md`, md(it));
      });
    });

    // the index and the modules link to the notes by the names they were given
    root.file('Course Index.md', courseIndexMd(course, modules, assignments, pageDetails, pureDiscussions, announcements, allFiles, externalFiles.size));
    const modsF = root.folder('Modules');
    modules.forEach((m, i) => modsF.file(`${String(i + 1).padStart(2, '0')} - ${safeName(m.name)}.md`, moduleMd(course, m, i)));

    // Files: index always, binaries opt-in. Each file's own name in its folder (two "Exam.pdf" from two years,
    // put together when the folder list is hidden, become "Exam.pdf" and "Exam (2).pdf").
    const folderMap = new Map(folders.map(f => [f.id, f]));
    const namers = new Map([['', namer(['Files Index.md', 'External Files.md', 'External'])]]);
    const filePaths = new Map(allFiles.map(f => {
      const want = getFilePath(f, folderMap), cut = want.lastIndexOf('/');
      const dir = cut < 0 ? '' : want.slice(0, cut), key = dir.toLowerCase();
      if (!namers.has(key)) namers.set(key, namer());
      const name = namers.get(key)(want.slice(cut + 1));
      return [f.id, dir ? `${dir}/${name}` : name];
    }));
    const downloadedIds = new Set();
    const hashes = new Map();
    const restrictedFiles = allFiles.filter(f => f.restricted);
    PROBLEMS.files_restricted = restrictedFiles.length;

    if (includeFiles) {
      const downloadable = allFiles.filter(f => !f.restricted);
      if (!downloadable.length) {
        if (restrictedFiles.length) {
          sendProgress(`No accessible files to download — ${restrictedFiles.length} are access-restricted (listed in Files Index).`, { step: 'nofiles', n: restrictedFiles.length });
        } else {
          sendProgress('No downloadable files found in this course.', { step: 'nofiles', n: 0 });
          console.warn(
            'Simeon: no files discovered. Check the diagnostic log above — if all sources are 0, ' +
            'files may be in an external tool (Panopto, SCORM, etc.) which the Canvas API does not expose.'
          );
        }
      } else {
        const totalBytes = downloadable.reduce((s, f) => s + (f.size || 0), 0);
        sendProgress(`Downloading ${downloadable.length} files (~${formatBytes(totalBytes)})…`, { step: 'files', done: 0, total: downloadable.length, failed: 0, size: formatBytes(totalBytes) });

        let done = 0, failed = 0;
        await pMap(downloadable, CANVAS_AT_ONCE, async (file) => {
          const bytes = await downloadFileBinary(file, courseId);
          if (bytes) {
            root.folder('Files').file(filePaths.get(file.id), bytes, { compression: 'STORE' });   // already compressed, mostly
            downloadedIds.add(file.id);
            const h = await sha256(bytes);
            if (h) hashes.set(file.id, h);
          } else {
            failed++;
          }
          done++;
          sendProgress(`Downloading files (${done}/${downloadable.length})${failed ? ` · ${failed} failed` : ''}…`, { step: 'files', done, total: downloadable.length, failed });
        });
        PROBLEMS.files_failed = failed;
        // failures may be a sign-in that ran out part-way: ask Canvas who this is
        if (failed) { PROBLEMS.saw401 = true; await stillSignedIn(); }
        console.log(
          `Simeon download summary: ${downloadedIds.size} ok, ${failed} failed, ` +
          `${restrictedFiles.length} access-restricted (listed only) of ${allFiles.length} total`
        );
      }
    }

    // Files index — written AFTER downloads so it can show local vs. Canvas links
    if (allFiles.length) {
      root.folder('Files').file('Files Index.md', filesIndexMd(course, allFiles, filePaths, includeFiles, downloadedIds));
    }

    // ── External (non-Canvas) files ──────────────────────────────────────
    // Publisher / library PDFs linked straight from page bodies. Fetched via the
    // service worker (CORS-free) and bundled under Files/External/.
    const externalList = [...externalFiles.entries()].map(([url, name]) => ({ url, name }));
    if (externalList.length) {
      const externalResults = [];
      if (includeFiles) {
        sendProgress(`Downloading ${externalList.length} external file(s)…`, { step: 'external', done: 0, total: externalList.length, failed: 0 });
        const extFolder = root.folder('Files').folder('External');
        const usedNames = new Set();
        let done = 0, failed = 0;
        await pMap(externalList, CANVAS_AT_ONCE, async (ef) => {
          let data = await fetchExternal(ef.url);
          let localPath = null, signIn = false;
          // a library's sign-in page (EZproxy, Shibboleth…) or an error page, not the reading itself
          if (data && !looksRight(data.bytes, data.contentType, externalFileName(ef.url, ef.name, ''))) {
            data = null; signIn = true; PROBLEMS.pages_instead_of_files++;
          }
          if (data) {
            let fname = externalFileName(ef.url, ef.name, data.contentType);
            const dot = fname.lastIndexOf('.');
            const stem = dot > 0 ? fname.slice(0, dot) : fname;
            const ext = dot > 0 ? fname.slice(dot) : '';
            let n = 1;
            while (usedNames.has(fname)) fname = `${stem} (${n++})${ext}`;
            usedNames.add(fname);
            extFolder.file(fname, data.bytes, { compression: 'STORE' });
            localPath = `External/${fname}`;
          } else {
            failed++;
          }
          externalResults.push({ ...ef, localPath, ok: !!data, signIn });
          done++;
          sendProgress(`Downloading external files (${done}/${externalList.length})${failed ? ` · ${failed} failed` : ''}…`, { step: 'external', done, total: externalList.length, failed });
        });
        PROBLEMS.external_failed = failed;
        console.log(`Simeon external download summary: ${externalList.length - failed} ok, ${failed} failed of ${externalList.length}`);
      } else {
        externalList.forEach(ef => externalResults.push({ ...ef, ok: false }));
      }
      root.folder('Files').file('External Files.md', externalFilesMd(course, externalResults, includeFiles));
    }

    // the course as data, for the build (course.json)
    const fileModule = new Map();
    modules.forEach((m, i) => (m.items || []).forEach((it, j) => {
      if (it.type === 'File' && it.content_id && !fileModule.has(it.content_id)) fileModule.set(it.content_id, { name: m.name, module: i + 1, item: j + 1 });
    }));
    // a file linked from a page, assignment or discussion that's in a module belongs to that module too
    const ownerModule = new Map();
    modules.forEach((m, i) => (m.items || []).forEach((it, j) => {
      const key = it.type === 'Page' && it.page_url ? `page:${it.page_url}`
        : it.type === 'Assignment' && it.content_id ? `assignment:${it.content_id}`
        : it.type === 'Discussion' && it.content_id ? `discussion:${it.content_id}` : null;
      if (key && !ownerModule.has(key)) ownerModule.set(key, { name: m.name, module: i + 1, item: j + 1 });
    }));
    allFiles.forEach(f => {
      if (fileModule.has(f.id)) return;
      const o = fileOwner.get(f.id) || attOwner.get(f.id), m = o && ownerModule.get(o);
      if (m) fileModule.set(f.id, m);
    });
    console.log('Simeon course data:', {
      gradingGroups: Array.isArray(groups) ? groups.length : 'failed', calendarEvents: Array.isArray(events) ? events.length : 'failed',
      teachers: TEACHERS.size, rubrics: assignments.filter(a => Array.isArray(a.rubric) && a.rubric.length).length, fingerprinted: hashes.size,
    });
    const problems = exportProblems(PROBLEMS);
    if (problems) console.warn('Simeon export problems:', problems);
    root.file('course.json', JSON.stringify({ ...courseJson(course, modules, allFiles, filePaths, fileModule, hashes, downloadedIds,
      Array.isArray(events) ? events : [], Array.isArray(groups) ? groups : []), ...(problems ? { export_problems: problems } : {}) }, null, 2));

    if (!KEEP_NAMES) {
      // the names the engine takes out of every text (course_context/names.py), then deletes; a teacher's never counts as a student's
      SEEN.lecturers.forEach(n => SEEN.students.delete(n));
      root.file('_names.json', JSON.stringify({ lecturers: [...SEEN.lecturers], students: [...SEEN.students] }, null, 1));
    }

    sendProgress('Creating ZIP…', { step: 'zip' });
    const blob = await zip.generateAsync({
      type: 'blob',
      compression: 'DEFLATE',
      compressionOptions: { level: 6 },
    });

    sendProgress(`Downloading vault (${formatBytes(blob.size)})…`, { step: 'save', size: formatBytes(blob.size) });
    triggerDownload(blob, `${vaultName}.zip`);

    return { ok: true, name: course.name, file: `${vaultName}.zip`, problems };
  }

  // The problems worth telling the build and the student about, with a line in words; null when the export is whole.
  // Lists Canvas hides (hidden) and access-restricted files are usual, so they're listed but don't count.
  function exportProblems(p) {
    const said = [];
    p.lists_cut_short.forEach(l => said.push(`the ${l.list} list stopped at page ${l.page} (Canvas answered ${l.status})`));
    p.lists_failed.forEach(l => said.push(`the ${l.list} list couldn't be read`));
    if (p.pages_failed) said.push(`${p.pages_failed} page(s) couldn't be read`);
    if (p.files_failed) said.push(`${p.files_failed} file(s) couldn't be downloaded`);
    if (p.external_failed) said.push(`${p.external_failed} external file(s) couldn't be downloaded`);
    if (p.pages_instead_of_files) said.push(`${p.pages_instead_of_files} of those downloads came back as a sign-in or error page, not the file`);
    if (!said.length) return null;
    return {
      summary: `Part of the course is missing: ${said.join('; ')}.`,
      lists_cut_short: p.lists_cut_short, lists_failed: p.lists_failed, pages_failed: p.pages_failed,
      files_failed: p.files_failed, external_failed: p.external_failed, pages_instead_of_files: p.pages_instead_of_files,
      files_restricted: p.files_restricted, hidden: p.hidden, modules_fetched_separately: p.modules_without_items,
    };
  }

  // ── Simeon ─────────────────────────────────────────────────────────────────
  // Requests from the Simeon app arrive from background.js. PING says this tab is
  // ready; COURSES lists what the user is enrolled in; EXPORT builds and downloads a
  // course. EXPORT answers straight away and reports as it goes (SIMEON_EVENT), since
  // a course with its files can take minutes — longer than a message can stay open.

  const fetchCourses = () =>
    fetchAll('/api/v1/courses?enrollment_type=student&state[]=available&include[]=term&per_page=100');

  // Each course's next exam on its own calendar (title as calendarMd reads it: exam, tenta, tentamen…), from
  // today on, asked ten courses at a time (Canvas's limit on context_codes). Never fails the list: a course
  // whose calendar can't be read has no exam. YYYY-MM-DD, or ''.
  const isExamTitle = t => /exam(?!ple)|tenta|omtenta|resit|re-?take|tentamen|midterm|dugga/i.test(t || '');
  async function nextExams(ids) {
    const out = {}, today = new Date().toISOString().slice(0, 10);
    const until = new Date(Date.now() + 366 * 864e5).toISOString().slice(0, 10);
    for (let i = 0; i < ids.length; i += 10) {
      const ctx = ids.slice(i, i + 10).map(id => `context_codes[]=course_${id}`).join('&');
      const evs = await fetchAll(`/api/v1/calendar_events?${ctx}&type=event&start_date=${today}&end_date=${until}&per_page=100`).catch(() => []);
      (evs || []).forEach(e => {
        const id = String(e.context_code || '').replace('course_', ''), d = String(e.start_at || '').slice(0, 10);
        if (!id || !d || d < today || !isExamTitle(e.title)) return;
        if (!out[id] || d < out[id]) out[id] = d;
      });
    }
    return out;
  }

  // Nearest exam first; then courses whose term hasn't ended, the soonest to end first; then the rest as Canvas lists them.
  function byExam(list) {
    const now = new Date().toISOString().slice(0, 10), far = '9999';
    const key = c => c.exam ? `0 ${c.exam}` : c.termEnd && c.termEnd >= now ? `1 ${c.termEnd}` : `2 ${far}`;
    return list.map((c, i) => [c, i]).sort((a, b) => key(a[0]).localeCompare(key(b[0])) || a[1] - b[1]).map(x => x[0]);
  }

  chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
    if (!msg || typeof msg.type !== 'string' || !msg.type.startsWith('SIMEON_')) return;

    if (msg.type === 'SIMEON_PING') {
      sendResponse({ ok: true, host: location.host });
      return;
    }

    if (msg.type === 'SIMEON_COURSES') {
      (async () => {
        // Signed out, Canvas still serves its own login page — and every API call 401s.
        const me = await cfetch('/api/v1/users/self', { credentials: 'include' });
        if (!me.ok) return { ok: false, login: true, host: location.host,
                             error: 'Sign in to Canvas, then try again.', code: 'login' };
        const courses = (await fetchCourses()).filter(c => c && c.id && c.name);
        const exams = await nextExams(courses.map(c => String(c.id))).catch(() => ({}));
        return {
          ok: true, host: location.host,
          courses: byExam(courses.map(c => ({
            id: String(c.id), name: c.name, code: c.course_code || '',
            term: c.term && c.term.name && c.term.name !== 'Default Term' ? c.term.name : '',
            termEnd: String((c.term && c.term.end_at) || c.end_at || '').slice(0, 10),
            exam: exams[String(c.id)] || '',
          }))),
        };
      })().then(sendResponse, e => sendResponse({ ok: false, error: String((e && e.message) || e) }));
      return true; // async sendResponse
    }

    if (msg.type === 'SIMEON_EXPORT') {
      if (!/^\d+$/.test(String(msg.courseId))) {
        sendResponse({ ok: false, error: 'That is not a Canvas course.', code: 'notcourse' });
        return;
      }
      const tell = (kind, extra) => chrome.runtime.sendMessage(
        Object.assign({ type: 'SIMEON_EVENT', to: msg.replyTo, id: msg.id, kind }, extra)).catch(() => {});
      generateMap(msg.courseId, (text, step) => tell('progress', Object.assign({ text }, step || {})), { includeFiles: !!msg.includeFiles, keepNames: !!msg.keepNames })
        .then(r => tell('done', { name: r.name, file: r.file, problems: r.problems || null,
                                  ...(r.problems ? { text: r.problems.summary } : {}) }))
        .catch(e => {
          console.warn('Simeon export error:', e);
          tell('error', { text: (e && e.message) || 'The export failed.', login: !!(e && e.login),
                         code: (e && e.code) || '', status: (e && e.status) || 0 });
        })
        .finally(() => { PROBLEMS = null; });
      sendResponse({ ok: true, started: true });
      return;
    }
  });
})();
