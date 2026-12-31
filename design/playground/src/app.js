// The page around the system: before and after, the tweaks panel, theme preview and copy.
const $ = (q, e = document) => e.querySelector(q), $$ = (q, e = document) => [...e.querySelectorAll(q)];
const STORE = 'prism-ds-2', SIDES = { before: 'Before', after: 'After' };
const dflt = () => ({ picks: {}, mode: 'light', view: innerWidth > 900 ? 'both' : 'after', light: 'Frost White', dark: 'Material Dark' });
const themeOk = (v, dark) => typeof v === 'string' && (THEMES.some(t => t[0] === v && !!t[4] === dark) || (v.startsWith('wall:') && Object.hasOwn(WALL_THEMES, v.slice(5))));
let st = dflt();
try {
  const o = JSON.parse(localStorage.getItem(STORE)) || {};
  for (const id of Object.keys(TWEAK)) if (TWEAK[id].options.some(x => x[0] === o.picks?.[id])) st.picks[id] = o.picks[id];
  if (['light', 'dark'].includes(o.mode)) st.mode = o.mode;
  if (['both', 'before', 'after'].includes(o.view)) st.view = o.view;
  for (const m of ['light', 'dark']) if (themeOk(o[m], m === 'dark')) st[m] = o[m];
} catch { /* no storage: start fresh */ }

// ---------- apply
const isDark = () => st.mode === 'dark';
const theme = () => { const v = st[st.mode]; return v.startsWith('wall:') ? wallTheme(v.slice(5), isDark()) : THEMES.find(t => t[0] === v); };
const themeName = () => { const v = st[st.mode]; return v.startsWith('wall:') ? `Wallpaper colours, ${WALL_THEMES[v.slice(5)][0]}` : v; };
const look = side => side === 'before' ? BASE : settings(st.picks);
function paint(el) {
  const s = look(el.dataset.side);
  el.removeAttribute('style'); // clears variables of the last paint
  for (const [k, v] of Object.entries(cssVars(s, isDark(), theme()))) el.style.setProperty(k, v);
  for (const k of VARIANTS) el.dataset[k] = s[k];
  el.dataset.mode = st.mode; el.dataset.heart = s.heart; el.dataset.morph = s.morph;
}
function apply() {
  styles(); $$('.ds').forEach(paint); syncPanel();
  const n = changed(st.picks).length;
  $('#state').textContent = `Material You Expressive${n ? `, ${n} tweak${n > 1 ? 's' : ''}` : ''}`; $('#on').textContent = `on ${themeName()}`;
  $('#reset').disabled = !n; document.body.dataset.show = st.view;
  try { localStorage.setItem(STORE, JSON.stringify(st)); } catch { /* fine */ }
}

// ---------- panel
function buildPanel() {
  $('#groups').innerHTML = TWEAKS.map(([g, items]) => `<section><h2>${g}</h2>${items.map(([id, label, opts]) => `<div class="ctl" data-k="${id}"><span class="cl"><span id="l-${id}">${label}</span><button class="rs" data-rs="${id}" title="Back to the start" aria-label="Reset ${label.toLowerCase()}" hidden></button></span><div class="opts" role="group" aria-labelledby="l-${id}">${opts.map(o => `<button data-opt="${id}" data-v="${o[0]}">${o[1]}</button>`).join('')}</div></div>`).join('')}</section>`).join('');
}
function swatches() {
  const dark = isDark(), pick = st[st.mode];
  const app = THEMES.filter(t => !!t[4] === dark).map(t => { const c = scheme(BASE, dark, t); return `<button class="sw" data-theme="${t[0]}" aria-pressed="${pick === t[0]}"><i style="background:linear-gradient(135deg, ${c.bg} 50%, ${c.accent} 50%)"></i><span>${t[0]}</span></button>`; }).join('');
  const wall = Object.entries(WALL_THEMES).map(([id, w]) => { const c = wallTheme(id, dark).roles; return `<button class="sw" data-theme="wall:${id}" aria-pressed="${pick === 'wall:' + id}"><i class="w-${id}"><b style="background:${c.accent}"></b><b style="background:${c.tonal}"></b><b style="background:${c.high}"></b></i><span>${w[0]}</span></button>`; }).join('');
  $('#themes').innerHTML = `<h3>From the wallpaper</h3><div class="sws">${wall}</div><h3>App themes, ${st.mode}</h3><div class="sws">${app}</div>`;
}
function syncPanel() {
  for (const el of $$('#groups .ctl')) {
    const id = el.dataset.k, v = option(id, st.picks)[0];
    $('.rs', el).hidden = v === TWEAK[id].start;
    $$('[data-opt]', el).forEach(o => o.setAttribute('aria-pressed', o.dataset.v === v));
  }
  $$('[data-m]').forEach(b => b.setAttribute('aria-pressed', b.dataset.m === st.mode));
  $$('[data-show]:not(body)').forEach(b => b.setAttribute('aria-pressed', b.dataset.show === st.view));
  $$('[data-theme]:not(:root)').forEach(b => b.setAttribute('aria-pressed', b.dataset.theme === st[st.mode]));
}

// ---------- views
const fill = (el, id, arg) => { el.dataset.screen = id; el.innerHTML = `<div class="status" aria-hidden="true"><span>9:41</span><b><i></i></b></div>${SCREENS[id][1](arg)}<div class="p-toast" role="status"></div>`; };
const pair = (html, cls = '') => Object.entries(SIDES).map(([side, name]) => `<div class="side" data-is="${side}"><span class="tag">${name}</span><div class="ds ${cls}" data-side="${side}" role="group" aria-label="${name}">${html(side)}</div></div>`).join('');
function build() {
  $('#screens').innerHTML = Object.entries(SCREENS).map(([id, [n]]) => `<figure data-start="${id}"><figcaption>${n}</figcaption><div class="pair">${pair(() => '', 'phone')}</div></figure>`).join('');
  $$('#screens figure').forEach(f => $$('.phone', f).forEach(p => fill(p, f.dataset.start)));
  $('#gallery').innerHTML = GALLERY.map(([g, items]) => `<h2 class="vh">${g}</h2>${items.map(([n, d, today, html]) => `<article><header><h3>${n}</h3><p>${d}${today ? ` <span class="was">Replaces ${today[0]} ${today[1]}</span>` : ''}</p></header><div class="pair">${pair(side => side === 'after' ? html.replace(/gf(\d)/g, 'ga$1').replace(/glint-/g, 'glint-a') : html, 'stage')}</div></article>`).join('')}`).join('');
}
const SAMPLE = { display: 'The whole gallery, unlocked', screenTitle: 'Past picks', sheetTitle: 'What should it look like?', sectionTitle: 'More like this', cardTitle: 'Weekly challenge', rowTitle: 'Save viewing history', button: 'Set wallpaper', eyebrow: 'Your balance', numeral: '1,240', tabLabel: 'Library' };
function styles() {
  const b = BASE, a = look('after'), c = scheme(a, isDark(), theme()), full = v => v >= PILL ? 'Full' : v;
  const rows = [['Corners: buttons', 'rBtn', full], ['Corners: chips', 'rChip', full], ['Corners: fields', 'rField', full], ['Corners: cards', 'rCard'], ['Corners: wallpapers', 'rTile'], ['Corners: sheets', 'rSheet'], ['Corners: toasts', 'rToast', full], ['Page margin', 'page'], ['Gap between walls', 'gap'], ['Gap inside a group', 'stack'], ['Gap between groups', 'section'], ['Card padding', 'cardPad'], ['Row height', 'rowH'], ['Button height', 'btnH'], ['Small button height', 'btnSm'], ['Icon size', 'iconSize'], ['Icon weight', 'iconWeight']];
  const checks = [['Text on page', c.ink, c.bg], ['Second text on card', c.ink2, c.card], ['Main button label', c.onCta, c.cta], ['Selected item label', c.onSel, c.sel], ['Accent as text', c.accentText, c.card], ['Danger on page', c.danger, c.bg]];
  const sp = springCurve(a.response, a.damping), ball = (n, ms, ease) => `<div><b>${n}</b><div class="track"><i class="ball" style="--mt:${ms}ms;--me:${ease};background:${c.accent}"></i></div></div>`;
  $('#styles').innerHTML = `
    <h2 class="vh">Text styles</h2><div class="pair">${pair(side => Object.entries(ROLES).map(([k, [n]]) => { const s = look(side), g = p => s[`t.${k}.${p}`]; return `<div class="trow"><div class="tm"><b>${n}</b><span>${g('font') === 'display' ? s.displayFont : s.textFont}, ${g('size')} / ${g('weight')}</span></div><div class="t-${k}">${SAMPLE[k] || 'Only you can see the folders you make.'}</div></div>`; }).join(''), 'types')}</div>
    <h2 class="vh">Sizes and corners</h2><div class="tbl"><table><thead><tr><th scope="col">Setting</th><th scope="col">Before</th><th scope="col">After</th></tr></thead><tbody>${rows.map(([n, k, f = v => v]) => `<tr class="${b[k] === a[k] ? 'same' : ''}"><th scope="row">${n}</th><td>${f(b[k])}</td><td>${f(a[k])}</td></tr>`).join('')}</tbody></table></div>
    <h2 class="vh">Motion</h2><div class="motion"><button class="ui-btn" id="play">Play</button>${ball('Before', DUR.base, 'cubic-bezier(.23,1,.32,1)')}${ball('After', sp.ms, sp.css)}</div>
    <h2 class="vh">Contrast on ${themeName()}</h2><div class="tbl"><table><tbody>${checks.map(([n, fg, bg]) => { const r = contrast(fg, bg); return `<tr><th scope="row">${n}</th><td><span class="chk" style="background:${bg};color:${fg}">Aa</span> ${r.toFixed(1)}</td><td class="${r >= 4.5 ? 'ok' : 'low'}">${r >= 4.5 ? 'Good' : 'Low, needs 4.5'}</td></tr>`; }).join('')}</tbody></table></div>`;
}
const VIEWS = { screens: 'screens', components: 'gallery', styles: 'styles' };
function openView(v) {
  if (!VIEWS[v]) v = 'screens';
  $$('[data-view]').forEach(b => { b.setAttribute('aria-selected', b.dataset.view === v); b.tabIndex = b.dataset.view === v ? 0 : -1; });
  for (const [k, id] of Object.entries(VIEWS)) $('#' + id).hidden = k !== v;
}

// ---------- copy
let tm; const say = t => { const e = $('#msg'); e.textContent = t; e.classList.add('open'); clearTimeout(tm); tm = setTimeout(() => e.classList.remove('open'), 3200); };
async function copy() {
  const t = copyText(st.picks); $('#out').value = t;
  let ok = false; try { await navigator.clipboard.writeText(t); ok = true; } catch { /* the box is the fallback */ }
  $('#dlgnote').textContent = ok ? 'Copied. Paste it in the chat to have it built into the app.' : 'Your browser blocked the copy. The text is selected: copy it with your keyboard or a long press.';
  if (!$('#dlg').open) $('#dlg').showModal(); else say(ok ? 'Copied' : 'Select the text and copy it');
  if (!ok) $('#out').select();
}
function tweaking(on) { document.body.classList.toggle('tweaking', on); $('#tweaks').textContent = on ? 'Done' : 'Tweaks'; $('#tweaks').setAttribute('aria-expanded', on); }

// ---------- the demo inside a phone or a component box
const TAPS = 'button, [role="button"], [data-close]';
function demo(t, own) {
  const d = t.dataset, ph = t.closest('.phone'), over = ph && $('.over', ph);
  if (t.matches('[data-close]')) { if (own) t.classList.remove('open'); return; }
  if ('closeBtn' in d) t.closest('.over')?.classList.remove('open');
  if ('open' in d) over?.classList.add('open');
  if (d.toast && ph) { const x = $(':scope > .p-toast', ph); x.innerHTML = ic('check_circle', 'solid s18') + d.toast; x.classList.add('open'); clearTimeout(x._t); x._t = setTimeout(() => x.classList.remove('open'), 2200); }
  if ('toggle' in d) return t.setAttribute('aria-pressed', t.getAttribute('aria-pressed') !== 'true');
  if ('follow' in d) { t.textContent = t.textContent === 'Follow' ? 'Following' : 'Follow'; return; }
  if (t.matches('.p-sw')) return t.setAttribute('aria-checked', t.getAttribute('aria-checked') !== 'true');
  if (t.matches('.p-chip[aria-pressed]')) { if (t.closest('[data-single]')) $$('.p-chip', t.parentNode).forEach(x => x.setAttribute('aria-pressed', x === t)); else t.setAttribute('aria-pressed', t.getAttribute('aria-pressed') !== 'true'); return; }
  if (t.matches('.plan')) return $$('.plan', t.parentNode).forEach(x => x.setAttribute('aria-pressed', x === t));
  if (t.closest('[data-pick]')) return $$('.p-wall', t.closest('[data-pick]')).forEach(x => x.classList.toggle('picked', x === t));
  if (d.go && ph) { if (d.go === 'create' && ph.dataset.screen === 'create') return over.classList.add('open'); return fill(ph, d.go, d.w); }
  if (t.matches('[role="tab"]')) { const all = $$('[role="tab"]', t.parentNode); all.forEach(x => x.setAttribute('aria-selected', x === t)); t.parentNode.style.setProperty('--i', all.indexOf(t)); }
}
// Both sides hold the same markup, so the same place in the list is the same control.
const other = ds => $$('.ds', ds.closest('.pair')).find(x => x !== ds);
const twin = (el, ds, q) => $$(q, other(ds))[$$(q, ds).indexOf(el)];

// ---------- events
document.addEventListener('click', e => {
  const t = e.target.closest(TAPS); if (!t) return;
  const d = t.dataset, ds = t.closest('.ds');
  if (ds) { const b = twin(t, ds, TAPS); demo(t, e.target === t); if (b) demo(b, e.target === t); return; }
  if (d.opt) { st.picks[d.opt] = d.v; return apply(); }
  if (d.rs) { delete st.picks[d.rs]; apply(); return $(`[data-opt="${d.rs}"][aria-pressed="true"]`).focus(); }
  if (d.view) { history.replaceState(null, '', '#' + d.view); return openView(d.view); }
  if (d.m) { st.mode = d.m; swatches(); return apply(); }
  if (d.show) { st.view = d.show; return apply(); }
  if (d.theme) { if (d.theme.startsWith('wall:')) st.light = st.dark = d.theme; else st[st.mode] = d.theme; return apply(); }
  switch (t.id) {
    case 'copy': case 'copy2': case 'again': return copy();
    case 'reset': st.picks = {}; return apply();
    case 'done': return $('#dlg').close();
    case 'tweaks': return tweaking(!document.body.classList.contains('tweaking'));
    case 'play': return $$('.ball').forEach(b => b.classList.toggle('go'));
  }
});
document.addEventListener('keydown', e => {
  if ((e.key === 'Enter' || e.key === ' ') && e.target.matches('[role="button"]')) { e.preventDefault(); e.target.click(); }
  if (e.key === 'Escape' && document.body.classList.contains('tweaking') && !$('#dlg').open) { tweaking(false); $('#tweaks').focus(); }
  if (/^Arrow(Left|Right)$|^Home$|^End$/.test(e.key) && e.target.matches('[role="tab"]')) {
    const all = $$('[role="tab"]', e.target.closest('[role="tablist"]')), i = all.indexOf(e.target);
    const next = e.key === 'Home' ? 0 : e.key === 'End' ? all.length - 1 : (i + (e.key === 'ArrowRight' ? 1 : -1) + all.length) % all.length;
    e.preventDefault(); all[next].focus(); all[next].click();
  }
});
document.addEventListener('input', e => {
  const t = e.target, ds = t.closest('.ds'); if (!ds) return;
  const b = twin(t, ds, 'input, textarea'); if (b) b.value = t.value;
  for (const x of [t, b]) if (x?.matches('.p-range')) x.style.setProperty('--v', x.value + '%');
});
// The two phones scroll together. Only the one under the pointer or with the focus leads.
document.addEventListener('scroll', e => {
  const v = e.target; if (!v.matches?.('.view') || !v.closest('.phone').matches(':hover, :focus-within')) return;
  const o = $('.view', other(v.closest('.ds'))), max = x => x.scrollHeight - x.clientHeight;
  if (o && !o.closest('.phone').matches(':hover')) o.scrollTop = max(v) > 0 ? v.scrollTop / max(v) * max(o) : 0;
}, true);
addEventListener('hashchange', () => openView(location.hash.slice(1)));

const css = document.createElement('style'); css.textContent = Object.keys(ROLES).map(r => `.t-${r}{font:var(--${r}-w) var(--${r}-s)/var(--${r}-l) var(--${r}-f);letter-spacing:var(--${r}-k);text-wrap:pretty}`).join('') + '.t-eyebrow{text-transform:var(--caps)}'; document.head.append(css);
buildPanel(); swatches(); build(); apply(); openView(location.hash.slice(1));
