(() => {
  'use strict';

  const DAY = 864e5;
  const ENDING_DAYS = 60;
  const MINE_KEY = 'mine';

  const $ = id => document.getElementById(id);
  const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const safeUrl = u => (/^https:\/\//.test(u || '') ? esc(u) : '');
  const parseDate = iso => { const p = iso.split('-').map(Number); return new Date(p[0], p[1] - 1, p[2]); };
  const fmt = d => d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' });
  const fmtMonth = d => d.toLocaleDateString('en-GB', { month: 'short', year: '2-digit' });
  const plural = (n, w) => n + ' ' + w + (n === 1 ? '' : 's');
  const clamp = (n, lo, hi) => Math.min(hi, Math.max(lo, n));

  const today = (() => { const n = new Date(); return new Date(n.getFullYear(), n.getMonth(), n.getDate()); })();
  const STATUS = { sup: 'Supported', end: 'Ending soon', eol: 'Out of support' };

  let releases = [];
  let selectableBuilds = [];
  let trains = [];
  let recommended = null;
  let latest = null;
  const state = { q: '', os: '', retired: false, range: '12' };

  // Count-based support is a source snapshot, not a date the browser can extrapolate.
  function withStatus(obj, firstIso, eolIso) {
    const first = parseDate(firstIso);
    if (!eolIso) {
      return Object.assign({}, obj, { first, eol: null, daysLeft: null, status: obj.supported ? 'sup' : 'eol' });
    }
    const eol = parseDate(eolIso);
    const daysLeft = Math.round((eol - today) / DAY);
    return Object.assign({}, obj, { first, eol, daysLeft, status: daysLeft < 0 ? 'eol' : daysLeft <= ENDING_DAYS ? 'end' : 'sup' });
  }

  function compareVersions(a, b) {
    const pa = a.split('.').map(Number), pb = b.split('.').map(Number);
    for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
      const d = (pa[i] || 0) - (pb[i] || 0);
      if (d) return d;
    }
    return 0;
  }

  function span(days) {
    if (days < 90) return plural(days, 'day');
    if (days < 730) return plural(Math.round(days / 30.4), 'month');
    return plural(Math.round(days / 365.25 * 10) / 10, 'year');
  }

  function leftText(x) {
    if (!x.eol) return STATUS[x.status];
    if (x.daysLeft < 0) return 'ended ' + span(-x.daysLeft) + ' ago';
    if (x.daysLeft === 0) return 'ends today';
    return span(x.daysLeft) + ' left';
  }

  const elapsed = x => clamp((today - x.first) / (x.eol - x.first) * 100, 0, 100);

  let toastTimer;
  function toast(msg) {
    const t = $('toast');
    t.textContent = msg;
    t.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => t.classList.remove('show'), 1800);
  }

  // ---- summary ----
  function renderStats() {
    const supported = trains.filter(t => t.status !== 'eol');
    const next = supported.filter(t => t.eol).sort((a, b) => a.eol - b.eol)[0];
    const oldest = supported.slice().sort((a, b) => a.releaseTrain.localeCompare(b.releaseTrain))[0];
    const stat = (cls, icon, k, v, s) => '<div class="card stat ' + cls + '"><span class="k"><svg class="icon" aria-hidden="true"><use href="#i-' + icon + '"/></svg>' + k + '</span><span class="v">' + v + '</span><span class="s">' + s + '</span></div>';
    $('stats').innerHTML =
      stat('highlight', 'star', 'Recommended for new deployments', esc(recommended.releaseTrain), '<span class="mono">' + esc(recommended.version) + '</span>, ' + (recommended.eol ? 'supported until ' + fmt(recommended.eol) : esc(leftText(recommended)))) +
      stat('', 'rocket', 'Latest release', esc(latest.releaseTrain), 'Released ' + fmt(latest.first)) +
      stat(next && next.status === 'end' ? 'warn' : '', 'clock', next ? 'Next end of support' : 'Oldest supported train',
        next ? esc(next.releaseTrain) + ' <small>' + esc(leftText(next)) + '</small>' : oldest ? esc(oldest.releaseTrain) : 'None',
        next ? fmt(next.eol) : 'N-6 window; no fixed end date') +
      stat('', 'layers', 'Supported trains', String(supported.length),
        supported.length ? esc(supported[supported.length - 1].releaseTrain) + ' to ' + esc(supported[0].releaseTrain) : '');
  }

  // ---- version checker ----
  function renderChecker() {
    const option = r => '<option value="' + esc(r.version) + '">' + esc(r.releaseTrain) + ' · ' + esc(r.version) + '</option>';
    const sorted = selectableBuilds.slice().sort((a, b) => compareVersions(b.version, a.version));
    $('mine').innerHTML = '<option value="">Select your build…</option>' +
      '<optgroup label="In support">' + sorted.filter(r => r.status !== 'eol').map(option).join('') + '</optgroup>' +
      '<optgroup label="Out of support">' + sorted.filter(r => r.status === 'eol').map(option).join('') + '</optgroup>';

    // One-click buttons for the newest build of each supported train, kept in sync with the dropdown
    const supported = trains.filter(t => t.status !== 'eol' && t.rs.length);
    $('quick').insertAdjacentHTML('beforeend', supported.map(t => {
      const v = t.rs[0].version;
      return '<button type="button" class="chip" data-version="' + esc(v) + '" aria-pressed="false" title="' + esc(v) + '" aria-label="' + esc(t.releaseTrain + ' (' + v + ')') + '">' + esc(t.releaseTrain) + '</button>';
    }).join(''));
    $('quick').hidden = supported.length === 0;
  }

  function setMine(version) {
    $('mine').value = version;
    try { localStorage.setItem(MINE_KEY, version); } catch (e) { /* not remembered */ }
    setVerdict();
    saveState();
  }

  function setVerdict() {
    const v = $('mine').value;
    $('quick').querySelectorAll('button.chip').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.version === v)));
    const r = selectableBuilds.find(x => x.version === v);
    const el = $('verdict');
    if (!r) { el.className = 'verdict'; el.innerHTML = ''; return; }

    const title = { sup: 'You\u2019re supported', end: 'Support ends soon', eol: 'Out of support' }[r.status];
    const big = !r.eol ? 'N-6<small>release window</small>' : r.daysLeft < 0 ? (-r.daysLeft) + '<small>' + (r.daysLeft === -1 ? 'day' : 'days') + ' ago</small>' : r.daysLeft + '<small>' + (r.daysLeft === 1 ? 'day' : 'days') + ' left</small>';
    const msg = !r.eol ? (r.supported
      ? 'Listed as supported by Microsoft. Superseded builds remain supported within the release window. An exact end of support date is not published.'
      : 'Listed as out of support by Microsoft. Microsoft Support can only help you update to a supported version.') : {
      sup: 'Supported until <b>' + fmt(r.eol) + '</b>.',
      end: 'Support ends <b>' + fmt(r.eol) + '</b>. Plan your update now.',
      eol: 'Support ended <b>' + fmt(r.eol) + '</b>. Microsoft Support can only help you update to a supported version.'
    }[r.status];
    let path = '';
    if (r.releaseTrain !== latest.releaseTrain) {
      const alt = recommended.releaseTrain !== latest.releaseTrain ? ' · or ' + esc(recommended.releaseTrain) + ' for new deployments' : '';
      path = '<div class="path"><span class="muted">Update path</span><span class="step">' + esc(r.releaseTrain) + '</span><span aria-hidden="true">→</span><span class="visually-hidden">to</span><span class="step to">' + esc(latest.releaseTrain) + '</span><span class="muted">latest' + alt + '</span></div>';
    }

    el.className = 'verdict ' + r.status;
    el.innerHTML = '<div class="head"><span class="title">' + title + '</span><span class="big">' + big + '</span></div>' +
      (r.eol ? '<div class="life ' + r.status + '" role="img" aria-label="' + Math.round(elapsed(r)) + '% of the support period has passed"><i style="width:' + elapsed(r).toFixed(1) + '%"></i></div>' : '') +
      '<div class="life-legend"><span>Released ' + fmt(r.first) + '</span><span>' + (r.eol ? fmt(r.eol) : 'No fixed end date') + '</span></div>' +
      '<p>' + msg + '</p>' + path;
  }

  // ---- timeline ----
  function renderTimeline() {
    if (!trains.length) return;
    if (trains.every(t => !t.eol)) {
      $('range').hidden = true;
      $('tl').innerHTML = '<div class="quick">' + trains.map(t =>
        '<button type="button" class="chip" data-train="' + esc(t.releaseTrain) + '">' +
        esc(t.releaseTrain) + ' · ' + STATUS[t.status] + '</button>'
      ).join('') + '</div>';
      return;
    }
    const months = state.range === 'all' ? 0 : Number(state.range);
    const earliest = new Date(Math.min.apply(null, trains.map(t => t.first)));
    const start = months ? new Date(today.getFullYear(), today.getMonth() - months + 3, 1) : new Date(earliest.getFullYear(), earliest.getMonth(), 1);
    const maxEol = new Date(Math.max.apply(null, trains.map(t => t.eol)));
    const end = new Date(maxEol.getFullYear(), maxEol.getMonth() + 1, 1);
    const pct = d => (d - start) / (end - start) * 100;
    const list = trains.filter(t => t.eol >= start).slice().reverse();

    const days = (end - start) / DAY;
    const step = days > 900 ? 6 : days > 500 ? 3 : 1;
    let ticks = '', grid = '';
    for (let d = new Date(start); d <= end; d = new Date(d.getFullYear(), d.getMonth() + step, 1)) {
      ticks += '<span style="left:' + pct(d).toFixed(2) + '%">' + fmtMonth(d) + '</span>';
      grid += '<div class="tl-grid" style="left:' + pct(d).toFixed(2) + '%"></div>';
    }

    $('tl').innerHTML = '<div class="tl-axis" aria-hidden="true">' + ticks + '</div><div class="tl-rows">' +
      '<div class="tl-layer" aria-hidden="true">' + grid + '<div class="tl-today" style="left:' + pct(today).toFixed(2) + '%"><b>Today</b></div></div>' +
      list.map(t => {
        const l = Math.max(0, pct(t.first)), w = pct(t.eol) - l;
        const isRec = t.releaseTrain === recommended.releaseTrain;
        const label = 'Release ' + t.releaseTrain + ', ' + fmt(t.first) + ' to ' + fmt(t.eol) + ', ' + STATUS[t.status] + (isRec ? ', recommended for new deployments' : '');
        return '<div class="tl-row"><div class="lbl">' + esc(t.releaseTrain) + '<em>' + esc(t.os) + '</em></div><div class="tl-track">' +
          '<button type="button" class="tl-bar ' + t.status + (isRec ? ' rec' : '') + '" data-train="' + esc(t.releaseTrain) + '" style="left:' + l.toFixed(2) + '%;width:' + w.toFixed(2) + '%" title="' + esc(t.releaseTrain + ': ' + fmt(t.first) + ' → ' + fmt(t.eol)) + '" aria-label="' + esc(label) + '">' +
          (t.status === 'eol' ? '' : t.daysLeft + 'd left') + '</button></div></div>';
      }).join('') + '</div>';
  }

  function jumpTo(train) {
    let el = $('train-' + train);
    if (!el) {
      const t = trains.find(x => x.releaseTrain === train);
      if (t && !matches(t)) {
        state.q = ''; state.os = '';
        $('q').value = '';
        pressSeg($('os'), b => b.dataset.os === '');
        draw();
      }
      el = $('train-' + train);
    }
    if (!el) {
      $('retired').open = true;
      el = $('row-' + train);
    }
    if (!el) return;
    el.scrollIntoView({ behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'center' });
    el.classList.add('flash');
    setTimeout(() => el.classList.remove('flash'), 1400);
  }

  // ---- release trains ----
  // Numeric terms match whole version segments, so 2610 finds release 2610 and not OS build 26100.x
  function matches(t) {
    if (state.os && t.osVersions.indexOf(state.os) === -1) return false;
    const hay = [t.releaseTrain, t.os].concat(...t.rs.map(r => [r.version, r.osBuild, r.osVersion].concat((r.supersedes || []).map(s => s.version), (r.features || []).map(f => (f && f.title || '') + ' ' + (f && f.summary || ''))))).join(' ').toLowerCase();
    const tokens = hay.split(/[\s.,;:()]+/);
    return state.q.toLowerCase().split(/\s+/).filter(Boolean).every(w => {
      if (w.indexOf('train:') === 0) return t.releaseTrain === w.slice(6);
      if (/^\d+$/.test(w)) return tokens.indexOf(w) !== -1;
      return hay.indexOf(w) !== -1;
    });
  }

  function features(t) {
    const seen = {};
    return [].concat(...t.rs.map(r => Array.isArray(r.features) ? r.features : [])).filter(f => f && f.title && !seen[f.title] && (seen[f.title] = true));
  }

  function cardHtml(t) {
    const r0 = t.rs[0] || {};
    const feats = features(t);
    const u = r0.urls || {};
    const links = [['What\u2019s new', u.news], ['Security update', u.security], ['Known issues', u.issues]]
      .filter(l => safeUrl(l[1])).map(l => '<a href="' + safeUrl(l[1]) + '" rel="noopener">' + l[0] + '<svg class="icon" aria-hidden="true"><use href="#i-ext"/></svg></a>');
    const zip = r0.solutionUpdate && safeUrl(r0.solutionUpdate.uri);
    if (zip) links.push('<a href="' + zip + '" rel="noopener">Update ZIP<svg class="icon" aria-hidden="true"><use href="#i-ext"/></svg></a>');
    const isRec = t.rs.some(r => r.version === recommended.version || (r.supersedes || []).some(s => s.version === recommended.version));
    const builds = [];
    t.rs.forEach(r => {
      builds.push({ version: r.version, date: r.availabilityDate });
      (r.supersedes || []).forEach(s => builds.push({ version: s.version, date: s.availabilityDate, superseded: true }));
    });

    const featureHtml = feats.length
      ? '<ul class="feats">' + feats.slice(0, 3).map(f => '<li><span><b>' + esc(f.title) + '</b>' + (f.preview ? '<span class="tag">Preview</span>' : '') + '</span></li>').join('') + '</ul>' +
        (feats.length > 3 ? '<span class="more">+ ' + plural(feats.length - 3, 'more highlight') + (safeUrl(u.news) ? ' in the <a href="' + safeUrl(u.news) + '" rel="noopener">release notes</a>' : '') + '</span>' : '')
      : '<span class="more">No feature highlights are listed for this release.' + (safeUrl(u.news) ? ' See the <a href="' + safeUrl(u.news) + '" rel="noopener">release notes</a>.' : '') + '</span>';

    return '<article class="card train" id="train-' + esc(t.releaseTrain) + '" aria-labelledby="train-title-' + esc(t.releaseTrain) + '">' +
      '<div class="top"><h3 id="train-title-' + esc(t.releaseTrain) + '">' + esc(t.releaseTrain) + '<small>OS ' + esc(t.os) + (r0.osBuild ? ' · build ' + esc(r0.osBuild) : '') + '</small></h3>' +
      '<div class="pills">' + (t === latest ? '<span class="pill latest">Latest</span>' : '') + (isRec ? '<span class="pill rec">Recommended</span>' : '') + '<span class="pill ' + t.status + '">' + STATUS[t.status] + '</span></div></div>' +
      '<dl class="dates"><div><dt>Released</dt><dd>' + fmt(t.first) + '</dd></div><div><dt>Ends</dt><dd>' + (t.eol ? fmt(t.eol) : 'Not published') + '</dd></div><div><dt>' + (t.eol ? 'Left' : 'Policy') + '</dt><dd class="' + t.status + '">' + (t.eol ? esc(span(t.daysLeft)) : 'N-6 window') + '</dd></div></dl>' +
      (t.eol ? '<div class="life ' + t.status + '" role="img" aria-label="' + Math.round(elapsed(t)) + '% of the support period has passed"><i style="width:' + elapsed(t).toFixed(1) + '%"></i></div>' : '') +
      '<div class="builds" role="group" aria-label="Builds">' + builds.map(b => '<button type="button" class="build" data-copy="' + esc(b.version) + '" title="' + esc((b.superseded ? 'Superseded build, released ' : 'Released ') + fmt(parseDate(b.date)) + ' · click to copy') + '">' + esc(b.version) + '</button>').join('') + '</div>' +
      featureHtml +
      (links.length ? '<div class="card-links">' + links.join('') + '</div>' : '') +
      '</article>';
  }

  function draw() {
    const shown = trains.filter(matches);
    const live = shown.filter(t => t.status !== 'eol');
    const dead = shown.filter(t => t.status === 'eol');
    const totalLive = trains.filter(t => t.status !== 'eol').length;
    const filtered = state.q || state.os;

    $('trains').innerHTML = live.map(cardHtml).join('') || '<p class="empty">No supported release trains match.</p>';
    $('count').textContent = (filtered ? live.length + ' of ' + totalLive : totalLive) + ' supported ' + (totalLive === 1 ? 'train' : 'trains') +
      (filtered ? ' match' : ' · support status from Microsoft\u2019s release tables');
    $('retired-sum').textContent = 'Out of support · ' + plural(dead.length, 'train');
    $('retired-rows').innerHTML = dead.map(t =>
      '<tr id="row-' + esc(t.releaseTrain) + '"><td><b>' + esc(t.releaseTrain) + '</b></td><td class="mono">' + t.rs.map(r => esc(r.version)).join(', ') + '</td><td>' + esc(t.os) + '</td><td>' + fmt(t.first) + '</td><td>' + (t.eol ? fmt(t.eol) + ' <span class="muted">(' + esc(span(-t.daysLeft)) + ' ago)</span>' : 'Date not published') + '</td></tr>'
    ).join('') || '<tr><td colspan="5" class="muted">No out of support trains match.</td></tr>';
    saveState();
  }

  // ---- URL state ----
  function pressSeg(group, isPressed) {
    group.querySelectorAll('button').forEach(b => b.setAttribute('aria-pressed', String(isPressed(b))));
  }

  function loadState() {
    const p = new URLSearchParams(location.search);
    state.q = p.get('q') || '';
    state.os = p.get('os') === '24H2' || p.get('os') === '23H2' ? p.get('os') : '';
    state.retired = p.get('retired') === '1';
    $('q').value = state.q;
    pressSeg($('os'), b => b.dataset.os === state.os);
    $('retired').open = state.retired;
    let mine = p.get('mine') || '';
    if (!mine) { try { mine = localStorage.getItem(MINE_KEY) || ''; } catch (e) { /* ignore */ } }
    return mine;
  }

  function saveState() {
    const p = new URLSearchParams();
    if (state.q) p.set('q', state.q);
    if (state.os) p.set('os', state.os);
    if (state.retired) p.set('retired', '1');
    if ($('mine').value) p.set('mine', $('mine').value);
    const qs = p.toString();
    history.replaceState(null, '', location.pathname + (qs ? '?' + qs : '') + location.hash);
  }

  function bind() {
    $('mine').addEventListener('change', e => setMine(e.target.value));
    $('quick').addEventListener('click', e => {
      const b = e.target.closest('button.chip');
      if (b) setMine($('mine').value === b.dataset.version ? '' : b.dataset.version);
    });
    $('q').addEventListener('input', e => { state.q = e.target.value.trim(); draw(); });
    $('os').addEventListener('click', e => {
      const b = e.target.closest('button');
      if (!b) return;
      state.os = b.dataset.os;
      pressSeg($('os'), x => x === b);
      draw();
    });
    $('range').addEventListener('click', e => {
      const b = e.target.closest('button');
      if (!b) return;
      state.range = b.dataset.r;
      pressSeg($('range'), x => x === b);
      renderTimeline();
    });
    $('tl').addEventListener('click', e => {
      const b = e.target.closest('[data-train]');
      if (b) jumpTo(b.dataset.train);
    });
    $('retired').addEventListener('toggle', () => { state.retired = $('retired').open; if (releases.length) saveState(); });
    document.addEventListener('click', e => {
      const c = e.target.closest('[data-copy]');
      if (!c) return;
      const text = c.classList.contains('build') ? c.dataset.copy : new URL(c.dataset.copy, location.href).href;
      if (!navigator.clipboard) { toast('Copying is not available here'); return; }
      navigator.clipboard.writeText(text).then(() => toast('Copied ' + text), () => toast('Could not copy'));
    });
  }

  function buildTrains(data) {
    const source = Array.isArray(data.trains) && data.trains.length ? data.trains : Object.values(releases.reduce((acc, r) => {
      const t = acc[r.releaseTrain] || (acc[r.releaseTrain] = { releaseTrain: r.releaseTrain, osVersions: [], firstAvailabilityDate: r.firstAvailabilityDate, endOfSupportDate: r.endOfSupportDate, supported: false });
      t.supported = t.supported || r.supported;
      if (t.osVersions.indexOf(r.osVersion) === -1) t.osVersions.push(r.osVersion);
      if (r.firstAvailabilityDate < t.firstAvailabilityDate) t.firstAvailabilityDate = r.firstAvailabilityDate;
      if (r.endOfSupportDate > t.endOfSupportDate) t.endOfSupportDate = r.endOfSupportDate;
      return acc;
    }, {}));
    return source.map(t => {
      const rs = releases.filter(r => r.releaseTrain === t.releaseTrain).sort((a, b) => compareVersions(b.version, a.version));
      const osVersions = Array.isArray(t.osVersions) ? t.osVersions : [];
      return withStatus(Object.assign({}, t, { rs, osVersions, os: osVersions.join(' + ') }), t.firstAvailabilityDate, t.endOfSupportDate);
    }).sort((a, b) => b.releaseTrain.localeCompare(a.releaseTrain));
  }

  function init(data) {
    releases = data.releases.map(r => withStatus(r, r.firstAvailabilityDate, r.endOfSupportDate));
    const builds = new Map(releases.map(r => [r.version, r]));
    releases.forEach(r => (r.supersedes || []).forEach(s => {
      if (!builds.has(s.version)) builds.set(s.version, Object.assign({}, r, { version: s.version, availabilityDate: s.availabilityDate }));
    }));
    selectableBuilds = Array.from(builds.values());
    trains = buildTrains(data);
    const rec = Array.isArray(data.newDeployments) ? data.newDeployments : [];
    recommended = selectableBuilds.find(r => rec.indexOf(r.version) !== -1) || releases.find(r => r.newDeployments) || releases.slice().sort((a, b) => compareVersions(b.version, a.version))[0];
    latest = trains[0];

    if (data.generatedAt) {
      const g = new Date(data.generatedAt);
      const ago = Math.max(0, Math.round((today - new Date(g.getFullYear(), g.getMonth(), g.getDate())) / DAY));
      $('updated').textContent = 'Data last changed ' + fmt(g) + '.';
      $('fresh').textContent = 'Data changed ' + (ago === 0 ? 'today' : ago === 1 ? 'yesterday' : ago + ' days ago');
      $('fresh').title = 'The release data last changed on ' + fmt(g) + '. It is checked daily.';
      $('fresh').hidden = false;
    }

    renderStats();
    renderChecker();
    const mine = loadState();
    $('mine').value = mine && selectableBuilds.some(r => r.version === mine) ? mine : '';
    setVerdict();
    renderTimeline();
    draw();
  }

  bind();

  fetch('data/releases.json', { cache: 'no-cache' })
    .then(r => { if (!r.ok) throw new Error(r.status); return r.json(); })
    .then(init)
    .catch(err => {
      console.error(err);
      $('error').hidden = false;
    });

  // Cache the site so it keeps working offline after the first visit
  if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost' || location.hostname === '127.0.0.1')) {
    navigator.serviceWorker.register('sw.js').catch(() => { /* offline support is best effort */ });
  }
})();
