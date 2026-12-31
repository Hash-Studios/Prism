// Token engine: the two looks, the tweaks, colour roles, CSS variables and the copied text.
// The colour maths is a port of lib/theme/prism_color_scheme.dart. Colours are the app's own and never a tweak.

const FONTS = {
  'Proxima Nova': { css: '"Proxima Nova"', inApp: true },
  'Fraunces': { css: '"Fraunces"', inApp: true },
  'Google Sans Flex': { css: '"Google Sans Flex"' }, // page.html loads it at ROND 100
  'Roboto Flex': { css: '"Roboto Flex"' },
};
FONTS.Fraunces.serif = true;
const fontCss = n => `${FONTS[n].css}, ${FONTS[n].serif ? 'Georgia, serif' : 'system-ui, sans-serif'}`;

const ROLES = {
  display: ['Hero line', 'One per screen at most. Paywall, onboarding.'],
  screenTitle: ['Screen title', 'The name of a page.'],
  sheetTitle: ['Sheet headline', 'The question or task of a sheet.'],
  sectionTitle: ['Section title', 'Starts a group of content.'],
  cardTitle: ['Card title', 'Name of a card or plan.'],
  rowTitle: ['Row title', 'List rows, tiles, chips.'],
  body: ['Body', 'Sentences. Uses the secondary text colour.'],
  button: ['Button', 'Labels on buttons and tabs.'],
  caption: ['Caption', 'Supporting text under a row or title.'],
  eyebrow: ['Eyebrow', 'Small label above a value. Once per screen.'],
  numeral: ['Big number', 'Coins, streaks, counts.'],
  tabLabel: ['Tab label', 'Under icons in the bottom bar.'],
};
// [font slot, size, weight, line height, tracking]
const type = t => Object.fromEntries(Object.entries(t).flatMap(([r, v]) =>
  ['font', 'size', 'weight', 'lh', 'ls'].flatMap((p, i) => v[i] === undefined || v[i] === null ? [] : [[`t.${r}.${p}`, v[i]]])));

// What Prism ships today, read from app_tokens.dart, theme.dart and the Prism widgets.
const BASE = {
  cardLight: 4.5, cardDark: 8, ctl: 8, line: 8, cta: 'accent', sel: 'ink',
  displayFont: 'Fraunces', textFont: 'Proxima Nova', typeScale: 1, opsz: false, eyebrowCaps: true,
  ...type({
    display: ['display', 34, 700, 1.08, -0.6], screenTitle: ['text', 28, 700, 1.1, 0], sheetTitle: ['text', 24, 700, 1.2, 0],
    sectionTitle: ['text', 20, 700, 1.2, 0], cardTitle: ['text', 16, 700, 1.25, 0], rowTitle: ['text', 15, 600, 1.25, 0],
    body: ['text', 15, 500, 1.4, 0], button: ['text', 15, 600, 1.2, 0], caption: ['text', 13, 500, 1.35, 0],
    eyebrow: ['text', 12, 700, 1.2, 1.4], numeral: ['display', 44, 600, 1, 0], tabLabel: ['text', 10.5, 600, 1.2, 0],
  }),
  rTile: 12, rCard: 20, rField: 16, rSearch: 40, rBtn: 40, rChip: 40, rSheet: 32, rToast: 16, rIcon: 10, smooth: false,
  page: 16, gap: 8, stack: 12, section: 32, cardPad: 18, rowH: 56,
  btnH: 52, btnSm: 40, btn2: 'tonal', iconBtn: 'plain', chip: 'tonal', chipH: 44,
  header: 'large', tabs: 'underline', nav: 'float', navActive: 'pill', fab: 'ring',
  card: 'both', list: 'group', rowIcon: 'tile',
  field: 'fill', seg: 'thumb', switch: 'm3', slider: 'thin', progress: 'wavy', sheet: 'float',
  feed: 'grid', ratio: 0.5, cols: 2, heart: true,
  iconSet: 'Rounded', iconWeight: 400, iconSize: 22, iconFill: true,
  blur: 24, glass: 72, shadow: 20,
  motion: 'curve', speed: 1, response: 0.3, damping: 0.8, press: 0.96, morph: false,
};

// Material You Expressive. Only shape, type, size, component style and motion. No colours.
const EXPRESSIVE = {
  line: 0, sel: 'tonal', displayFont: 'Google Sans Flex', textFont: 'Google Sans Flex',
  ...type({
    display: [, 44, 800, 1.05, -1], screenTitle: [, 36, 700, 1.1, -0.5], sheetTitle: [, 26, 700], sectionTitle: [, 22, 700, 1.2, 0], cardTitle: [, 17, 700],
    rowTitle: [, 16, 500, 1.3], body: [, 15, 400, 1.45, 0.1], button: [, 16, 600], caption: [, 13, 400, 1.35, 0.1], eyebrow: [, 12, 600, 1.2, 0.4], numeral: [, 57, 800, 1, -1], tabLabel: [, 12, 600],
  }), eyebrowCaps: false,
  rTile: 20, rCard: 28, rToast: 16, rSheet: 32, rIcon: 40, rField: 40, rChip: 12, page: 16, gap: 8, section: 32, cardPad: 20, rowH: 68,
  btnH: 56, btnSm: 40, iconBtn: 'fill', chipH: 36, chip: 'outline', tabs: 'pill', nav: 'dock', navActive: 'icon', fab: 'accent',
  card: 'fill', list: 'split', rowIcon: 'tint', field: 'strong', seg: 'connected', slider: 'thick', sheet: 'edge', iconWeight: 500, iconSize: 24,
  blur: 0, glass: 100, shadow: 10, motion: 'spring', response: 0.35, damping: 0.6, press: 0.95, morph: true,
};

// [id, label, [[option, name, what it changes on EXPRESSIVE]]]. The option with no changes is the starting one.
const TWEAKS = [
  ['Text', [
    ['font', 'Font', [['google', 'Google Sans Flex', {}], ['roboto', 'Roboto Flex', { displayFont: 'Roboto Flex', textFont: 'Roboto Flex' }], ['proxima', 'Proxima Nova', { displayFont: 'Proxima Nova', textFont: 'Proxima Nova', 't.body.weight': 500, 't.caption.weight': 500, 't.rowTitle.weight': 600 }]]],
    ['titles', 'Titles', [['calm', 'Calm', type({ display: [, 36, 700, 1.1, -0.6], screenTitle: [, 28, 700, 1.15, -0.2], sheetTitle: [, 24], sectionTitle: [, 20], numeral: [, 44, 700] })], ['strong', 'Strong', {}], ['loud', 'Loud', type({ display: [, 52, 800, 1, -1.4], screenTitle: [, 42, 800, 1.05, -0.8], sheetTitle: [, 30, 800], sectionTitle: [, 24, 800], numeral: [, 68, 800, 1, -1.6] })]]],
  ]],
  ['Shape', [
    ['corners', 'Corners', [['soft', 'Soft', { rTile: 12, rCard: 20, rSheet: 28, rChip: 8, rToast: 12, rField: 16 }], ['round', 'Round', {}], ['extra', 'Extra round', { rTile: 28, rCard: 36, rSheet: 40, rChip: 40, rToast: 40 }]]],
    ['buttonShape', 'Button shape', [['pill', 'Pill', {}], ['square', 'Rounded square', { rBtn: 16 }]]],
    ['buttonSize', 'Button size', [['small', 'Small', { btnH: 48, btnSm: 36 }], ['medium', 'Medium', {}], ['large', 'Large', { btnH: 64, btnSm: 44 }]]],
    ['spacing', 'Spacing', [['tight', 'Tight', { gap: 4, stack: 10, section: 24, cardPad: 16, rowH: 56 }], ['normal', 'Normal', {}], ['roomy', 'Roomy', { gap: 12, stack: 14, section: 40, cardPad: 24, rowH: 76 }]]],
  ]],
  ['Bars and lists', [
    ['bottomBar', 'Bottom bar', [['dock', 'Full width', {}], ['float', 'Floating, icons only', { nav: 'icons' }]]],
    ['create', 'Create button', [['accent', 'Accent', {}], ['ring', 'Rainbow ring', { fab: 'ring' }]]],
    ['tabs', 'Tabs', [['pill', 'Pill', {}], ['underline', 'Underline', { tabs: 'underline', line: 8 }]]],
    ['selected', 'Selected items', [['tonal', 'Soft accent', {}], ['accent', 'Full accent', { sel: 'accent' }]]],
    ['lists', 'Lists', [['split', 'Split tiles', {}], ['group', 'One card', { list: 'group', line: 8 }]]],
  ]],
  ['Motion', [['bounce', 'Bounce', [['calm', 'Calm', { response: 0.32, damping: 0.85, press: 0.97 }], ['lively', 'Lively', {}], ['bouncy', 'Bouncy', { response: 0.4, damping: 0.45, press: 0.92 }]]]]],
];
const TWEAK = Object.fromEntries(TWEAKS.flatMap(g => g[1]).map(([id, name, options]) => [id, { name, options, start: options.find(o => !Object.keys(o[2]).length)[0] }]));
const option = (id, picks) => TWEAK[id].options.find(o => o[0] === picks[id]) || TWEAK[id].options.find(o => o[0] === TWEAK[id].start);
const changed = picks => Object.keys(TWEAK).filter(id => option(id, picks)[0] !== TWEAK[id].start);
const settings = picks => Object.assign({ ...BASE, ...EXPRESSIVE }, ...Object.keys(TWEAK).map(id => option(id, picks)[2]));

// The app's themes, from theme.dart and prism_theme_options.dart: [name, page, text, accent, dark?]
const THEMES = [
  ['Frost White', '#FFFFFF', '#090909', '#E57697', 0], ['Winter', '#E8F0F7', '#050B10', '#265D92', 0], ['Coffee', '#F7F1E3', '#1E1709', '#C19439', 0],
  ['Rose', '#C5A79F', '#19110F', '#A7796D', 0], ['Cotton Blue', '#8399BE', '#0B0D12', '#596F95', 0],
  ['Material Dark', '#000000', '#F0F0F0', '#E57697', 1], ['AMOLED', '#000000', '#FFFFFF', '#FFFFFF', 1], ['Winter Night', '#0A1521', '#E3EDF7', '#8CC4EE', 1],
  ['Diwali', '#0D0718', '#FFF1D6', '#FFB020', 1], ['Spooky', '#0B0806', '#F5E6D3', '#FF7A1A', 1], ['Olive', '#202113', '#E3E4D0', '#767B45', 1],
  ['Deep Ocean', '#041B29', '#B0CCE0', '#427DA8', 1], ['Jungle', '#12210E', '#D9E6D6', '#4C7044', 1], ['Pepper', '#290D02', '#DFB0A0', '#703826', 1],
  ['Sky', '#142431', '#A9CDDF', '#2D6079', 1], ['Steel', '#393D46', '#EEEFF2', '#686E80', 1],
];


// The app's Material You theme. Android builds it from the phone's wallpaper. These are the same roles, made by
// Google's material-color-utilities 0.3.0 (tonal spot, contrast 0) from the demo wallpapers: [name, light, dark].
const WALL_ROLES = ['bg', 'ink', 'ink2', 'accent', 'onAccent', 'tonal', 'onTonal', 'card', 'high', 'sheet', 'line', 'danger', 'onDanger', 'bar'];
const WALL_THEMES = {
  lavender: ['Lavender', '#FBF8FF #1B1B21 #46464F #525A92 #FFFFFF #DFE0FF #3A4279 #E9E7EF #E4E1E9 #F5F2FA #C7C5D0 #BA1A1A #FFFFFF #EFEDF4', '#131318 #E4E1E9 #C7C5D0 #BBC3FF #232C61 #3A4279 #DFE0FF #29292F #34343A #1B1B21 #46464F #FFB4AB #690005 #1F1F25'],
  leaves: ['Leaves', '#F6FBF2 #181D18 #414941 #336940 #FFFFFF #B5F1BC #1A512A #E5EAE1 #DFE4DC #F1F5ED #C1C9BE #BA1A1A #FFFFFF #EBEFE7', '#101510 #DFE4DC #C1C9BE #9AD4A1 #003917 #1A512A #B5F1BC #262B26 #313631 #181D18 #414941 #FFB4AB #690005 #1C211C'],
  sunset: ['Sunset', '#FFF8F7 #221919 #524343 #8F4A4D #FFFFFF #FFDADA #733337 #F6E4E4 #F0DEDE #FFF0F0 #D7C1C1 #BA1A1A #FFFFFF #FCEAE9', '#1A1111 #F0DEDE #D7C1C1 #FFB3B5 #561D22 #733337 #FFDADA #322828 #3D3232 #221919 #524343 #FFB4AB #690005 #271D1D'],
  lake: ['Lake', '#F5FAFB #171D1E #3F484A #006973 #FFFFFF #9DF0FB #004F56 #E3E9EA #DEE4E4 #EFF5F5 #BEC8CA #BA1A1A #FFFFFF #E9EFF0', '#0E1415 #DEE4E4 #BEC8CA #81D3DF #00363C #004F56 #9DF0FB #252B2C #303637 #171D1E #3F484A #FFB4AB #690005 #1B2122'],
  feather: ['Feather', '#FFF7FC #1E1A20 #4B454D #725187 #FFFFFF #F4DAFF #59396E #EEE6ED #E9E0E8 #FAF1F9 #CDC3CE #BA1A1A #FFFFFF #F4EBF3', '#161217 #E9E0E8 #CDC3CE #E0B8F6 #412356 #59396E #F4DAFF #2D282E #383339 #1E1A20 #4B454D #FFB4AB #690005 #221E24'],
};
const wallTheme = (id, dark) => ({ roles: Object.fromEntries(WALL_THEMES[id][dark ? 2 : 1].split(' ').map((c, i) => [WALL_ROLES[i], c])) });

// ---------- colour maths
const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
const hex = c => '#' + c.map(v => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('').toUpperCase();
const mix = (over, a, base) => { const o = rgb(over), b = rgb(base); return hex(o.map((v, i) => v * a + b[i] * (1 - a))); };
const rgba = (h, a) => `rgba(${rgb(h).join(',')},${+a.toFixed(3)})`;
const lum = h => { const [r, g, b] = rgb(h).map(v => (v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4); return 0.2126 * r + 0.7152 * g + 0.0722 * b; };
const contrast = (a, b) => { const x = lum(a), y = lum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
const onColor = h => contrast('#000000', h) >= contrast('#FFFFFF', h) ? '#000000' : '#FFFFFF';
const readableMix = (fg, bg, a) => { for (; a < 1; a += 0.04) { const c = mix(fg, a, bg); if (contrast(c, bg) >= 4.5) return c; } return fg; };
const readableOn = (c, bg, min) => { const end = onColor(bg); for (let i = 0; i <= 10; i++) { const x = mix(end, i / 10, c); if (contrast(x, bg) >= min) return x; } return end; };

// theme: one row of THEMES, or { roles } from the wallpaper. Names the app's ColorScheme role on each line that is not plain.
function scheme(s, dark, theme) {
  let c = theme.roles;
  if (!c) {
    const [, bg, ink, accent] = theme, high = mix(ink, 0.12, bg), card = mix(ink, (dark ? s.cardDark : s.cardLight) / 100, bg);
    const danger = readableOn(readableOn(dark ? '#FF6B6B' : '#C62828', card, 4.5), bg, 4.5);
    c = {
      bg, ink, accent, onAccent: onColor(accent), card, high, danger, onDanger: onColor(danger),
      ink2: readableMix(ink, high, dark ? 0.66 : 0.72), tonal: mix(accent, dark ? 0.22 : 0.16, bg), onTonal: ink, // primaryContainer
      sheet: dark ? mix(ink, 0.035, bg) : bg, line: mix(ink, 0.1, bg), bar: mix(ink, dark ? 0.055 : 0.04, bg), // surfaceContainer
    };
  }
  const pick = k => k === 'ink' ? [c.ink, c.bg] : k === 'tonal' ? [c.tonal, c.onTonal] : [c.accent, c.onAccent];
  const [cta, onCta] = pick(s.cta), [sel, onSel] = pick(s.sel);
  return { ...c, accentText: readableOn(readableOn(c.accent, c.card, 4.5), c.bg, 4.5), control: mix(c.ink, s.ctl / 100, c.bg), cta, onCta, sel, onSel, success: '#2FBF71', warning: '#FFB454', toast: c.ink, onToast: c.bg };
}

// ---------- shape and motion
const PILL = 40; // the slider's last step means fully round
const px = (v, h) => v >= PILL ? (h ? h / 2 : 999) : v;
const DUR = { press: 100, fast: 160, base: 240, slow: 320, sheet: 360 };
function springCurve(response, zeta) {
  const w = 2 * Math.PI / response, z = Math.min(zeta, 0.999), wd = w * Math.sqrt(1 - z * z);
  const at = t => 1 - Math.exp(-z * w * t) * (Math.cos(wd * t) + z * w / wd * Math.sin(wd * t));
  const settle = Math.min(1.6, Math.log(1 / 0.004) / (z * w)), n = 36;
  const pts = Array.from({ length: n + 1 }, (_, i) => i === n ? 1 : +at(settle * i / n).toFixed(4));
  return { ms: Math.round(settle * 1000), css: `linear(${pts.join(',')})`, stiffness: +(w * w).toFixed(1) };
}

const VARIANTS = ['btn2', 'iconBtn', 'chip', 'header', 'tabs', 'nav', 'navActive', 'fab', 'card', 'list', 'rowIcon', 'field', 'seg', 'switch', 'slider', 'progress', 'sheet', 'feed', 'motion'];

function cssVars(s, dark, theme) {
  const c = scheme(s, dark, theme), v = {};
  for (const [k, x] of Object.entries(c)) v['--' + k.replace(/[A-Z]/g, m => '-' + m.toLowerCase())] = x;
  v['--ctl-a'] = rgba(c.ink, s.ctl / 100); v['--ctl-a2'] = rgba(c.ink, s.ctl / 50); v['--line-a'] = rgba(c.ink, s.line / 100);
  v['--glass'] = rgba(c.bg, s.glass / 100); v['--blur'] = s.blur ? `blur(${s.blur}px) saturate(1.5)` : 'none';
  v['--sh1'] = `0 1px 3px rgba(0,0,0,${s.shadow / 200}), 0 6px 20px rgba(0,0,0,${s.shadow / 250})`;
  v['--sh2'] = `0 2px 6px rgba(0,0,0,${s.shadow / 150}), 0 14px 36px rgba(0,0,0,${s.shadow / 100})`;
  for (const r of Object.keys(ROLES)) {
    const g = p => s[`t.${r}.${p}`];
    v[`--${r}-f`] = fontCss(g('font') === 'display' ? s.displayFont : s.textFont);
    v[`--${r}-s`] = +(g('size') * s.typeScale).toFixed(2) + 'px'; v[`--${r}-w`] = g('weight'); v[`--${r}-l`] = g('lh'); v[`--${r}-k`] = g('ls') + 'px';
  }
  v['--caps'] = s.eyebrowCaps ? 'uppercase' : 'none'; v['--opsz'] = s.opsz ? 'auto' : 'none'; v['--text-f'] = fontCss(s.textFont);
  const field = Math.max(44, s.btnH);
  Object.assign(v, {
    '--r-tile': px(s.rTile) + 'px', '--r-card': s.rCard + 'px', '--r-field': px(s.rField, field) + 'px', '--r-search': px(s.rSearch, field) + 'px', '--r-btn': px(s.rBtn, s.btnH) + 'px', '--r-btn-sm': px(s.rBtn, s.btnSm) + 'px',
    '--r-chip': px(s.rChip, s.chipH) + 'px', '--r-sheet': Math.min(s.rSheet, 44) + 'px', '--r-toast': px(s.rToast, 48) + 'px', '--r-icon': px(s.rIcon, 34) + 'px',
    '--corner': s.smooth ? 'squircle' : 'round', '--c-btn': s.smooth && s.rBtn < PILL ? 'squircle' : 'round', '--c-chip': s.smooth && s.rChip < PILL ? 'squircle' : 'round', '--c-search': s.smooth && s.rSearch < PILL ? 'squircle' : 'round', '--c-field': s.smooth && s.rField < PILL ? 'squircle' : 'round',
    '--page': s.page + 'px', '--gap': s.gap + 'px', '--stack': s.stack + 'px', '--section': s.section + 'px', '--card-pad': s.cardPad + 'px', '--row-h': s.rowH + 'px',
    '--btn-h': s.btnH + 'px', '--btn-sm': s.btnSm + 'px', '--chip-h': s.chipH + 'px', '--field-h': field + 'px', '--ratio': s.ratio, '--cols': s.cols,
    '--icon-f': `"Material Symbols ${s.iconSet}"`, '--icon-w': s.iconWeight, '--icon-s': s.iconSize + 'px', '--icon-on': s.iconFill ? 1 : 0, '--press': s.press,
  });
  const sp = springCurve(s.response, s.damping), spring = s.motion === 'spring';
  v['--ease'] = spring ? sp.css : 'cubic-bezier(.23,1,.32,1)';
  for (const [k, ms] of Object.entries(DUR)) v['--d-' + k] = Math.round(spring && k !== 'press' ? sp.ms * (k === 'fast' ? 0.8 : 1) : ms * s.speed) + 'ms';
  return v;
}

// ---------- copy
function designTokens(s) {
  const tok = (v, d) => d ? { $value: v, $description: d } : { $value: v };
  const dim = v => tok(v >= PILL ? '999px' : v + 'px'), sp = springCurve(s.response, s.damping), k = s.speed;
  const ms = Object.fromEntries(Object.entries(DUR).map(([n, v]) => [n, tok(Math.round(v * k) + 'ms')]));
  return {
    color: {
      $description: 'Unchanged. Every colour comes from the active ColorScheme: prismColorScheme for the app themes, the phone scheme for Material You. Components name a role, never a colour.',
      'main-button': 'primary', 'selected-item': { ink: 'onSurface', tonal: 'primaryContainer', accent: 'primary' }[s.sel], 'bottom-bar': s.nav === 'dock' ? 'surfaceContainer' : 'surface', card: 'surfaceContainerHigh', field: s.field === 'strong' ? 'surfaceContainerHighest' : 'surfaceContainerHigh', 'control-percent-of-text': s.ctl, 'hairline-percent-of-text': s.line,
    },
    font: { $type: 'fontFamily', display: tok(s.displayFont), text: tok(s.textFont), ...(s.textFont === 'Google Sans Flex' ? { axes: { ROND: 100 } } : {}) },
    typography: { $type: 'typography', ...Object.fromEntries(Object.keys(ROLES).map(r => { const g = p => s[`t.${r}.${p}`]; return [r, tok({ fontFamily: `{font.${g('font')}}`, fontSize: +(g('size') * s.typeScale).toFixed(2) + 'px', fontWeight: g('weight'), lineHeight: g('lh'), letterSpacing: g('ls') + 'px' }, ROLES[r].join('. '))]; })) },
    'typography-rules': { 'eyebrow-uppercase': s.eyebrowCaps, 'optical-size-follows-font-size': s.opsz },
    space: { $type: 'dimension', page: dim2(s.page), 'wall-gap': dim2(s.gap), stack: dim2(s.stack), section: dim2(s.section), 'card-padding': dim2(s.cardPad) },
    radius: { $type: 'dimension', tile: dim2(s.rTile), card: dim2(s.rCard), field: dim(s.rField), search: dim(s.rSearch), button: dim(s.rBtn), chip: dim(s.rChip), sheet: tok(s.rSheet + 'px'), toast: dim(s.rToast), 'icon-tile': dim(s.rIcon), 'continuous-corners': tok(s.smooth) },
    size: { $type: 'dimension', button: dim2(s.btnH), 'button-compact': dim2(s.btnSm), chip: dim2(s.chipH), row: dim2(s.rowH), icon: dim2(s.iconSize) },
    icon: { set: `Material Symbols ${s.iconSet}`, weight: s.iconWeight, 'fill-when-selected': s.iconFill },
    glass: { 'blur-sigma': s.blur, 'opacity-percent': s.glass }, shadow: { 'strength-percent': s.shadow },
    motion: { style: s.motion, ...(s.motion === 'spring' ? { spring: { mass: 1, stiffness: sp.stiffness, 'damping-ratio': s.damping, response: s.response + 's' } } : { enter: 'cubic-bezier(.23,1,.32,1)', duration: ms }), 'press-scale': s.press, 'press-reshapes-button': s.morph },
    component: { ...Object.fromEntries(VARIANTS.filter(x => x !== 'motion').map(x => [COMPONENT_KEYS[x] || x, s[x]])), 'wall-ratio': s.ratio, 'wall-columns': s.cols, 'heart-on-tiles': s.heart },
  };
  function dim2(v) { return tok(v + 'px'); }
}
const COMPONENT_KEYS = { btn2: 'secondary-button', iconBtn: 'icon-button', navActive: 'nav-active', nav: 'bottom-bar', fab: 'create-button', rowIcon: 'row-icon', seg: 'segmented' };

const flat = (o, p = '') => Object.entries(o).flatMap(([k, v]) => k[0] === '$' && k !== '$value' ? [] : v && typeof v === 'object' ? flat(v, k === '$value' ? p : p ? `${p}.${k}` : k) : [[k === '$value' ? p : `${p}.${k}`, v]]);
function copyText(picks) {
  const s = settings(picks), before = Object.fromEntries(flat(designTokens(BASE))), after = flat(designTokens(s)), mine = changed(picks);
  const newFont = !FONTS[s.textFont].inApp;
  return [
    '# Prism Design System settings', '',
    'Style: Material You Expressive.', `Tweaks: ${mine.length ? '' : 'none, the style as it is.'}`,
    ...Object.keys(TWEAK).map(id => `- ${TWEAK[id].name}: ${option(id, picks)[1]}${mine.includes(id) ? ' (changed)' : ''}`),
    '', '## Colours stay as they are',
    `- Keep all ${THEMES.length} app themes, the user accent and the Material You theme that follows the wallpaper. Keep their ids, names, colours and shop items.`,
    '- Every component must read its colours from the active ColorScheme, so it looks right in each of those themes.',
    '', '## What to do with this',
    'Implement these settings in the Prism app as one design system:',
    '1. Put the tokens block below in `design/tokens.json`, the only hand-edited source. A build script generates the Dart tokens (and CSS tokens for the web). Nobody edits generated files.',
    '2. Give the system its own package with tokens, theme, foundation, painting and components folders, one component per file, one public import and golden tests. Start from the Prism* widgets that exist, and keep their names.',
    '3. Give the rules their own lint package: colours, type, radius, spacing and motion only from tokens; sheets, dialogs, toasts and buttons only from the system. Seed a baseline with today\'s violations that can only shrink.',
    '4. Move screens over feature by feature.',
    ...(newFont ? ['', `New font to bundle: ${s.textFont}. Open Font License. The full variable file is ${s.textFont === 'Roboto Flex' ? '1.8' : '3.9'} MB, so keep only the axes and letters the app needs. Confirm the added app size with the owner first.`] : []),
    '', 'Icons use weight 500. The icons Flutter ships have one weight, so this needs the Material Symbols variable font.',
    '', '## Before -> after', ...after.filter(([k, v]) => before[k] !== v).map(([k, v]) => `- ${k}: ${before[k] ?? 'none'} -> ${v}`),
    '', '## Tokens', '```json', JSON.stringify(designTokens(s), null, 2), '```',
    '', '## Page settings', '```json', JSON.stringify({ prismDesignSystem: 2, style: 'material-expressive', picks: Object.fromEntries(Object.keys(TWEAK).map(id => [id, option(id, picks)[0]])) }), '```', '',
  ].join('\n');
}
