// The Setups screens. Each takes the phone's own state `p` and returns markup made of the .p-* parts from 1099.
const COLOURS = { Purple: ['#7A5AE0', ['lavender', 'feather']], Pink: ['#F29BC4', ['roses', 'pinkfade', 'paint']], Blue: ['#2F6BE8', ['arc', 'dusk', 'lake', 'neon']], Green: ['#2F7A45', ['leaves']], Orange: ['#F08A24', ['orange']], White: ['#F4F4F4', ['torii']], Black: ['#17171B', ['moon', 'peaks', 'feather']] };
const SAVED = { harvest: 412, gate: 958, beacon: 233, sunday: 671, jetty: 540, wet: 120, fade: 388, zero: 1204, under: 610, last: 877, arc: 305, cold: 742, marmalade: 164, violet: 291 };
const STORE = { ios: 'App Store', and: 'Google Play' };
const mine = p => p.dev === 'ios'
  ? { id: 'mine', by: 'Alex Rivera', plat: 'ios', wall: 'dusk', icons: 'clear', wb: 'rgba(20,26,66,.55)', wf: '#FFFFFF', lock: 'serif', pic: 'sunset', grid: ['cal42', 'photo22', 'todo22', 'mail', 'maps', 'music', 'notes', 'books', 'camera', 'pay', 'set'], dock: ['phone', 'chat', 'web', 'photos'] }
  : { id: 'mine', by: 'Alex Rivera', plat: 'and', wall: 'sunset', icons: 'you', pal: ['#FFDADA', '#733337'], wb: '#FFDADA', wf: '#5B2427', lock: 'round', pic: 'pinkfade', grid: ['cal42', 'photo22', 'todo22', 'mail', 'maps', 'music', 'notes'], dock: ['phone', 'chat', 'web', 'camera'], launcher: 'Lawnchair' };
const baseDraft = (p, d = p.d) => d.base ? byId(d.base) : mine(p);
const draft = (p, d = p.d) => {
  const b = baseDraft(p, d), k = d.icons;
  return { ...b, icons: k, name: d.name || 'Your setup', ...(k === 'soft' ? { pal: b.pal || ['#FFFFFF'], fg: b.fg || '#3A3F7A' } : k === 'tint' ? { tint: b.tint || '#FFC9A8' } : k === 'you' ? { pal: b.pal || ['#FFDADA', '#733337'] } : {}) };
};

const bar = on => `<nav class="p-nav" aria-label="Main"><div class="bar" role="tablist">${[['home', 'Home', 'home'], ['widgets', 'Setups', 'setups'], ['search', 'Search', 'search'], ['redeem', 'Rewards', 'rewards'], ['grid_view', 'Collections', 'collections']].map(([i, l, g]) => `<button role="tab" aria-selected="${on === g}" data-tab="${g}" aria-label="${l}"><span class="i">${ic(i)}</span><span>${l}</span></button>`).join('')}</div><button class="p-fab" aria-label="Create" data-do="open:create">${ic('add')}</button></nav>`;
const act = body => `<div class="act">${body}</div>`;
const sheet = (title, body) => `<div class="over open" data-close><div class="p-sheet" role="dialog" aria-label="${title}"><div class="grab"></div><div class="shead">${ib('close', 'Close', 'data-do="close"')}<span class="t-cardTitle">${title}</span><span></span></div>${body}</div></div>`;
const menu = (items, on, key, style) => `<div class="scrim" data-do="close"></div><div class="p-menu pm t-rowTitle" role="menu" style="${style || ''}">${items.map(([v, l]) => `<button role="menuitemradio" aria-checked="${v === on}" data-do="set:${key}:${v}">${l}${v === on ? ic('check', 's20') : ''}</button>`).join('')}</div>`;

const heart = (p, s) => `<button class="hrt" aria-label="Add ${s.name} to favourites" aria-pressed="${p.fav.has(s.id)}" data-do="fav:${s.id}">${ic('favorite')}</button>`;
const tile = (p, s, o = {}) => `<div class="st"><div class="hit"><button style="display:block;width:100%;border-radius:var(--r-tile)" data-do="setup:${s.id}" aria-label="${s.name} by ${s.by}, ${PLAT[s.plat]}">${shot(s)}</button></div>${o.cap === false ? '' : `<div class="cap"><span class="grow"><span class="t-rowTitle ell" style="display:block">${s.name}</span><span class="t-caption muted ell" style="display:block">${o.sub || (p.plat === 'all' ? PLAT[s.plat] : iconText(s))}</span></span>${o.heart === false ? '' : heart(p, s)}</div>`}</div>`;
const grid = (p, list) => `<div class="p-grid sets">${list.map(s => tile(p, s)).join('')}</div>`;
const rail = (p, list, w = 128) => `<div class="rail" style="--w:${w}px">${list.map(s => tile(p, s, { heart: false, sub: s.by })).join('')}</div>`;
const none = (t, b, btn) => `<div class="center" style="padding-top:56px">${glint(120)}<h2 class="t-sectionTitle" style="margin-top:8px">${t}</h2><p class="t-body muted" style="margin-bottom:12px">${b}</p>${btn}</div>`;

const matches = (s, q) => [s.name, s.by, s.launcher, iconText(s), WALLS[s.wall], ...s.styles, ...s.widgets.map(w => w[0]), ...Object.keys(COLOURS).filter(c => COLOURS[c][1].includes(s.wall))].join(' ').toLowerCase().includes(q.trim().toLowerCase());
const onPhone = p => SETUPS.filter(s => p.plat === 'all' || s.plat === p.plat);
const visible = p => {
  const list = onPhone(p).filter(s => !p.style || s.styles.includes(p.style));
  return p.sort === 'saved' ? list.sort((a, b) => SAVED[b.id] - SAVED[a.id]) : p.sort === 'steps' ? list.sort((a, b) => steps(a, a.plat).length - steps(b, b.plat).length) : list;
};

// What a person does to copy a setup on their phone: [title, how, button, toast, extra]
function steps(s, dev) {
  const store = STORE[dev], out = dev === 'ios'
    ? [['Save the wallpaper', `${WALLS[s.wall]}, full size.`, 'Save to Photos', 'Saved to Photos'], ['Set it on your iPhone', 'In Photos, open the wallpaper, tap Share, then Use as Wallpaper.']]
    : [['Set the wallpaper', `${WALLS[s.wall]}, on Home and Lock Screen.`, 'Set wallpaper', 'Wallpaper set']];
  if (s.plat !== dev) return out;
  if (s.launcher) out.push([`Install ${s.launcher}`, 'Then choose it as your home app.', `Open ${store}`, `Opens ${store}`]);
  const hold = 'Touch and hold an empty spot, tap Edit, then Customize.';
  if (s.icons === 'tint') out.push(['Tint your icons', `${hold} Choose Tinted and use this colour.`, 'Copy colour', 'Colour copied', `<span class="swat t-body"><i style="--c:${s.tint}"></i>${s.tint}</span>`]);
  else if (s.icons === 'clear' || s.icons === 'dark') out.push([`Switch to ${s.icons} icons`, `${hold} Choose ${ICONSETS[s.icons].name}.`]);
  else if (s.icons === 'soft') out.push(['Swap the icons', 'In Shortcuts, make one shortcut for each app and add it to your Home Screen with a picture.', 'Open Shortcuts', 'Opens Shortcuts']);
  else if (s.icons !== 'none') out.push([`Apply ${ICONSETS[s.icons].name}`, `Install the icon pack, then choose it in ${s.launcher}.`, `Open ${store}`, `Opens ${store}`]);
  for (const [w, where] of s.widgets) out.push(/^Built/.test(where) ? [`Add the ${w} widget`, dev === 'ios' ? `Touch and hold, tap Edit, then Add Widget. Search for ${w}.` : `Touch and hold, tap Widgets, then ${w}.`] : [`Add the ${w} widget`, 'Install the app, make the widget, then place it.', `Open ${store}`, `Opens ${store}`]);
  return out;
}

const PAGES = {
  setups: p => {
    const list = visible(p), plain = !p.style, pick = byId(p.plat === 'and' ? 'under' : 'harvest'), going = Object.keys(p.done).find(id => p.done[id].size && p.done[id].size < steps(byId(id), p.dev).length);
    return `<div class="view">${head('Setups', { end: ib('explore', 'Explore setups', 'data-do="push:explore"') + ib('swap_vert', 'Sort', `aria-haspopup="menu" aria-expanded="${p.menu === 'sort'}" data-do="menu:sort"`) })}<div class="pad p-stack" style="gap:16px">
      <div class="p-chips"><button class="p-chip" aria-pressed="false" aria-haspopup="menu" aria-expanded="${p.menu === 'plat'}" data-do="menu:plat">${ic('smartphone')}${PLAT[p.plat]}${ic('expand_more')}</button>${STYLES.map(t => `<button class="p-chip" aria-pressed="${p.style === t}" data-do="style:${t}">${t}</button>`).join('')}</div>
      ${plain && going ? `<div class="p-group"><button class="p-row" data-do="get:${going}"><span class="thumb w-${byId(going).wall}"></span><span class="grow"><span class="t-rowTitle" style="display:block">Finish ${byId(going).name}</span><span class="t-caption muted">${p.done[going].size} of ${steps(byId(going), p.dev).length} steps done</span></span>${ic('chevron_right')}</button></div>` : ''}
      ${plain ? `<button class="hero" data-do="setup:${pick.id}"><span class="bg w-${pick.wall}"></span><span class="tx"><span class="t-caption">Setup of the week</span><span class="t-sheetTitle">${pick.name}</span><span class="t-caption">${pick.by}</span></span>${shot(pick, 'lock', { c: 'a' })}${shot(pick, 'home', { c: 'b' })}</button>` : ''}
      ${list.length ? grid(p, plain ? list.filter(s => s !== pick) : list) : none('No setups like that yet', `Nobody has shared a ${p.style.toLowerCase()} setup for ${PLAT[p.plat]}.`, `<button class="p-btn second" data-do="set:plat:all">Show all phones</button>`)}
      </div></div>${bar('setups')}${p.menu === 'sort' ? menu([['new', 'Newest'], ['saved', 'Most saved'], ['steps', 'Fewest steps']], p.sort, 'sort') : p.menu === 'plat' ? menu([['ios', 'iPhone'], ['and', 'Android'], ['all', 'All phones']], p.plat, 'plat', 'inset:156px auto auto 16px;transform-origin:0 0') : ''}`;
  },
  explore: p => `<div class="view push">${head('Explore', { back: 1 })}<div class="pad p-stack" style="gap:20px"><label class="p-in search">${ic('search')}<input data-in="q" value="${esc(p.q)}" placeholder="Style, app, icon pack or creator" aria-label="Search setups"></label><div data-results>${results(p)}</div></div></div>`,
  list: p => { const l = onPhone(p).filter(s => matches(s, p.list)), other = SETUPS.filter(s => matches(s, p.list) && !l.includes(s)); return `<div class="view push">${head(p.list, { back: 1 })}<div class="pad p-stack">${l.length ? grid(p, l) : `<p class="t-body muted">Nothing for ${PLAT[p.plat]} yet.</p>`}${other.length ? sec(`On ${PLAT[p.plat === 'ios' ? 'and' : 'ios']}`, rail(p, other)) : ''}</div></div>`; },
  setup: p => {
    const s = byId(p.setup), own = s.plat === p.dev, like = SETUPS.filter(x => x !== s && x.plat === p.dev && x.styles.some(t => s.styles.includes(t))), more = SETUPS.filter(x => x !== s && x.plat === p.dev);
    const ends = where => /^Built/.test(where) ? '' : ic('open_in_new');
    return `<div class="view" style="padding:0 0 130px"><div class="stage"><span class="bg w-${s.wall}"></span><div class="top">${ib('arrow_back', 'Back', 'data-do="back"', 'img')}<span class="grow"></span>${ib('ios_share', 'Share', 'data-toast="Link copied"', 'img')}</div>
      <div class="pager" data-pager><button data-do="full:home" aria-label="Open the Home Screen full size">${shot(s)}</button><button data-do="full:lock" aria-label="Open the Lock Screen full size">${shot(s, 'lock')}</button></div>
      <div class="which"><button aria-pressed="true" data-page="0">Home</button><button aria-pressed="false" data-page="1">Lock</button></div></div>
      <div class="pad p-stack" style="padding-top:20px;gap:28px"><div class="p-sec"><h1 class="t-screenTitle">${s.name}</h1><p class="t-body muted">${s.note}</p><div class="row" style="gap:12px">${av('', s.av, 40)}<span class="grow"><span class="t-rowTitle" style="display:block">${s.by}</span><span class="t-caption muted">Made on ${s.plat === 'ios' ? 'iPhone' : 'Android'}, ${SAVED[s.id].toLocaleString('en')} saves</span></span><button class="p-btn second sm" data-follow>Follow</button></div></div>
      ${own ? '' : `<div class="p-card note">${ic('info')}<span><span class="t-rowTitle" style="display:block">Made for ${PLAT[s.plat]}</span><span class="t-caption muted">On your ${p.dev === 'ios' ? 'iPhone' : 'Android phone'} you can use the wallpaper. The rest of this setup needs ${s.plat === 'ios' ? 'an iPhone' : 'an Android phone'}.</span></span></div>`}
      ${sec("What's in it", `<div class="p-group">
        <button class="p-row" data-do="wall:${s.wall}"><span class="thumb w-${s.wall}"></span><span class="grow"><span class="t-rowTitle" style="display:block">${WALLS[s.wall]}</span><span class="t-caption muted">Wallpaper on Prism</span></span>${ic('chevron_right')}</button>
        <button class="p-row" data-do="list:${iconText(s)}"><span class="lead-ic i-bg-${s.icons}" aria-hidden="true">${s.icons === 'none' ? ic('edit_note') : appIcon('mail', { ...s, plat: 'and' })}</span><span class="grow"><span class="t-rowTitle" style="display:block">${s.icons === 'none' ? 'App names, no icons' : iconText(s)}</span><span class="t-caption muted">${ICONSETS[s.icons].where}</span></span>${ic('chevron_right')}</button>
        ${s.launcher ? row('home', s.launcher, { sub: 'Launcher on Google Play', end: ic('open_in_new'), attr: own ? 'data-toast="Opens Google Play"' : `data-toast="Only on ${PLAT[s.plat]}"` }) : ''}
        ${s.widgets.map(([w, where]) => row('widgets', `${w} widget`, { sub: where, end: ends(where), attr: !own ? `data-toast="Only on ${PLAT[s.plat]}"` : /^Built/.test(where) ? 'data-toast="Already on your phone"' : `data-toast="Opens ${where}"` })).join('')}</div>`)}
      ${sec(own ? 'More like this' : `Like this, for ${PLAT[p.dev]}`, rail(p, like.length ? like : more))}</div></div>
      ${act(`<button class="p-ib solid" aria-label="Add to favourites" aria-pressed="${p.fav.has(s.id)}" data-do="fav:${s.id}">${ic('favorite', 'heart')}</button><button class="p-btn grow" data-do="get:${s.id}">${own ? 'Get this setup' : 'Use the wallpaper'}</button>`)}
      <div class="full ${p.full ? 'open' : ''}" ${p.full ? `role="dialog" aria-modal="true" aria-label="${esc(s.name)}, ${p.full === 'lock' ? 'Lock Screen' : 'Home Screen'}"` : ''}>${p.full ? shot(s, p.full) + ib('close', 'Close', 'data-do="close"', 'img') : ''}</div>`;
  },
  get: p => {
    const s = byId(p.setup), st = steps(s, p.dev), done = p.done[s.id] || new Set(), next = st.findIndex((_, i) => !done.has(i)), all = next < 0;
    return `<div class="view push" style="padding-bottom:48px">${head('Get the look', { back: 1 })}<div class="pad p-stack" style="gap:24px"><div class="finish"><span>${shot(s)}</span><div class="p-sec"><h2 class="t-sectionTitle">${s.name}</h2><p class="t-body muted">${all ? 'All done.' : `${done.size} of ${st.length} ${st.length === 1 ? 'step' : 'steps'} done. You can leave and come back.`}</p><div class="p-prog" role="progressbar" aria-label="Setup progress" aria-valuemin="0" aria-valuemax="${st.length}" aria-valuenow="${done.size}" style="--v:${Math.round(done.size / st.length * 100)}%"><i></i></div></div></div>
      <div class="steps">${st.map(([t, how, btn, toast, extra], i) => `<div class="step ${done.has(i) ? 'done' : ''}"><button class="tick" aria-label="${t}, done" aria-pressed="${done.has(i)}" data-do="tick:${i}">${ic(done.has(i) ? 'check_circle' : 'radio_button_unchecked')}</button><span class="t-rowTitle">${t}</span>${i === next ? `<div class="more"><p class="t-body muted">${how}</p>${extra || ''}${btn ? `<button class="p-btn sm" data-do="tick:${i}" data-toast="${toast}">${btn}</button>` : `<button class="p-btn second sm" data-do="tick:${i}">Done</button>`}</div>` : ''}</div>`).join('')}</div>
      ${all ? `<div class="center" style="padding-top:8px">${glint(104)}<h2 class="t-sectionTitle">That's the look</h2><p class="t-body muted">Changed something? Show people your version.</p><button class="p-btn" data-do="push:add1">Share your setup</button></div>` : ''}</div></div>`;
  },
  add1: p => {
    const s = draft(p), d = p.d;
    return `<div class="view push" style="padding-bottom:130px">${head('Share your setup', { back: 1 })}${bars(1)}<div class="pad p-stack" style="gap:20px;padding-top:20px"><div class="p-sec" style="gap:4px"><h2 class="t-sectionTitle">Add your screens</h2><p class="t-body muted">${d.home ? 'Tap a widget to blur it before anyone sees it.' : `Take a screenshot of your Home Screen first. ${p.dev === 'ios' ? 'Press the side button and volume up.' : 'Press power and volume down.'}`}</p></div>
      <div class="slots">${['home', 'lock'].map(k => { const l = k === 'home' ? 'Home Screen' : 'Lock Screen'; return `<div class="slot">${d[k] ? shot(s, k, { edit: k === 'home', hidden: d.hidden }) : `<button class="add" data-do="pick:${k}">${ic('add_photo_alternate')}<span class="t-rowTitle">${l}</span><span class="t-caption muted">${k === 'home' ? 'Choose a screenshot' : 'Optional'}</span></button>`}<div class="cap">${d[k] ? `<span class="t-rowTitle">${l}</span><button class="p-ib" aria-label="Remove the ${l}" data-do="unpick:${k}">${ic('delete')}</button>` : ''}</div></div>`; }).join('')}</div>
      <p class="t-caption muted">Screenshots are not posted until you send them at the end.</p></div></div>${act(`<button class="p-btn wide" ${d.home ? '' : 'disabled'} data-do="push:add2">Next</button>`)}`;
  },
  add2: p => {
    const s = baseDraft(p), d = p.d, packs = Object.entries(ICONSETS).filter(([k, v]) => v.plat === p.dev && k !== 'none' && k !== 'def');
    return `<div class="view push" style="padding-bottom:130px">${head('Share your setup', { back: 1 })}${bars(2)}<div class="pad p-stack" style="gap:28px;padding-top:20px"><div class="p-sec" style="gap:4px"><h2 class="t-sectionTitle">What's in it?</h2><p class="t-body muted">Prism filled in what it could see. Fix anything that is wrong.</p></div>
      <div class="p-group"><button class="p-row" data-do="open:wallsrc"><span class="thumb w-${s.wall}"></span><span class="grow"><span class="t-rowTitle" style="display:block">${d.own ? 'My own wallpaper' : WALLS[s.wall]}</span><span class="t-caption muted">${d.own ? 'Shared with your setup' : 'Found on Prism'}</span></span>${ic('chevron_right')}</button>
      ${s.launcher ? row('home', d.launcher || s.launcher, { sub: 'Launcher', attr: 'data-do="open:launcher"' }) : ''}
      ${d.widgets.map(([w, app], i) => row('widgets', `${w} widget`, { sub: app || 'Which app is it from?', end: app ? ic('chevron_right') : `<span class="p-tag warn">${ic('edit')}Add app</span>`, attr: `data-do="open:widget${i}"` })).join('')}</div>
      <div class="p-sec"><h2 class="t-cardTitle">Icons</h2><div class="packs">${packs.map(([k, v]) => `<button class="pack" aria-pressed="${d.icons === k}" data-do="icons:${k}">${iconRow(k)}<span class="t-rowTitle">${v.name}</span></button>`).join('')}</div></div></div></div>${act('<button class="p-btn wide" data-do="push:add3">Next</button>')}`;
  },
  add3: p => `<div class="view push" style="padding-bottom:130px">${head('Share your setup', { back: 1 })}${bars(3)}<div class="pad p-stack" style="gap:24px;padding-top:20px"><div class="finish"><span>${shot(draft(p), 'home', { hidden: p.d.hidden })}</span><div class="p-sec" style="gap:4px"><h2 class="t-sectionTitle">Name it</h2><p class="t-body muted">People find setups by name, style and the apps you used.</p></div></div>
    <div class="p-field"><label class="t-caption muted" for="nm-${p.n}" style="padding-inline-start:4px">Name</label><div class="p-in"><input id="nm-${p.n}" data-in="name" maxlength="30" value="${esc(p.d.name)}" placeholder="Evening Post"></div></div>
    <div class="p-field"><label class="t-caption muted" for="nt-${p.n}" style="padding-inline-start:4px">Tip for people who copy it (optional)</label><div class="p-in area"><textarea id="nt-${p.n}" data-in="note" rows="2" maxlength="140" placeholder="Keep page two empty">${esc(p.d.note)}</textarea></div></div>
    <div class="p-sec"><span class="t-rowTitle">Style, up to two</span><div class="p-chips wrap">${STYLES.map(t => `<button class="p-chip" aria-pressed="${p.d.styles.includes(t)}" data-do="tag:${t}">${t}</button>`).join('')}</div></div>
    <p class="t-caption muted">A person checks every setup. You get a message in Prism with the decision.</p></div></div>${act(`<button class="p-btn wide" data-send ${ready(p) ? '' : 'disabled'} data-do="send">Send for review</button>`)}`,
  uploads: p => {
    const rev = p.sent;
    const body = p.upTab === 1
      ? none('No wallpapers in review', 'Your wallpaper uploads appear here as usual.', '')
      : (!rev && p.fixed
        ? none('No setups in review', 'Share a setup to track its review here.', '<button class="p-btn" data-do="push:add1">Share a setup</button>')
        : `${rev ? sec('In review', `<div class="p-card finish"><span>${shot(draft(p, rev), 'home', { hidden: rev.hidden })}</span><div class="p-sec" style="justify-items:start;gap:8px"><span class="t-cardTitle">${esc(rev.name) || 'Evening Post'}</span><span class="p-tag warn">${ic('hourglass_top')}In review</span><p class="t-caption muted">We message you when it is live.</p><button class="p-btn second sm" data-do="withdraw">Withdraw</button></div></div>`) : ''}
    ${p.fixed ? '' : sec('Needs a change', `<div class="p-card finish"><span>${shot({ ...byId(p.dev === 'ios' ? 'wet' : 'marmalade') })}</span><div class="p-sec" style="justify-items:start;gap:8px"><span class="t-cardTitle">Loud Monday</span><p class="t-caption muted">The calendar widget shows a full name. Blur it and send it again.</p><button class="p-btn second sm" data-do="fix">Fix it</button></div></div>`)}`);
    return `<div class="view push">${head('Your uploads', { back: 1 })}<div class="pad p-stack" style="gap:24px"><div class="p-tabs" role="tablist"><button role="tab" aria-selected="${p.upTab !== 1}" data-do="uptab:0">Setups</button><button role="tab" aria-selected="${p.upTab === 1}" data-do="uptab:1">Wallpapers</button></div>${body}</div></div>`;
  },
  saved: p => {
    const l = SETUPS.filter(s => p.fav.has(s.id));
    const content = p.savedSeg === 0
      ? `<div class="p-grid feed">${wall('lavender', { ar: 0.6, fav: 1 })}${wall('neon', { ar: 0.62, fav: 1 })}${wall('torii', { ar: 0.72, fav: 1 })}${wall('leaves', { ar: 0.68, fav: 1 })}</div>`
      : (l.length ? grid({ ...p, plat: 'all' }, l) : none('No setups saved', 'Tap the heart on a setup to keep it here.', '<button class="p-btn" data-tab="setups">Browse setups</button>'));
    return `<div class="view">${head('Library', { back: 1 })}<div class="pad p-stack" style="gap:12px"><div class="p-tabs" role="tablist"><button role="tab" aria-selected="true">Favourites</button><button role="tab" aria-selected="false" data-toast="Same as today">Folders</button><button role="tab" aria-selected="false" data-toast="Same as today">Downloads</button><button role="tab" aria-selected="false" data-toast="Same as today">History</button></div><div class="p-seg" role="tablist" style="--n:2;--i:${p.savedSeg}"><button role="tab" aria-selected="${p.savedSeg === 0}" data-do="savedseg:0">Wallpapers</button><button role="tab" aria-selected="${p.savedSeg === 1}" data-do="savedseg:1">Setups</button></div>${content}</div></div>${bar('collections')}`;
  },
  loading: () => `<div class="view">${head('Setups', { end: ib('explore', 'Explore setups', 'data-do="push:explore"') + ib('swap_vert', 'Sort', 'data-toast="Still loading"') })}<div class="pad p-stack" style="gap:16px" role="status" aria-label="Loading setups"><div class="p-chips">${[96, 84, 62, 58].map(w => `<span class="p-bone" style="width:${w}px;height:36px;border-radius:12px;flex:none"></span>`).join('')}</div><div class="p-bone" style="height:316px;border-radius:var(--r-card)"></div><div class="p-grid">${'<div class="p-bone" style="aspect-ratio:390/844"></div>'.repeat(2)}</div></div></div>${bar('setups')}`,
  wall: p => withBar(SCREENS.wall[1](p.w), '').replaceAll('Lavender Rows', WALLS[p.w]).replace('data-go="home"', 'data-do="back"').replace('aria-label="Share"', 'aria-label="Share" data-toast="Link copied"').replace('<section class="p-sec"><header><h2 class="t-sectionTitle">More like this', () => { const l = SETUPS.filter(s => s.wall === p.w); return (l.length ? sec('Setups with this wallpaper', rail(p, l)) : '') + '<section class="p-sec"><header><h2 class="t-sectionTitle">More like this'; }),
  profile: p => withBar(SCREENS.profile[1](), 'home').replace('data-go="home"', 'data-do="back"').replace(/<div style="margin:16px 0 12px">[\s\S]*?(?=<nav)/, () => `<div style="margin:16px 0 12px"><div class="p-tabs" role="tablist"><button role="tab" aria-selected="${p.profTab === 0}" data-do="proftab:0">Walls</button><button role="tab" aria-selected="${p.profTab !== 0}" data-do="proftab:1">Setups</button><button role="tab" aria-selected="false" data-toast="Same as today">Folders</button><button role="tab" aria-selected="false" data-toast="Same as today">Drops</button></div></div>${p.profTab === 0 ? `<div class="p-grid feed">${wall('lavender', { ar: 0.6 })}${wall('dusk', { ar: 0.7 })}${wall('peaks', { ar: 0.62 })}${wall('lake', { ar: 0.6 })}</div>` : grid({ ...p, plat: 'all' }, SETUPS.filter(s => s.by === 'Hash Studios'))}</div></div>`),
  home: () => withBar(SCREENS.home[1](), 'home'), search: () => withBar(SCREENS.search[1](), 'search'), rewards: () => withBar(SCREENS.rewards[1](), 'rewards'),
  collections: () => withBar(SCREENS.create[1]().split('<nav')[0] + '<nav></nav>', 'collections').replace('</header>', `${ib('favorite', 'Your library', 'data-do="push:saved"')}</header>`),
};
const withBar = (html, on) => html.replace(/<nav[\s\S]*<\/nav>/, on ? bar(on) : '');
const bars = n => `<div class="bars" role="img" aria-label="Step ${n} of 3">${[1, 2, 3].map(i => `<i class="${i <= n ? 'on' : ''}"></i>`).join('')}</div>`;
const ready = p => p.d.name.trim() && p.d.styles.length;

function results(p) {
  if (p.q.trim()) { const l = SETUPS.filter(s => matches(s, p.q)); return l.length ? grid({ ...p, plat: 'all' }, l) : none('No setups found', 'Try an app name like KWGT, or a colour.', ''); }
  const here = onPhone(p), apps = {};
  here.forEach(s => [...s.widgets.filter(w => !/^Built/.test(w[1])).map(w => [w[0], 'Widgets']), ...(s.launcher ? [[s.launcher, 'Launcher']] : [])].forEach(([a, k]) => { (apps[a] ||= [k, 0])[1]++; }));
  const sets = Object.keys(ICONSETS).filter(k => k !== 'none' && here.some(s => s.icons === k));
  return `<div class="p-stack">${sec('Style', `<div class="p-grid">${STYLES.map(t => [t, here.filter(s => s.styles.includes(t))]).filter(([, l]) => l.length).map(([t, l]) => `<button class="style" data-do="list:${t}"><span class="t-cardTitle">${t}</span>${shot(l[0])}${shot(l[1] || l[0], l[1] ? 'home' : 'lock')}</button>`).join('')}</div>`)}
    ${sec('Icons', `<div class="packs">${sets.map(k => `<button class="pack" data-do="list:${iconText({ icons: k })}">${iconRow(k)}<span class="t-rowTitle">${ICONSETS[k].name}</span></button>`).join('')}</div>`)}
    ${sec('Colour', `<div class="swatches">${Object.entries(COLOURS).map(([n, [c]]) => `<button aria-label="${n}" data-do="list:${n}"><i style="--c:${c}"></i></button>`).join('')}</div>`)}
    ${sec('Apps people use', `<div class="p-group">${Object.entries(apps).map(([a, [k, n]]) => row(k === 'Launcher' ? 'home' : 'widgets', a, { sub: `${k}, ${n} setup${n > 1 ? 's' : ''}`, attr: `data-do="list:${a}"` })).join('')}</div>`)}</div>`;
}

const SHEETS = {
  create: () => sheet('Create', `<div class="p-group">${row('widgets', 'Setup', { sub: 'Your Home Screen and what is on it', attr: 'data-do="push:add1"', end: `<span class="p-tag acc-t">New</span>${ic('chevron_right')}` })}${row('photo_library', 'Photo', { sub: 'A still image', attr: 'data-toast="Same as today"' })}${row('motion_photos_on', 'Live', { sub: 'A looping video, up to 15 seconds', attr: 'data-toast="Same as today"' })}${row('auto_awesome', 'AI wallpaper', { sub: 'Describe it and Prism draws it', attr: 'data-toast="Same as today"' })}</div>`),
  sent: p => sheet('Sent', `<div class="center">${glint(128)}<h2 class="t-sheetTitle">${esc(p.d.name.trim())} is in review</h2><p class="t-body muted" style="margin-bottom:12px">You get a message in Prism with the decision.</p><button class="p-btn wide" data-do="uploads">See your uploads</button><button class="p-btn ghost wide" data-tab="setups">Back to setups</button></div>`),
  wallsrc: p => sheet('Wallpaper', `<div class="p-group">${[[0, WALLS[baseDraft(p).wall], 'This wallpaper on Prism'], [1, 'My own wallpaper', 'Upload it with your setup']].map(([v, t, s]) => row('', t, { lead: `<span class="thumb w-${baseDraft(p).wall}"></span>`, sub: s, end: +p.d.own === v ? ic('check') : '', attr: `data-do="own:${v}"` })).join('')}</div>`),
  launcher: p => { const cur = p.d.launcher || baseDraft(p).launcher; return sheet('Launcher', `<div class="p-group">${['Lawnchair', 'Niagara Launcher', 'Olauncher', 'The one on my phone'].map(t => row('home', t, { end: t === cur ? ic('check') : '', attr: `data-do="launcher:${t}"` })).join('')}</div>`); },
};
const widgetSheet = (p, i) => sheet(`${p.d.widgets[i][0]} widget`, `<div class="p-sec"><label class="p-in search">${ic('search')}<input data-in="app" placeholder="Search ${STORE[p.dev]}" aria-label="Search for the app"></label><div class="p-group">${(p.dev === 'ios' ? ['Widgetsmith', 'Photos', 'Reminders', 'Calendar'] : ['KWGT', 'Google Photos', 'Google Tasks', 'Calendar']).map(a => row('widgets', a, { sub: a === 'Widgetsmith' || a === 'KWGT' ? STORE[p.dev] : 'On your phone', end: p.d.widgets[i][1] === a ? ic('check') : '', attr: `data-app="${a.toLowerCase()}" data-do="app:${i}:${a}"` })).join('')}</div></div>`);
