// Example setups, and the renderer that draws each one as a phone screenshot from its data.
const APPS = { // name: [glyph, label, icon colours]
  phone: ['call', 'Phone', '#5BE37D', '#19B441'], chat: ['chat_bubble', 'Messages', '#69E886', '#12B33C'], mail: ['mail', 'Mail', '#4FB4FF', '#1665E8'], camera: ['photo_camera', 'Camera', '#9A9AA3', '#55555E'],
  photos: ['imagesmode', 'Photos', '#FFB35C', '#F2547D'], music: ['music_note', 'Music', '#FF7088', '#F2274C'], maps: ['map', 'Maps', '#7ED98B', '#2C9BE6'], notes: ['edit_note', 'Notes', '#FFD95A', '#F2A900'],
  cal: ['calendar_month', 'Calendar', '#FF8A7D', '#E5382C'], clock: ['schedule', 'Clock', '#4A4A52', '#17171B'], sky: ['cloud', 'Weather', '#6EC3FF', '#2A7DE1'], set: ['settings', 'Settings', '#A5A5AE', '#66666F'],
  web: ['public', 'Browser', '#5CC8FF', '#1A6BE0'], video: ['play_circle', 'Video', '#FF6B6B', '#D41F2D'], gym: ['fitness_center', 'Fitness', '#C6F24E', '#54B51A'], pay: ['account_balance_wallet', 'Wallet', '#55555E', '#1C1C21'],
  books: ['menu_book', 'Books', '#FFB65C', '#EE7411'], pods: ['podcasts', 'Podcasts', '#C98BFF', '#8432E0'], files: ['folder', 'Files', '#6DBEFF', '#2E7BF0'], shop: ['shopping_bag', 'Store', '#5AB8FF', '#1F6BEB'],
  game: ['sports_esports', 'Games', '#A78BFF', '#5B3BE0'], calc: ['calculate', 'Calculator', '#FFA94D', '#EC6F0B'], code: ['terminal', 'Terminal', '#3D4350', '#14171E'], home: ['home', 'Home', '#FFC46B', '#F28C1B'],
};
const WALLS = { lavender: 'Lavender Rows', torii: 'Torii in Fog', neon: 'Neon Beacon', roses: 'Ranunculus', lake: 'The Jetty', pinkfade: 'Pink Fade', paint: 'Wet Paint', moon: 'City, Thin Moon', leaves: 'After Rain', dusk: 'Last Light', arc: 'Blue Arc', peaks: 'Cold Peaks', orange: 'Marmalade', feather: 'Ultraviolet', watercolor: 'Harbour Light', sunset: 'Rose Clouds', lighthouse: 'Cliff Lamp', clouds: 'Fast Water', bird: 'Kingfisher', water: 'Match Day' };

// The icon styles people filter by and pick when they submit. where: how you get it.
const ICONSETS = {
  tint: { name: 'Tinted', plat: 'ios', where: 'Built into iOS' }, clear: { name: 'Clear', plat: 'ios', where: 'Built into iOS' }, dark: { name: 'Dark', plat: 'ios', where: 'Built into iOS' }, def: { name: 'Default', plat: 'ios', where: 'Built into iOS' },
  soft: { name: 'Shortcuts icons', plat: 'ios', where: 'Added with the Shortcuts app' },
  line: { name: 'Arcticons', plat: 'and', where: 'Icon pack on Google Play' }, you: { name: 'Lawnicons', plat: 'and', where: 'Icon pack on Google Play' }, white: { name: 'Whicons', plat: 'and', where: 'Icon pack on Google Play' }, none: { name: 'No icons', plat: 'and', where: 'Text only launcher' },
};
const STYLES = ['Minimal', 'Dark', 'Soft', 'Colourful', 'Text only', 'Lots of widgets'];
const PLAT = { ios: 'iPhone', and: 'Android', all: 'All phones' };

// grid: apps, widgets as name+columns+rows, or _n for n empty rows. wb and wf are the widget's background and text.
const SETUPS = [
  { id: 'harvest', name: 'Night Harvest', by: 'Mira Sol', av: 'lavender', plat: 'ios', wall: 'lavender', icons: 'tint', tint: '#CDBEFF', wb: 'rgba(24,20,52,.72)', wf: '#E9E2FF', lock: 'serif', styles: ['Dark', 'Lots of widgets'], widgets: [['Weather', 'Built into iOS'], ['Widgetsmith', 'App Store']], dock: ['phone', 'web', 'chat', 'music'],
    grid: ['sky42', 'month22', 'photos', 'cal', 'maps', 'notes', 'mail', 'camera', 'books', 'pods', 'files', 'set', 'pay', 'gym'], note: 'The tint is taken from the lit window. I keep page two empty.' },
  { id: 'gate', name: 'Quiet Gate', by: 'Kenji R', av: 'torii', plat: 'ios', wall: 'torii', icons: 'soft', pal: ['#FFFFFF', '#F1F1F1'], fg: '#1B1B1D', ink: 1, wb: 'rgba(255,255,255,.86)', wf: '#1B1B1D', lock: 'thin', styles: ['Minimal'], widgets: [['Calendar', 'Built into iOS'], ['Reminders', 'Built into iOS']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['cal22', 'todo22'], nolabel: 1, note: 'One row on top, nothing over the gate.' },
  { id: 'beacon', name: 'Beacon', by: 'Tobi Ade', av: 'neon', plat: 'ios', wall: 'neon', icons: 'dark', wb: 'rgba(10,8,22,.86)', wf: '#F3EEFF', lock: 'round', styles: ['Dark', 'Colourful'], widgets: [['Music', 'Built into iOS'], ['Batteries', 'Built into iOS']], dock: ['phone', 'chat', 'web', 'music'],
    grid: ['music42', 'code', 'game', 'video', 'pay', 'batt22', 'mail', 'cal', 'maps', 'photos', 'notes', 'clock', 'pods', 'set'], note: 'Dark icons keep their colour, so the beam still leads.' },
  { id: 'sunday', name: 'Rose Sunday', by: 'Noor', av: 'roses', plat: 'ios', wall: 'roses', icons: 'soft', pal: ['#F6D9D2', '#E8B4AC', '#FBEFE8', '#C98E86'], fg: '#5B2F2C', wb: 'rgba(253,244,239,.94)', wf: '#5B2F2C', lock: 'serif', styles: ['Soft'], widgets: [['Widgetsmith', 'App Store'], ['Photos', 'Built into iOS']], dock: ['phone', 'chat', 'camera', 'music'],
    grid: ['photo22', 'month22', 'mail', 'cal', 'notes', 'books', 'quote42', 'shop', 'gym', 'maps', 'web'], pic: 'sunset', note: 'Icons are plain colours picked from the petals.' },
  { id: 'jetty', name: 'Still Water', by: 'Hash Studios', av: 'sunset', plat: 'ios', wall: 'lake', icons: 'clear', wb: 'rgba(12,58,72,.42)', wf: '#FFFFFF', lock: 'round', styles: ['Minimal', 'Soft'], widgets: [['Weather', 'Built into iOS']], dock: ['phone', 'web', 'chat', 'camera'],
    grid: ['sky22', 'mail', 'cal', 'maps', 'notes', '_1', '_1', 'photos', 'music', 'books', 'set'], nolabel: 1, note: 'The gap is for the person on the jetty.' },
  { id: 'wet', name: 'Wet Paint', by: 'Ola', av: 'paint', plat: 'ios', wall: 'paint', icons: 'clear', wb: 'rgba(255,255,255,.22)', wf: '#FFFFFF', lock: 'heavy', styles: ['Colourful'], widgets: [['Fitness', 'Built into iOS'], ['Calendar', 'Built into iOS']], dock: ['phone', 'chat', 'web', 'music'],
    grid: ['steps22', 'cal22', 'mail', 'maps', 'photos', 'video', 'game', 'pods', 'pay', 'set'], note: 'Loud wall, quiet icons.' },
  { id: 'fade', name: 'Soft Focus', by: 'Noor', av: 'roses', plat: 'ios', wall: 'pinkfade', icons: 'soft', pal: ['#FFFFFF', '#F3E8FA', '#FBE3EC'], fg: '#7A5C93', ink: 1, wb: 'rgba(255,255,255,.8)', wf: '#5E4775', lock: 'thin', styles: ['Soft', 'Lots of widgets'], widgets: [['Reminders', 'Built into iOS'], ['Widgetsmith', 'App Store']], dock: ['phone', 'chat', 'camera', 'music'],
    grid: ['todo42', 'habit22', 'photo22', 'mail', 'cal', 'notes', 'books', 'maps', 'gym', 'shop', 'set'], pic: 'watercolor', note: 'Made for a study term. The dots are days I read.' },
  { id: 'zero', name: 'City at Zero', by: 'Dev Anand', av: 'moon', plat: 'and', wall: 'moon', icons: 'line', wb: 'transparent', wf: '#FFFFFF', clock: 'words', lock: 'thin', styles: ['Minimal', 'Dark'], launcher: 'Lawnchair', widgets: [['KWGT', 'Google Play']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['_2', 'clock42', '_1'], nosearch: 1, note: 'Clock text sits under the moon. Swipe up for the app drawer.' },
  { id: 'under', name: 'Understory', by: 'Ivy Chen', av: 'leaves', plat: 'and', wall: 'leaves', icons: 'you', pal: ['#CFE8CC', '#1E4726'], wb: '#CFE8CC', wf: '#173A1E', lock: 'round', styles: ['Soft', 'Lots of widgets'], launcher: 'Lawnchair', widgets: [['Weather', 'Built into Android'], ['KWGT', 'Google Play']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['glance42', 'sky22', 'steps22', 'mail', 'cal', 'maps', 'photos', 'music', 'notes', 'files', 'set'], note: 'Every colour comes from the wallpaper with themed icons.' },
  { id: 'last', name: 'Last Light', by: 'Sam Ortiz', av: 'dusk', plat: 'and', wall: 'dusk', icons: 'white', wb: 'transparent', wf: '#FFFFFF', list: ['cal', 'chat', 'maps', 'music', 'notes', 'photos', 'web'], lock: 'thin', styles: ['Minimal'], launcher: 'Niagara Launcher', widgets: [], grid: [], dock: [], nosearch: 1, note: 'Seven apps. The rest is behind the alphabet.' },
  { id: 'arc', name: 'Blue Arc', by: 'Hash Studios', av: 'sunset', plat: 'and', wall: 'arc', icons: 'white', wb: 'rgba(6,16,60,.6)', wf: '#FFFFFF', clock: 'stack', lock: 'heavy', styles: ['Dark'], launcher: 'Lawnchair', widgets: [['KWGT', 'Google Play']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['clock44', 'music42', 'mail', 'cal', 'photos', 'maps'], pic: 'arc', note: 'The clock lines up with the inside of the arc.' },
  { id: 'cold', name: 'Cold Start', by: 'Hash Studios', av: 'sunset', plat: 'and', wall: 'peaks', icons: 'none', wb: 'transparent', wf: '#FFFFFF', text: ['phone', 'messages', 'camera', 'maps', 'music'], lock: 'thin', styles: ['Text only', 'Minimal', 'Dark'], launcher: 'Olauncher', widgets: [], grid: [], dock: [], nosearch: 1, note: 'Five words and the sky.' },
  { id: 'marmalade', name: 'Marmalade', by: 'Ivy Chen', av: 'leaves', plat: 'and', wall: 'orange', icons: 'you', pal: ['#FFE3BF', '#7A2E00'], wb: '#FFE3BF', wf: '#6B2800', lock: 'heavy', styles: ['Colourful', 'Lots of widgets'], launcher: 'Lawnchair', widgets: [['KWGT', 'Google Play'], ['Calendar', 'Built into Android']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['cal42', 'steps22', 'batt22', 'music42', 'mail', 'photos', 'maps', 'notes'], pic: 'orange', note: 'Two colours only, cream and rust.' },
  { id: 'violet', name: 'Ultraviolet', by: 'Hash Studios', av: 'sunset', plat: 'and', wall: 'feather', icons: 'line', linec: '#D9A6FF', wb: 'transparent', wf: '#E9CCFF', clock: 'thin', lock: 'thin', styles: ['Dark'], launcher: 'Lawnchair', widgets: [['KWGT', 'Google Play']], dock: ['phone', 'chat', 'web', 'camera'],
    grid: ['clock42', '_1', '_1', 'mail', 'cal', 'photos', 'music'], nosearch: 1, note: 'Lines the same weight as the feather.' },
];
const byId = id => SETUPS.find(s => s.id === id);

const esc = t => String(t).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

// ---------- one app icon in the setup's icon style
const appIcon = (a, s, i = 0) => {
  const [g, label, c1, c2] = APPS[a], k = s.icons;
  const st = k === 'def' ? `background:linear-gradient(${c1},${c2});color:#fff` : k === 'dark' ? `color:${c1}` : k === 'tint' ? `color:${s.tint}` : k === 'soft' ? `background:${s.pal[i % s.pal.length]};color:${s.fg}` : k === 'you' ? `background:${s.pal[0]};color:${s.pal[1]}` : k === 'line' && s.linec ? `color:${s.linec}` : '';
  return `<span class="ap i-${k}" aria-hidden="true"><span class="tl" style="${st}"><span class="ic" aria-hidden="true">${g}</span></span>${s.nolabel || s.plat === 'and' ? '' : `<span class="lb">${label}</span>`}</span>`;
};
const iconRow = (k, extra = {}, apps = ['phone', 'mail', 'photos', 'music']) => {
  const like = SETUPS.find(s => s.icons === k) || {}, s = { ...like, plat: 'and', icons: k, ...extra };
  return `<span class="icons i-bg-${k}" aria-hidden="true">${apps.map((a, i) => appIcon(a, s, i)).join('')}</span>`;
};

// ---------- widgets
const CLOCKS = { words: '<b class="cw">ten<br>twenty-four</b><span class="sub">Friday, 8 January</span>', stack: '<b class="cs">10<br>24</b><span class="sub">Fri 8 Jan, 21°</span>', thin: '<b class="ct">10:24</b><span class="sub">Friday, 8 January</span>' };
const ring = (p, g) => `<span class="rg" style="--p:${p}%"><span class="ic">${g}</span></span>`;
const WIDGETS = {
  sky: wide => `<span class="wt">Lisbon</span><b class="big">21°</b>${wide ? `<span class="hours">${[['11', 'sunny', 21], ['12', 'sunny', 22], ['13', 'cloud', 22], ['14', 'cloud', 21], ['15', 'sunny', 20]].map(h => `<span>${h[0]}<span class="ic solid">${h[1]}</span>${h[2]}°</span>`).join('')}</span>` : '<span class="ic solid">sunny</span><span class="dim">High 23°, low 14°</span>'}`,
  cal: wide => `<span class="wt">Friday</span><b class="big">8</b><span class="evs"><span class="ev">Studio, 11:00</span>${wide ? '<span class="ev">Dinner with Ana, 19:30</span>' : ''}</span>`,
  month: () => `<span class="wt">January</span><span class="mon">${'<i></i>'.repeat(4)}${Array.from({ length: 31 }, (_, i) => `<i class="${i === 7 ? 'on' : ''}">${i + 1}</i>`).join('')}</span>`,
  music: (w, s) => `<span class="art w-${s.pic || 'dusk'}"></span><span class="mt"><b>Slow Harbour</b><span class="dim">Field Notes</span><span class="bar"></span><span class="ctl"><span class="ic solid">skip_previous</span><span class="ic solid">play_arrow</span><span class="ic solid">skip_next</span></span></span>`,
  steps: () => `${ring(72, 'fitness_center')}<b class="mid">7,204</b><span class="dim">steps today</span>`,
  batt: () => `<span class="rings">${ring(84, 'smartphone')}${ring(46, 'schedule')}${ring(91, 'music_note')}${ring(30, 'sports_esports')}</span>`,
  todo: () => `<span class="wt">Today</span>${['Call the framer', 'Water the ferns', 'Post the prints'].map((t, i) => `<span class="td"><span class="ic ${i ? '' : 'solid'}">${i ? 'radio_button_unchecked' : 'check_circle'}</span>${t}</span>`).join('')}`,
  habit: () => `<span class="wt">Reading</span><span class="dots">${Array.from({ length: 28 }, (_, i) => `<i class="${[3, 9, 10, 17, 23, 26, 27].includes(i) ? '' : 'on'}"></i>`).join('')}</span>`,
  quote: () => `<b class="qt">Bloom slowly.</b><span class="dim">Friday, 8 January</span>`,
  glance: () => `<b class="gl">Fri, 8 Jan</b><span class="sub">21°, clear until six</span>`,
  photo: () => '', clock: (w, s) => CLOCKS[s.clock],
};
// opt.edit: widgets become buttons that hide what they show. opt.hidden: the hidden ones.
const gridItem = (it, i, s, opt) => {
  if (it[0] === '_') return `<i class="gap" style="grid-row:span ${it[1]}"></i>`;
  const m = it.match(/^([a-z]+)(\d)(\d)$/);
  if (!m) return appIcon(it, s, i);
  const [, k, c, r] = m, bare = k === 'clock' || k === 'glance', hid = opt.hidden && opt.hidden.includes(it);
  const tag = opt.edit ? 'button' : 'span';
  return `<${tag} ${opt.edit ? `data-hide="${it}" aria-pressed="${!!hid}" aria-label="${hid ? 'Show' : 'Hide'} the ${WNAME[k] || k} widget"` : ''} class="wg g-${k} ${c === '4' ? 'wide' : ''} ${bare ? 'bare' : ''} ${hid ? 'hid' : ''} ${k === 'photo' ? 'w-' + s.pic : ''}" style="grid-column:span ${c};grid-row:span ${r}"><span class="wi" aria-hidden="true">${WIDGETS[k](c === '4', s)}</span>${opt.edit ? `<span class="eye ic" aria-hidden="true">${hid ? 'visibility_off' : 'visibility'}</span>` : ''}</${tag}>`;
};
const WNAME = { sky: 'Weather', cal: 'Calendar', month: 'Month', music: 'Music', steps: 'Steps', batt: 'Battery', todo: 'To-do', habit: 'Habit', quote: 'Quote', photo: 'Photo', clock: 'Clock', glance: 'Date' };
const statusRow = t => `<span class="sb" aria-hidden="true"><span>${t}</span><span class="sbr"><i></i></span></span>`;
const homeShot = (s, opt) => `${statusRow(s.plat === 'ios' ? '9:41' : '10:24')}${s.list ? `<span class="lst"><b>10:24</b><span class="sub">Friday, 8 January</span>${s.list.map((a, i) => `<span class="li">${appIcon(a, s, i)}${APPS[a][1]}</span>`).join('')}</span><span class="abc">${'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('').join('<br>')}</span>`
  : s.text ? `<span class="txt"><span class="sub">10:24, Friday</span>${s.text.map(t => `<b>${t}</b>`).join('')}</span>`
  : `<span class="hg">${s.grid.map((it, i) => gridItem(it, i, s, opt)).join('')}</span>`}${s.dock.length ? `<span class="dk" aria-hidden="true">${s.dock.map((a, i) => appIcon(a, { ...s, nolabel: 1 }, i)).join('')}</span>` : ''}${s.nosearch ? '' : `<span class="sr" aria-hidden="true"><span class="ic">search</span>${s.plat === 'ios' ? 'Search' : ''}</span>`}`;
const lockShot = s => `${statusRow('')}<span class="lk l-${s.lock}"><span class="ld">Friday, 8 January</span><b>${s.plat === 'ios' ? '9:41' : s.lock === 'heavy' ? '10<br>24' : '10:24'}</b>${s.plat === 'ios' && s.lock !== 'heavy' ? `<span class="lw">${ring(84, 'smartphone')}${ring(72, 'fitness_center')}<span class="lt"><span class="ic solid">sunny</span>21°, clear<br>Studio, 11:00</span></span>` : ''}</span><span class="lb2"><span class="ic solid">flashlight_on</span><span class="ic solid">photo_camera</span></span><span class="hi"></span>`;
const shot = (s, kind = 'home', opt = {}) => `<span class="shot ${s.plat} ${s.ink ? 'ink' : ''} w-${s.wall} ${opt.c || ''}" ${opt.edit ? '' : `role="img" aria-label="${esc(s.name)}, ${kind === 'home' ? 'Home Screen' : 'Lock Screen'}"`} style="--wb:${s.wb};--wf:${s.wf}"><span class="scr" ${opt.edit ? '' : 'aria-hidden="true"'}>${kind === 'home' ? homeShot(s, opt) : lockShot(s)}</span></span>`;

// ---------- words about a setup
const iconText = s => ({ tint: 'Tinted icons', clear: 'Clear icons', dark: 'Dark icons', def: 'Default icons', soft: 'Shortcuts icons', none: 'No icons' })[s.icons] || ICONSETS[s.icons].name;
