// Taps through every flow of the built page on both phones. Run: PPTR=<folder with node_modules/puppeteer-core>/ node design/setups/check.mjs
import assert from 'node:assert'; import { createRequire } from 'node:module';
const m = createRequire(process.env.PPTR || import.meta.url)('puppeteer-core'), pp = m.default || m;
const url = new URL('prism-setups.html', import.meta.url).href;
const b = await pp.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: 'new' });
const run = async dev => {
  const p = await (await b.createBrowserContext()).newPage(), errs = []; p.on('pageerror', e => errs.push(e.message));
  await p.setViewport({ width: 1480, height: 950 }); await p.goto(url, { waitUntil: 'load' });
  if (dev === 'and') await p.select('#dev', 'and');
  const r = await p.evaluate(() => {
    const out = [], ph = document.querySelectorAll('.phone'), ok = (c, m) => { if (!c) out.push(m); };
    const el = ph[0], q = s => el.querySelector(s), all = s => el.querySelectorAll(s), hit = s => { const e = typeof s === 'string' ? q(s) : s; if (!e) { out.push('missing ' + s); return; } e.click(); }, scr = () => el.dataset.screen;
    // every screen on the board fits its phone
    ph.forEach((x, i) => { const v = x.querySelector('.view'); ok(v.scrollWidth <= v.clientWidth, 'wide screen ' + i + ' ' + x.dataset.screen + ' ' + v.scrollWidth); });
    // filters: every platform and style gives the right count
    for (const pl of ['ios', 'and', 'all']) { hit('[data-do="menu:plat"]'); hit(`[data-do="set:plat:${pl}"]`); for (const st of STYLES) { hit(`[data-do="style:${st}"]`); const want = SETUPS.filter(s => (pl === 'all' || s.plat === pl) && s.styles.includes(st)).length; ok(all('.st').length === want, `filter ${pl} ${st} ${all('.st').length}/${want}`); hit(`[data-do="style:${st}"]`); } }
    hit('[data-do="menu:sort"]'); hit('[data-do="set:sort:saved"]'); ok(q('.st .t-rowTitle').textContent === 'City at Zero', 'sort');
    // every setup opens and can be finished
    for (const s of SETUPS) { DO.setup(phones[0], s.id); ok(scr() === 'setup', 'open ' + s.id); hit('[data-do^="full:lock"]'); ok(q('.full.open'), 'full'); hit('.full [data-do="close"]'); hit('.act [data-do^="get:"]'); let n = 0; while (q('.more [data-do^="tick"]') && n++ < 12) hit('.more [data-do^="tick"]'); ok(/That's the look/.test(el.textContent), 'finish ' + s.id); hit('[data-do="back"], [aria-label="Back"]'); ok(scr() === 'setup', 'back from get: ' + scr()); hit('[aria-label="Back"]'); ok(scr() === 'setups', 'back to list: ' + scr()); }
    // explore: every shelf has something, search finds, misses and preserves special characters
    hit('[data-do="push:explore"]'); [...all('[data-do^="list:"]')].map(x => x.dataset.do).forEach(d => { const e = [...all('[data-do^="list:"]')].find(x => x.dataset.do === d); e.click(); ok(all('.st').length, 'empty ' + d); hit('[aria-label="Back"]'); });
    const type = (s, v) => { const i = q(s); i.value = v; i.dispatchEvent(new Event('input', { bubbles: true })); };
    type('[data-in=q]', 'kwgt'); ok(all('.st').length === 5, 'kwgt ' + all('.st').length);
    type('[data-in=q]', '"dark" & <b>zz'); ok(phones[0].q === '"dark" & <b>zz', 'raw q'); ok(/No setups found/.test(el.textContent), 'no result'); draw(phones[0], 1); ok(q('[data-in=q]').value === '"dark" & <b>zz', 'q redraw');
    hit('[aria-label="Back"]');
    // submit from nothing, Back in the middle, remove screenshot, escaping, Fix it, Withdraw and fresh second submit
    hit('.p-fab'); hit('[data-do="push:add1"]'); ok(q('.act .p-btn').disabled, 'next off'); hit('[data-do="pick:home"]'); hit('[data-do="pick:lock"]'); ok(!q('.act .p-btn').disabled, 'next on');
    ok(all('.slot .shot')[1].getAttribute('role') === 'img', 'lock shot img');
    hit('[data-hide="todo22"]'); ok(q('.wg.hid'), 'blur'); hit('.act .p-btn'); ok(scr() === 'add2', 'add2');
    hit('[aria-label="Back"]'); ok(scr() === 'add1' && q('.wg.hid'), 'back keeps draft');
    hit('[data-do="unpick:home"]'); ok(q('.act .p-btn').disabled && !q('.wg.hid'), 'unpick disables next and clears blur');
    hit('[data-do="pick:home"]'); hit('[data-hide="todo22"]'); hit('.act .p-btn');
    if (phones[0].dev === 'and') { hit('[data-do="open:launcher"]'); hit('[data-do="launcher:Niagara Launcher"]'); ok(q('[data-do="open:launcher"] .t-rowTitle').textContent === 'Niagara Launcher', 'launcher saved'); }
    hit('[data-do="open:widget1"]'); hit('[data-do^="app:1:"]'); ok(!/Which app/.test(el.textContent), 'app set'); hit('.act .p-btn');
    ok(q('[data-send]').disabled, 'send off');
    type('[data-in=name]', '<i>My "setup"'); type('[data-in=note]', '</textarea><b class="xss">x</b>');
    hit('[data-do="tag:Soft"]');
    ok(q('[data-in=name]').value === '<i>My "setup"', 'escaped name input');
    ok(q('[data-in=note]').value === '</textarea><b class="xss">x</b>', 'escaped note textarea');
    ok(!q('.xss'), 'no xss');
    ok(q('.finish .shot').getAttribute('aria-label').includes('<i>My "setup"'), 'escaped shot label');
    ok(!q('[data-send]').disabled, 'send on'); hit('[data-send]'); ok(el.textContent.includes('<i>My "setup" is in review'), 'escaped sent'); hit('[data-do="uploads"]'); ok(scr() === 'uploads', 'uploads');
    hit('[data-do="fix"]'); ok(scr() === 'add1' && phones[0].d.name === 'Loud Monday' && !q('.wg.hid'), 'fix opens Loud Monday unblurred');
    hit('[aria-label="Back"]'); ok(scr() === 'uploads' && el.textContent.includes('<i>My "setup"'), 'back from fix keeps in review');
    hit('[data-do="fix"]'); hit('[data-hide^="cal"]'); ok(q('.wg.hid'), 'blur Loud Monday cal'); hit('.act .p-btn'); hit('.act .p-btn'); hit('[data-send]'); hit('[data-do="uploads"]');
    ok(el.textContent.includes('Loud Monday') && !el.textContent.includes('Needs a change'), 'fixed clears rejection');
    hit('[data-do="withdraw"]'); ok(!el.textContent.includes('In review'), 'withdraw clears review');
    hit('[aria-label="Back"]'); ok(scr() === 'setups', 'uploads back ' + scr());
    hit('.p-fab'); hit('[data-do="push:add1"]'); ok(q('.act .p-btn').disabled && !phones[0].d.home, 'second submit starts fresh');
    hit('[aria-label="Back"]');
    // cross-platform setup page
    const cross = phones.find(x => x.el.getAttribute('aria-label') === 'From the other phone');
    ok(cross.el.textContent.includes('The rest of this setup needs'), 'cross note');
    const badToast = [...cross.el.querySelectorAll('.p-group .p-row')].some(r => r.dataset.toast === 'Already on your phone' || (cross.dev === 'ios' && /Google Play/.test(r.dataset.toast || '')) || (cross.dev === 'and' && /App Store/.test(r.dataset.toast || '')));
    ok(!badToast, 'cross platform toasts');
    cross.el.querySelector('.act [data-do^="get:"]').click();
    ok(!/\b1 steps\b/.test(cross.el.textContent), 'singular step copy');
    ok(cross.el.querySelector('.p-prog[role="progressbar"]'), 'progress role');
    // favourites, Wallpapers segment, empty state and profile Walls tab
    const sv = phones.find(x => x.el.getAttribute('aria-label') === 'Favourites');
    sv.el.querySelector('[data-do="savedseg:0"]').click(); ok(sv.el.querySelectorAll('.p-wall').length > 0, 'saved walls seg');
    sv.el.querySelector('[data-do="savedseg:1"]').click();
    while (sv.el.querySelector('.st .hrt')) sv.el.querySelector('.st .hrt').click();
    ok(/No setups saved/.test(sv.el.textContent), 'saved empty state');
    sv.el.querySelector('.center .p-btn').click(); ok(sv.screen === 'setups', 'empty browse');
    const prof = phones.find(x => x.el.getAttribute('aria-label') === 'Creator profile');
    prof.el.querySelector('[data-do="proftab:0"]').click(); ok(prof.el.querySelectorAll('.p-wall').length > 0, 'profile walls tab');
    // board Back targets
    phones.forEach(start);
    for (const [label, want] of [['A shelf', 'explore'], ['Get the look', 'setup'], ['2. Parts', 'add1'], ['3. Name and style', 'add2'], ['Favourites', 'collections']]) {
      const phx = phones.find(x => x.el.getAttribute('aria-label') === label);
      phx.el.querySelector('[aria-label="Back"]').click();
      ok(phx.screen === want, `board back ${label} -> ${phx.screen}/${want}`);
    }
    // toast cleared on Start again, theme updates data-theme, scroll updates data-over, .lead-ic bg
    phones.forEach(start);
    const sp = phones.find(x => x.el.getAttribute('aria-label') === 'Setup page');
    sp.el.querySelector('[data-toast]').click(); ok(sp.el.querySelector(':scope > .p-toast.open'), 'toast open');
    sp.el.closest('figure').querySelector('[data-reset]').click(); ok(!sp.el.querySelector(':scope > .p-toast.open'), 'toast cleared on reset');
    sp.el.querySelector('.view').scrollTop = 600; sp.el.querySelector('.view').dispatchEvent(new Event('scroll'));
    ok(sp.el.dataset.over === 'false', 'scrolled status over false');
    DO.setup(sp, 'sunday');
    ok(getComputedStyle(sp.el.querySelector('.lead-ic')).backgroundColor === 'rgb(235, 218, 214)', 'lead-ic soft bg');
    // keyboard & screen reader basics: focus preserved after redraw, Escape returns focus, Enter on .p-wall, no exposed .ic
    phones.forEach(start);
    const chip = q('[data-do="style:Minimal"]'); chip.focus(); chip.click();
    ok(document.activeElement?.dataset?.do === 'style:Minimal', 'focus kept on chip');
    const platBtn = q('[data-do="menu:plat"]'); platBtn.focus(); platBtn.click();
    ok(el.querySelector('.p-menu')?.contains(document.activeElement), 'focus moves into menu');
    el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    ok(document.activeElement?.dataset?.do === 'menu:plat', 'Escape restores menu trigger focus');
    const fab = q('.p-fab'); fab.focus(); fab.click();
    ok(el.querySelector('.p-sheet')?.contains(document.activeElement), 'focus moves into sheet');
    q('[data-do="push:add1"]').click();
    ok(el.contains(document.activeElement) && document.activeElement !== document.body, 'focus kept after sheet nav');
    const homeTab = q('[data-tab="home"]');
    if (!homeTab) { hit('[aria-label="Back"]'); }
    q('[data-tab="home"]').click();
    const wt = q('.p-wall'); wt.focus(); wt.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
    ok(scr() === 'wall', 'Enter activates wall tile');
    q('[aria-label="Share"]').click(); ok(el.querySelector(':scope > .p-toast.open')?.textContent.includes('Link copied'), 'wall share toast');
    q('.p-chip').click(); ok(el.querySelector(':scope > .p-toast.open')?.textContent.includes('Same as today'), 'wall preview feedback');
    ok(document.querySelectorAll('.phone .status:not([aria-hidden="true"])').length === 0, 'status hidden');
    const exposedIc = [...document.querySelectorAll('.phone .ic')].filter(e => !e.closest('[aria-hidden="true"]'));
    ok(exposedIc.length === 0, 'exposed .ic: ' + exposedIc.length);
    // tabs and nav fit
    phones.forEach(start);
    for (const t of ['home', 'search', 'rewards', 'collections', 'setups']) { hit(`[data-tab="${t}"]`); ok(scr() === t, 'tab ' + t); ok(q('.p-nav [aria-selected="true"]')?.dataset.tab === t, 'nav shows ' + t); const n = q('.p-nav').getBoundingClientRect(), k = q('.p-fab').getBoundingClientRect(); ok(k.right <= n.right, 'nav fits'); }
    return { out };
  });
  await p.select('#theme', 'Material Dark');
  assert.deepEqual(await p.evaluate(() => [document.documentElement.dataset.theme, phones[0].el.dataset.mode]), ['dark', 'dark'], dev + ' dark theme');
  await p.select('#theme', 'Frost White');
  assert.deepEqual(await p.evaluate(() => [document.documentElement.dataset.theme, phones[0].el.dataset.mode]), ['light', 'light'], dev + ' light theme');
  assert.deepEqual([r.out, errs], [[], []], dev);
};
const mob = async width => { const p = await (await b.createBrowserContext()).newPage(); await p.setViewport({ width, height: 844, deviceScaleFactor: 2, isMobile: true, hasTouch: true }); await p.goto(url, { waitUntil: 'networkidle0' }); const w = await p.evaluate(() => [document.documentElement.scrollWidth, innerWidth]); assert.ok(w[0] <= w[1], `sideways scroll at ${width}: ${w[0]} > ${w[1]}`); };
try { await Promise.all([run('ios'), run('and'), mob(320), mob(390)]); console.log('ok'); } finally { await b.close(); }
