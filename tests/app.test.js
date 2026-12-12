const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

async function render(data, search = '') {
  const elements = new Map();
  const errors = [];
  const element = id => {
    if (!elements.has(id)) elements.set(id, {
      innerHTML: '', textContent: '', value: '', hidden: id === 'error',
      listeners: {}, classList: { add() {}, remove() {}, contains() { return false; } },
      querySelectorAll() { return []; },
      addEventListener(name, fn) { this.listeners[name] = fn; },
      insertAdjacentHTML(position, html) { this.innerHTML += html; }
    });
    return elements.get(id);
  };
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../site/app.js'), 'utf8'), {
    document: { getElementById: element, addEventListener() {} },
    location: { search, pathname: '/', hash: '', protocol: 'https:', hostname: 'example.test' },
    history: { replaceState() {} },
    localStorage: { getItem() { return null; }, setItem() {} },
    navigator: {}, URLSearchParams, URL, setTimeout, clearTimeout,
    console: { error(error) { errors.push(error); } },
    fetch: async () => ({ ok: true, json: async () => data })
  });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(errors, []);
  assert.equal(element('error').hidden, true);
  return element;
}

function fixture() {
  return {
    newDeployments: ['12.2611.1004.12'],
    releases: [
      { version: '12.2604.1003.1006', releaseTrain: '2604', firstAvailabilityDate: '2026-12-01', supported: false },
      { version: '12.2605.1003.1003', releaseTrain: '2605', firstAvailabilityDate: '2026-05-28', supported: true },
      { version: '12.2611.1004.12', releaseTrain: '2611', firstAvailabilityDate: '2026-11-20', supported: true,
        supersedes: [{ version: '12.2611.1004.10', availabilityDate: '2026-12-02' }, { version: '12.2611.1004.9', availabilityDate: '2026-11-20' }] }
    ].map(r => ({ ...r, endOfSupportDate: null, availabilityDate: r.firstAvailabilityDate, osVersion: '24H2', osBuild: '26100.34029' }))
  };
}

test('N-6 status uses source classifications, including the boundary, with no date countdowns', async () => {
  const el = await render(fixture(), '?mine=12.2605.1003.1003');
  assert.match(el('verdict').innerHTML, /supported/);
  assert.match(el('verdict').innerHTML, /exact end of support date is not published/);
  assert.match(el('stats').innerHTML, /Oldest supported train.*2605/);
  assert.match(el('stats').innerHTML, /Latest release.*2611/);
  assert.match(el('retired-rows').innerHTML, /2604.*Date not published/);
  assert.equal(el('range').hidden, true);
  for (const id of ['stats', 'verdict', 'trains', 'retired-rows', 'tl']) {
    assert.doesNotMatch(el(id).innerHTML, /NaN|Invalid Date|\d+ days? left|% of the support period/);
  }
});

test('superseded builds stay selectable and supported, including a bookmarked old build', async () => {
  const el = await render(fixture(), '?mine=12.2611.1004.9');
  assert.equal(el('mine').value, '12.2611.1004.9');
  assert.match(el('mine').innerHTML, /value="12.2611.1004.10"/);
  assert.match(el('verdict').innerHTML, /Superseded builds remain supported/);
  el('mine').listeners.change({ target: { value: '12.2604.1003.1006' } });
  assert.match(el('verdict').innerHTML, /Out of support/);
  assert.doesNotMatch(el('verdict').innerHTML, /Support ended <b>/);
});

test('an explicitly recommended superseded build is not silently replaced by the latest patch', async () => {
  const data = fixture();
  data.newDeployments = ['12.2611.1004.10'];
  const el = await render(data);
  assert.match(el('stats').innerHTML, /Recommended for new deployments.*12\.2611\.1004\.10/);
  assert.match(el('trains').innerHTML, /pill rec/);
});
