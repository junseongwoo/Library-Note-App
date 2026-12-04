// Runs inside JavaScriptCore. The view controllers and all drawing are native.
function planLibrary(remote, jobs, device) {
  const docs = new Map(remote.map(doc => [doc.id, doc]));
  const changed = new Map();
  const same = (a, b) => {
    if (a === b) return true;
    if (!a || !b || typeof a !== 'object' || typeof b !== 'object') return false;
    const keys = Object.keys(a);
    return keys.length === Object.keys(b).length && keys.every(k => Object.hasOwn(b, k) && same(a[k], b[k]));
  };
  function appended(base, lines) {
    return lines.length >= base.length && base.every((line, i) => same(line, lines[i]));
  }
  for (const job of jobs) {
    let doc = docs.get(job.fork) || docs.get(job.doc);
    if ((doc?.nativeClock?.[device] || 0) >= job.seq) continue;
    let conflict = false;
    if (job.kind === 'create') {
      doc = doc || job.seed;
    } else if (job.kind === 'note') {
      conflict = !doc || Object.keys(job.after).some(k =>
        (doc[k] || '') !== job.before[k] && (doc[k] || '') !== job.after[k]);
    } else if (job.kind === 'ink') {
      conflict = !doc || doc.file !== job.seed.file;
      if (!conflict) {
        const page = doc.ink?.[job.page] || [];
        if (!same(page, job.before) && !same(page, job.after)) {
          if (appended(job.before, page) && appended(job.before, job.after)) {
            let i = job.before.length;
            while (i < page.length && i < job.after.length && same(page[i], job.after[i])) i++;
            doc = {...doc, ink: {...doc.ink, [job.page]: page.concat(job.after.slice(i))}};
          } else conflict = true;
        } else doc = {...doc, ink: {...doc.ink, [job.page]: job.after}};
      }
    } else throw Error('알 수 없는 변경입니다.');
    if (conflict) {
      const source = doc && doc.file === job.seed.file ? doc : job.seed;
      doc = {...source, id: job.fork, title: (job.seed.title || '메모') + ' (기기 수정본)'};
      if (job.kind === 'ink') doc.ink = {...doc.ink, [job.page]: job.after};
    }
    if (job.kind === 'note') {
      doc = {...doc, ...job.after};
      if (conflict && 'title' in job.after) doc.title += ' (기기 수정본)';
    }
    doc = {...doc, time: Math.max(doc.time || 0, job.time), nativeClock: {...doc.nativeClock, [device]: job.seq}};
    docs.set(doc.id, doc);
    changed.set(doc.id, doc);
  }
  const original = new Map(remote.map(d => [d.id, d]));
  const patches = Array.from(changed.values(), doc => {
    if (!doc.ink || original.get(doc.id)?.file !== doc.file) return doc;
    const {ink, ...fields} = doc, previous = original.get(doc.id).ink || {};
    const patch = {};
    for (const page of Object.keys(ink)) {
      const before = previous[page] || [], after = ink[page];
      if (same(before, after)) continue;
      let keep = 0;
      while (keep < before.length && keep < after.length && same(before[keep], after[keep])) keep++;
      patch[page] = keep ? {keep, lines: after.slice(keep)} : after;
    }
    return {...fields, inkPatch: patch};
  });
  return {docs: Array.from(docs.values()), patches, order: Array.from(docs.keys())};
}
function readLibraryRevision(base, revision) {
  if (!revision.changes) return revision.docs;
  const byId = new Map(base.map(doc => [doc.id, doc]));
  for (const record of revision.docs) {
    if (!record.inkPatch) { byId.set(record.id, record); continue; }
    const {inkPatch, ...fields} = record, previous = byId.get(record.id);
    const ink = previous?.file === record.file ? {...previous.ink} : {};
    for (const [page, patch] of Object.entries(inkPatch)) {
      if (patch === null) delete ink[page];
      else if (Array.isArray(patch)) ink[page] = patch;
      else {
        const old = ink[page] || [];
        if (!Number.isInteger(patch.keep) || patch.keep < 0 || patch.keep > old.length || !Array.isArray(patch.lines))
          throw Error('필기 기록을 확인해 주세요.');
        ink[page] = old.slice(0, patch.keep).concat(patch.lines);
      }
    }
    byId.set(record.id, {...fields, ink});
  }
  return revision.order.map(id => {
    if (!byId.has(id)) throw Error('자료 목록을 확인해 주세요.');
    return byId.get(id);
  });
}
