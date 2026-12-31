// Every phone on the page is its own working copy of the prototype.
const LOOK = settings({ titles: 'calm', bottomBar: 'float', create: 'ring' }); // what 1099 ships, see design/tokens.json
const $ = (q, el = document) => el.querySelector(q), $$ = (q, el = document) => [...el.querySelectorAll(q)];
const ui = { dev: 'ios', theme: matchMedia('(prefers-color-scheme: dark)').matches ? 'Material Dark' : 'Frost White' };
const phones = [];
const fresh = () => ({ home: false, lock: false, hidden: [], own: false, icons: ui.dev === 'ios' ? 'clear' : 'you', launcher: ui.dev === 'ios' ? '' : 'Lawnchair', base: null, fixing: false, sent: false, name: '', note: '', styles: [], widgets: [['Calendar', 'Calendar'], ['Photo', ''], ['To-do', ui.dev === 'ios' ? 'Reminders' : 'Google Tasks']] });
const filled = o => ({ ...fresh(), home: true, lock: true, hidden: ['cal42'], ...o });

const paint = el => {
  const t = THEMES.find(x => x[0] === ui.theme), dark = !!t[4];
  for (const [k, v] of Object.entries(cssVars(LOOK, dark, t))) el.style.setProperty(k, v);
  for (const k of VARIANTS) el.dataset[k] = LOOK[k];
  el.dataset.mode = dark ? 'dark' : 'light'; el.dataset.heart = LOOK.heart; el.dataset.morph = LOOK.morph; el.dataset.dev = ui.dev;
};
const focusSel = el => {
  if (!el) return null;
  for (const a of ['data-do', 'data-hide', 'data-tab', 'data-page', 'data-in', 'id']) {
    const v = el.getAttribute(a);
    if (v) return `[${a}="${CSS.escape(v)}"]`;
  }
  return null;
};

function draw(p, keep, focusFallback) {
  const body = $('.body', p.el), y = keep ? $('.view', body)?.scrollTop : 0, x = keep ? $('[data-pager]', body)?.scrollLeft : 0;
  const hadFocus = p.el.contains(document.activeElement), prevKey = hadFocus ? focusSel(document.activeElement) : null;
  const wasOver = p._over || null, nowOver = p.sheet ? 'sheet' : p.full ? 'full' : p.menu ? 'menu' : null;
  p._over = nowOver;
  const w = p.sheet?.match(/^widget(\d)$/);
  body.innerHTML = PAGES[p.screen](p) + (w ? widgetSheet(p, +w[1]) : p.sheet ? SHEETS[p.sheet](p) : '');
  const v = $('.view', body);
  if (keep) { v.classList.remove('push'); v.scrollTop = y || 0; const pg = $('[data-pager]', body); if (pg) pg.scrollLeft = x || 0; }
  $$('.ic', body).forEach(e => e.setAttribute('translate', 'no'));
  p.el.dataset.screen = p.screen;
  const overH = { setup: 514, wall: 508, profile: 148 }[p.screen];
  const syncOver = () => { p.el.dataset.over = overH ? v.scrollTop < overH : false; };
  syncOver();
  if (overH) v.addEventListener('scroll', syncOver, { passive: true });
  $('.status span', p.el).textContent = ui.dev === 'ios' ? '9:41' : '10:24';
  const pager = $('[data-pager]', body);
  if (pager) pager.onscroll = () => { const i = Math.round(pager.scrollLeft / 226); $$('[data-page]', body).forEach((b, n) => b.setAttribute('aria-pressed', n === i)); };
  if (p.sheet || p.full) $$('.view, .act, .p-nav', body).forEach(e => { e.inert = true; });
  if (hadFocus) {
    let target = null;
    if (nowOver && nowOver !== wasOver) {
      target = nowOver === 'sheet' ? $('.p-sheet input, .p-sheet button', body)
        : nowOver === 'full' ? $('.full .p-ib', body)
        : $('.p-menu [aria-checked="true"], .p-menu button', body);
    } else {
      if (!nowOver && wasOver && p.returnFocus) { target = $(p.returnFocus, body); p.returnFocus = null; }
      if (!target && keep) target = (prevKey && $(prevKey, body)) || (focusFallback && $(focusFallback, body));
      if (!target) {
        target = (focusFallback && $(focusFallback, body)) || $('.view h1', body) || $('.view [aria-label="Back"]', body);
        if (target && target.tagName === 'H1') target.setAttribute('tabindex', '-1');
      }
    }
    target?.focus({ preventScroll: true });
  }
}
const go = (p, screen, to) => { p.stack.push([p.screen, p.setup, p.list, p.w]); Object.assign(p, { screen, sheet: null, menu: null, full: null }, to); draw(p); };
const toast = (p, t) => { const el = $(':scope > .p-toast', p.el); el.innerHTML = ic('check_circle', 'solid s18') + t; el.classList.add('open'); clearTimeout(p.tm); p.tm = setTimeout(() => el.classList.remove('open'), 1900); };

const DO = {
  back(p) { const b = p.stack.pop(); [p.screen, p.setup, p.list, p.w] = b || ['setups']; p.w ||= 'lavender'; p.sheet = p.menu = p.full = null; draw(p); },
  push(p, s) { if (s === 'add1' && (p.d.sent || (p.screen !== 'add1' && !p.d.home))) p.d = fresh(); go(p, s); },
  fix(p) { const base = p.dev === 'ios' ? 'wet' : 'marmalade', s = byId(base); p.d = { ...fresh(), base, home: true, lock: false, hidden: [], icons: s.icons, launcher: s.launcher || '', name: 'Loud Monday', styles: ['Colourful'], fixing: true }; go(p, 'add1'); },
  setup(p, id) { go(p, 'setup', { setup: id }); },
  get(p, id) { go(p, 'get', { setup: id }); }, wall(p, w) { go(p, 'wall', { w }); }, list(p, list) { go(p, 'list', { list }); },
  open(p, s) { p.sheet = s; draw(p, 1); }, menu(p, m) { p.menu = m; draw(p, 1); }, close(p) { p.sheet = p.menu = p.full = null; draw(p, 1); }, full(p, k) { p.full = k; draw(p, 1); },
  set(p, k, v) { p[k] = v; p.menu = null; draw(p); }, style(p, t) { p.style = p.style === t ? null : t; const x = $('.p-chips', p.el).scrollLeft; draw(p, 1); $('.p-chips', p.el).scrollLeft = x; },
  fav(p, id) { p.fav.has(id) ? p.fav.delete(id) : p.fav.add(id); if (p.screen === 'saved') return draw(p, 1, '.st .hrt, .center .p-btn'); $$(`[data-do="fav:${id}"]`, p.el).forEach(b => b.setAttribute('aria-pressed', p.fav.has(id))); if (p.fav.has(id)) toast(p, 'Added to favourites'); },
  tick(p, i) { const d = p.done[p.setup] ||= new Set(); d.has(+i) ? d.delete(+i) : d.add(+i); draw(p, 1); if (d.size === steps(byId(p.setup), p.dev).length) $('.view', p.el).scrollTop = 1e5; },
  pick(p, k) { p.d[k] = true; draw(p, 1, `[data-do="unpick:${k}"]`); }, unpick(p, k) { p.d[k] = false; if (k === 'home') p.d.hidden = []; draw(p, 1, `[data-do="pick:${k}"]`); },
  icons(p, k) { p.d.icons = k; draw(p, 1); }, own(p, v) { p.d.own = v === '1'; DO.close(p); }, launcher(p, l) { p.d.launcher = l; DO.close(p); }, app(p, i, a) { p.d.widgets[i][1] = a; DO.close(p); },
  tag(p, t) { const s = p.d.styles, i = s.indexOf(t); i >= 0 ? s.splice(i, 1) : s.length < 2 ? s.push(t) : toast(p, 'Two styles at most'); draw(p, 1); },
  send(p) { p.sent = { ...p.d, name: p.d.name.trim(), hidden: [...p.d.hidden], styles: [...p.d.styles], widgets: p.d.widgets.map(w => [...w]) }; if (p.d.fixing) p.fixed = true; p.d.sent = true; p.sheet = 'sent'; draw(p, 1); },
  withdraw(p) { p.sent = null; draw(p, 1, '.view h1'); toast(p, 'Setup withdrawn'); },
  uploads(p) { p.stack = [['setups']]; p.screen = 'uploads'; p.upTab = 0; p.sheet = null; draw(p); },
  savedseg(p, i) { p.savedSeg = +i; draw(p, 1); }, proftab(p, i) { p.profTab = +i; draw(p, 1); }, uptab(p, i) { p.upTab = +i; draw(p, 1); },
};

function click(p, e) {
  const over = e.target.matches('[data-close]'); if (over) return DO.close(p);
  const hide = e.target.closest('[data-hide]');
  if (hide) { const h = p.d.hidden, i = h.indexOf(hide.dataset.hide); i >= 0 ? h.splice(i, 1) : h.push(hide.dataset.hide); return draw(p, 1); }
  const b = e.target.closest('button, [data-go]'); if (!b) return;
  const { tab, do: act, page, w } = b.dataset;
  if (page) { const pg = $('[data-pager]', p.el); return pg.scrollTo({ left: page * 226, behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }); }
  if (tab) { p.stack = []; p.screen = tab; p.sheet = p.menu = p.full = null; if (tab === 'collections' || tab === 'setups') p.style = null; return draw(p, 0, `[data-tab="${tab}"]`); }
  if (act) { const [f, ...a] = act.split(':'); if (['open', 'menu', 'full', 'send'].includes(f)) p.returnFocus = focusSel(b); DO[f](p, ...a); }
  if (b.dataset.toast) toast(p, b.dataset.toast);
  if ('follow' in b.dataset) b.textContent = b.textContent === 'Follow' ? 'Following' : 'Follow';
  else if ('toggle' in b.dataset) b.setAttribute('aria-pressed', b.getAttribute('aria-pressed') !== 'true');
  else if (b.dataset.go) { if (b.dataset.go === '1') DO.back(p); else if (b.dataset.go === 'wall') DO.wall(p, w); else if (PAGES[b.dataset.go]) { p.screen = b.dataset.go; draw(p); } }
  else {
    const set = !act && !b.dataset.toast && b.closest('.p-seg, .p-tabs');
    if (set) $$('button', set).forEach(x => x.setAttribute('aria-selected', x === b));
    else if ((p.screen === 'home' || p.screen === 'search') && !act && b.closest('.p-chips')) $$('button', b.closest('.p-chips')).forEach(x => x.setAttribute('aria-pressed', x === b));
    else if (!act && !b.dataset.toast) toast(p, 'Same as today');
  }
}
function input(p, e) {
  const k = e.target.dataset.in, v = e.target.value;
  if (k === 'q') { p.q = v; $('[data-results]', p.el).innerHTML = results(p); }
  if (k === 'name' || k === 'note') { p.d[k] = v; const s = $('[data-send]', p.el); if (s) s.disabled = !ready(p); }
  if (k === 'app') $$('[data-app]', p.el).forEach(r => { r.hidden = !r.dataset.app.includes(v.trim().toLowerCase()); });
}

function start(p) {
  clearTimeout(p.tm); $(':scope > .p-toast', p.el)?.classList.remove('open');
  Object.assign(p, { dev: ui.dev, plat: ui.dev, stack: [['setups']], style: null, sort: 'new', q: '', fav: new Set(ui.dev === 'ios' ? ['gate', 'sunday', 'zero'] : ['zero', 'cold', 'gate']), done: {}, setup: null, list: '', w: 'lavender', d: fresh(), sent: null, fixed: false, savedSeg: 1, profTab: 1, upTab: 0, menu: null, sheet: null, full: null, _over: null, returnFocus: null }, p.init(ui.dev === 'ios'));
  paint(p.el); draw(p);
}

// [section id, title, lead, [[caption, what to look at, starting state]]]
const BOARD = [
  ['browse', 'Browse and explore', 'Setups gets its own tab in the bottom bar, between Home and Search. It opens on your kind of phone, and one tap shows the other.', [
    ['Setups tab', 'Filter by phone or style, sort, save with the heart. Try the first chip.', () => ({ screen: 'setups' })],
    ['Explore', 'Browse by style, icons, colour or the apps used. Search covers all of it.', () => ({ screen: 'explore' })],
    ['A shelf', 'Everything with one icon pack. Setups for the other phone come last.', i => ({ screen: 'list', list: i ? 'Shortcuts icons' : 'Lawnicons', stack: [['setups'], ['explore']] })],
  ]],
  ['open', 'Open one and copy it', 'Every setup lists its parts and where to get them, then walks you through it.', [
    ['Setup page', 'Swipe between Home and Lock, tap a screen to see it full size.', i => ({ screen: 'setup', setup: i ? 'harvest' : 'under' })],
    ['Get the look', 'One step open at a time. Progress is kept, and the Setups tab offers to finish it.', i => ({ screen: 'get', setup: i ? 'harvest' : 'under', stack: [['setups'], ['setup', i ? 'harvest' : 'under']], done: { [i ? 'harvest' : 'under']: new Set([0, 1]) } })],
    ['From the other phone', 'It says what works for you and offers the wallpaper plus similar setups.', i => ({ screen: 'setup', setup: i ? 'zero' : 'jetty' })],
  ]],
  ['share', 'Share your own', 'Three steps, starting from screenshots. No links to paste, which the old form asked for.', [
    ['Create button', 'Setup joins Photo, Live and AI wallpaper.', () => ({ screen: 'setups', sheet: 'create' })],
    ['1. Screens', 'Tap a widget to blur names, messages or photos. The calendar is already blurred.', () => ({ screen: 'add1', d: filled() })],
    ['2. Parts', 'Prism fills in what it can see. You only answer what is missing.', () => ({ screen: 'add2', stack: [['setups'], ['add1']], d: filled() })],
    ['3. Name and style', 'Send turns on once it has a name and a style.', () => ({ screen: 'add3', stack: [['setups'], ['add1'], ['add2']], d: filled({ name: 'Evening Post', styles: ['Soft'] }) })],
    ['Your uploads', 'A rejected setup says what to change and opens at that step.', () => ({ screen: 'uploads', sent: filled({ name: 'Evening Post', styles: ['Soft'] }) })],
  ]],
  ['around', 'In the rest of Prism', 'Setups show up where people already look at wallpapers and creators.', [
    ['Wallpaper page', 'Shows the setups that use this wallpaper.', i => ({ screen: 'wall', w: i ? 'lavender' : 'leaves' })],
    ['Creator profile', 'A Setups tab next to Walls.', () => ({ screen: 'profile' })],
    ['Favourites', 'Saved setups sit beside saved wallpapers. Remove them all to see the empty state.', () => ({ screen: 'saved', stack: [['collections']] })],
    ['Loading', 'The shape of the page, while it loads.', () => ({ screen: 'loading' })],
  ]],
];

$('#board').innerHTML = BOARD.map(([id, t, lead, items]) => `<section id="${id}"><h2>${t}</h2><p class="lead">${lead}</p><div class="board">${items.map(([n, d]) => `<figure><div class="phone ds" role="group" aria-label="${n}"><div class="status" aria-hidden="true"><span></span><b><i></i></b></div><span class="cam"></span><div class="body" style="display:contents"></div><div class="p-toast" role="status"></div></div><figcaption class="cap2"><b>${n}</b><p>${d}</p><button type="button" data-reset aria-label="Start ${n} again">Start again</button></figcaption></figure>`).join('')}</div></section>`).join('');
const inits = BOARD.flatMap(s => s[3].map(i => i[2]));
$$('.phone').forEach((el, n) => { const p = { el, n, init: inits[n] }; phones.push(p); el.addEventListener('click', e => click(p, e)); el.addEventListener('input', e => input(p, e)); el.addEventListener('keydown', e => { if (e.key === 'Escape' && (p.sheet || p.menu || p.full)) DO.close(p); else if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('[role="button"]')) { e.preventDefault(); e.target.click(); } }); el.closest('figure').querySelector('[data-reset]').onclick = () => start(p); start(p); });

$('#theme').innerHTML = [['Light', 0], ['Dark', 1]].map(([l, d]) => `<optgroup label="${l}">${THEMES.filter(t => t[4] === d).map(t => `<option>${t[0]}</option>`).join('')}</optgroup>`).join('');
$('#theme').value = ui.theme;
$('#theme').onchange = e => { ui.theme = e.target.value; const t = THEMES.find(x => x[0] === ui.theme); document.documentElement.dataset.theme = t[4] ? 'dark' : 'light'; phones.forEach(p => paint(p.el)); };
$('#dev').onchange = e => { ui.dev = e.target.value; phones.forEach(start); };
const fit = () => { const w = document.documentElement.clientWidth; document.documentElement.style.setProperty('--z', w < 640 ? Math.min(0.92, (w - 34) / 392).toFixed(3) : 0.8); };
addEventListener('resize', fit); fit();
