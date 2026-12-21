#!/usr/bin/env node
// ui-gate.mjs - the browser half of the UI gate. Opens the running app in headless Chromium, looks at
// each route at a phone (390x844) and a desktop (1440x900) width plus a 320 px overflow probe, measures
// breakage, the generic-AI look and interface copy, saves screenshots, and writes gate.json + gate.md.
// Called by ui-gate.sh (which records the tree and the PASS/FAIL marker); it can also run on its own.
//
// Usage: node ui-gate.mjs --url http://localhost:5173 --out DIR [--routes /,/invoices] [--repo DIR]
//                         [--design .orchestrator/design.md] [--login e2e/ui-login.mjs]
//                         [--storage-state state.json] [--theme light|dark|both]
//
// Needs the `playwright`, `playwright-core` or `@playwright/test` package: it is looked up in the
// project (and apps/web, web, client, frontend), in ORCH_PLAYWRIGHT_DIR, next to this skill and in the
// global npm root. The browser is Playwright's Chromium, else the installed Chrome or Edge.
//
// Findings: FAIL (breakage, banned patterns, filler copy) or WARN (taste signals the reviewer weighs).
// A rule is waived for the whole app by an "Allow: rule-id, rule-id" line in design.md, or for one
// element (and what it contains) by data-orch-allow="rule-id" on it.
// Exit codes: 0 pass (warnings allowed), 4 at least one FAIL, 2 setup error (no Playwright, URL down).
import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const args = parseArgs(process.argv.slice(2));
if (args.help || !args.url || !args.out) {
  const head = fs.readFileSync(fileURLToPath(import.meta.url), 'utf8').split('\n').slice(1)
    .filter((l) => l.startsWith('//')).map((l) => l.replace(/^\/\/ ?/, ''));
  console.log(head.join('\n'));
  process.exit(args.help ? 0 : 2);
}
const repo = path.resolve(args.repo || '.');
const outDir = path.resolve(args.out);
const routes = (args.routes || '/').split(',').map((r) => r.trim()).filter(Boolean);
const themes = args.theme === 'both' ? ['light', 'dark'] : [args.theme === 'dark' ? 'dark' : 'light'];
const designFile = args.design ? path.resolve(repo, args.design) : path.join(repo, '.orchestrator/design.md');
const allowed = new Set();
if (fs.existsSync(designFile)) {
  for (const m of fs.readFileSync(designFile, 'utf8').matchAll(/^Allow:\s*(.+)$/gim)) {
    for (const id of m[1].split(/[,\s]+/)) if (id) allowed.add(id.trim());
  }
}

const VIEWS = [
  { name: 'phone', width: 390, height: 844, mobile: true },
  { name: 'desktop', width: 1440, height: 900, mobile: false },
];
const PROBE = { name: 'probe-320', width: 320, height: 700, mobile: true };

const pw = loadPlaywright();
if (!pw) {
  console.error('ui-gate: Playwright not found. Install it in the project (npm i -D playwright, then npx playwright install chromium)\n' +
    'or globally (npm i -g playwright), or point ORCH_PLAYWRIGHT_DIR at a folder whose node_modules has it.');
  process.exit(2);
}
const browser = await launch(pw.chromium);
if (!browser) { console.error('ui-gate: no Chromium, Chrome or Edge could be launched (npx playwright install chromium).'); process.exit(2); }

fs.mkdirSync(outDir, { recursive: true });
const findings = [];
const shots = [];
const add = (f) => { if (!allowed.has(f.rule)) findings.push(f); };

try {
  for (const theme of themes) {
    for (const view of [...VIEWS, PROBE]) {
      const context = await browser.newContext({
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: view.mobile ? 2 : 1,
        isMobile: view.mobile, hasTouch: view.mobile,
        colorScheme: theme,
        ...(args['storage-state'] ? { storageState: path.resolve(repo, args['storage-state']) } : {}),
      });
      const page = await context.newPage();
      const errors = [];
      // "Failed to load resource" carries no URL; failed responses are reported below with theirs.
      page.on('console', (m) => { if (m.type() === 'error' && !/^Failed to load resource/.test(m.text())) errors.push(m.text().slice(0, 200)); });
      page.on('response', (r) => {
        const u = r.url();
        if (r.status() >= 400 && !/\/favicon\.ico$|\/apple-touch-icon/.test(u)) errors.push(`HTTP ${r.status()} ${u.replace(args.url, '').slice(0, 120)}`);
      });
      page.on('pageerror', (e) => errors.push(String(e.message || e).slice(0, 200)));
      if (args.login) {
        const mod = await import(pathToFileURL(path.resolve(repo, args.login)).href);
        await (mod.default || mod.login)(page, { baseUrl: args.url });
      }
      for (const route of routes) {
        const url = new URL(route, args.url).href;
        errors.length = 0;
        try {
          await page.goto(url, { waitUntil: 'networkidle', timeout: 30000 });
        } catch (e) {
          try { await page.goto(url, { waitUntil: 'load', timeout: 30000 }); } catch (e2) {
            if (view === VIEWS[0] && route === routes[0]) { console.error(`ui-gate: cannot open ${url}: ${e2.message.split('\n')[0]}`); process.exit(2); }
            add({ level: 'FAIL', rule: 'unreachable', route, view: view.name, theme, detail: e2.message.split('\n')[0] });
            continue;
          }
        }
        await page.evaluate(() => document.fonts && document.fonts.ready).catch(() => {});
        await page.waitForTimeout(400);
        const where = { route, view: view.name, theme };

        if (view === PROBE) {
          const ov = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
          if (ov > 1) add({ level: 'FAIL', rule: 'overflow', ...where, detail: `page scrolls sideways by ${ov}px at 320px` });
          continue;
        }

        const slug = (route === '/' ? 'home' : route.replace(/^\/|\/$/g, '').replace(/[^\w-]+/g, '-')) + `-${view.width}` + (themes.length > 1 ? `-${theme}` : '');
        const file = path.join(outDir, `${slug}.png`);
        await page.screenshot({ path: file, fullPage: true });
        shots.push(path.relative(repo, file));

        const m = await page.evaluate(measure, { mobile: view.mobile });
        for (const f of m) add({ ...f, ...where });
        for (const e of [...new Set(errors)]) add({ level: 'FAIL', rule: 'console-error', ...where, detail: e });

        const focus = await checkFocus(page);
        if (focus) add({ ...focus, ...where });

        if (view === VIEWS[1] && theme === themes[0]) {
          await page.emulateMedia({ reducedMotion: 'reduce' });
          await page.reload({ waitUntil: 'load' }).catch(() => {});
          await page.waitForTimeout(400);
          const loops = await page.evaluate(() => document.getAnimations()
            .filter((a) => a.playState === 'running' && a.effect && a.effect.getComputedTiming().iterations === Infinity
              && !(a.effect.target && a.effect.target.closest && a.effect.target.closest('[aria-busy="true"],[role="progressbar"]')))
            .length);
          if (loops) add({ level: 'WARN', rule: 'reduced-motion', ...where, detail: `${loops} looping animation(s) keep running with reduced motion on` });
          await page.emulateMedia({ reducedMotion: 'no-preference' });
        }
      }
      await context.close();
    }
  }
} finally {
  await browser.close();
}

// One line per rule and place; repeated hits collapse into a count.
const merged = new Map();
for (const f of findings) {
  const k = [f.level, f.rule, f.route, f.view, f.theme, f.detail].join('|');
  merged.set(k, f);
}
const list = [...merged.values()].sort((a, b) => (a.level === b.level ? a.rule.localeCompare(b.rule) : a.level === 'FAIL' ? -1 : 1));
const fails = list.filter((f) => f.level === 'FAIL').length;
const warns = list.length - fails;
const result = fails ? 'FAIL' : 'PASS';
const report = { result, url: args.url, routes, themes, allowed: [...allowed], screenshots: shots, findings: list };
fs.writeFileSync(path.join(outDir, 'gate.json'), JSON.stringify(report, null, 2));
const md = [
  `# UI gate: ${result} (${fails} fail, ${warns} warn)`,
  '',
  `URL: ${args.url}  Routes: ${routes.join(', ')}  Themes: ${themes.join(', ')}`,
  allowed.size ? `Allowed by design.md: ${[...allowed].join(', ')}` : '',
  '',
  '## Screenshots',
  ...shots.map((s) => `- ${s}`),
  '',
  '## Findings',
  ...(list.length ? list.map((f) => `- ${f.level} ${f.rule} [${f.route} ${f.view}${themes.length > 1 ? ' ' + f.theme : ''}] ${f.detail}${f.where ? ` (${f.where})` : ''}`) : ['None.']),
  '',
  'Rules and fixes: references/ui-quality.md (§8 lists every gate rule). FAIL blocks the task; WARN is for the reviewer to weigh.',
].filter((l, i, a) => !(l === '' && a[i - 1] === '')).join('\n');
fs.writeFileSync(path.join(outDir, 'gate.md'), md + '\n');
console.log(md);
console.log(`\nUI GATE: ${result} (${fails} fail, ${warns} warn) ${path.join(outDir, 'gate.md')}`);
process.exit(fails ? 4 : 0);

// ---------------------------------------------------------------------------------------------------

// Runs inside the page. Returns findings without route/view (added by the caller).
function measure({ mobile }) {
  const out = [];
  const W = window.innerWidth, H = window.innerHeight;
  const cv = document.createElement('canvas'); cv.width = cv.height = 1;
  const cx = cv.getContext('2d', { willReadFrequently: true });
  const cache = new Map();
  const rgba = (s) => {
    if (!s || s === 'none' || s === 'transparent') return [0, 0, 0, 0];
    if (cache.has(s)) return cache.get(s);
    cx.clearRect(0, 0, 1, 1); cx.fillStyle = '#000'; cx.fillStyle = s; cx.fillRect(0, 0, 1, 1);
    const d = cx.getImageData(0, 0, 1, 1).data;
    // fillRect composites over transparent: recover the alpha from the canvas, the colour un-premultiplied
    const v = [d[0], d[1], d[2], d[3] / 255];
    cache.set(s, v); return v;
  };
  const lum = ([r, g, b]) => {
    const c = [r, g, b].map((x) => { x /= 255; return x <= 0.03928 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4; });
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
  };
  const ratio = (a, b) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
  const blend = (top, bot) => { const a = top[3]; return [0, 1, 2].map((i) => top[i] * a + bot[i] * (1 - a)).concat(1); };
  const visible = (e) => {
    if (e.checkVisibility && !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
    const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0;
  };
  const waived = (e, rule) => { const w = e.closest && e.closest('[data-orch-allow]'); return !!w && w.getAttribute('data-orch-allow').split(/[\s,]+/).includes(rule); };
  const sel = (e) => {
    const parts = [];
    for (let n = e; n && n.nodeType === 1 && n !== document.body && parts.length < 3; n = n.parentElement) {
      if (n.id) { parts.unshift(`${n.tagName.toLowerCase()}#${n.id}`); break; }
      const cls = [...n.classList].filter((c) => /^[\w-]+$/.test(c)).slice(0, 2);
      parts.unshift(n.tagName.toLowerCase() + cls.map((c) => '.' + c).join(''));
    }
    return parts.join(' > ');
  };
  const text = (e) => (e.innerText || e.textContent || '').replace(/\s+/g, ' ').trim();
  const hit = (level, rule, detail, el) => { if (el && waived(el, rule)) return; out.push({ level, rule, detail, where: el ? sel(el) : undefined }); };
  const bgOf = (e) => {
    const stack = [];
    for (let n = e; n; n = n.parentElement) {
      const cs = getComputedStyle(n);
      if (cs.backgroundImage && cs.backgroundImage !== 'none') return null;   // picture or gradient: unknown
      const c = rgba(cs.backgroundColor);
      if (c[3] > 0) { stack.push(c); if (c[3] >= 1) break; }
    }
    let base = [255, 255, 255, 1];
    for (let i = stack.length - 1; i >= 0; i--) base = blend(stack[i], base);
    return base;
  };

  // --- breakage --------------------------------------------------------------------------------
  const ov = document.documentElement.scrollWidth - W;
  if (ov > 1) hit('FAIL', 'overflow', `page scrolls sideways by ${ov}px`);

  for (const img of document.images) {
    if (visible(img) && img.complete && img.naturalWidth === 0) hit('FAIL', 'broken-image', img.getAttribute('src') || '(no src)', img);
  }

  // text elements: parents of non-empty text nodes
  const textEls = new Set();
  const tw = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, { acceptNode: (n) => n.nodeValue.trim() ? 1 : 3 });
  while (tw.nextNode()) { const p = tw.currentNode.parentElement; if (p && !p.closest('script,style,noscript,svg,[aria-hidden="true"]')) textEls.add(p); }
  const shown = [...textEls].filter(visible);

  let lowContrast = 0, worst = null;
  const sizes = new Set(), weights = new Set(), families = new Set();
  let centered = 0, blocks = 0, cut = 0, cutEl = null;
  for (const e of shown) {
    const cs = getComputedStyle(e);
    const px = parseFloat(cs.fontSize);
    sizes.add(Math.round(px)); weights.add(cs.fontWeight); families.add(cs.fontFamily.split(',')[0].replace(/["']/g, '').trim().toLowerCase());
    const bg = bgOf(e);
    if (bg && !e.closest('[disabled],[aria-disabled="true"]')) {
      const fg = blend(rgba(cs.color), bg);
      const large = px >= 24 || (px >= 18.66 && parseInt(cs.fontWeight, 10) >= 700);
      const r = ratio(fg, bg);
      if (r < (large ? 3 : 4.5) && !waived(e, 'contrast')) { lowContrast++; if (!worst || r < worst.r) worst = { r, e }; }
    }
    if (text(e).length > 40 && (cs.display === 'block' || cs.display === 'flex')) { blocks++; if (cs.textAlign === 'center') centered++; }
    if (e.scrollWidth > e.clientWidth + 1 && cs.overflow !== 'visible' && cs.overflowX !== 'auto' && cs.overflowX !== 'scroll' && cs.textOverflow !== 'ellipsis' && !waived(e, 'cut-text')) { cut++; cutEl = cutEl || e; }
  }
  if (lowContrast) hit('FAIL', 'contrast', `${lowContrast} text element(s) under AA; worst ${worst.r.toFixed(2)}:1 "${text(worst.e).slice(0, 40)}"`, worst.e);
  if (cut) hit('WARN', 'cut-text', `${cut} element(s) clip their text without an ellipsis`, cutEl);

  // --- touch and inputs (phone) ----------------------------------------------------------------
  if (mobile) {
    let small = 0, smallEl = null, tiny = 0;
    for (const e of document.querySelectorAll('button, a[href], input:not([type=hidden]), select, textarea, summary, [role=button], [role=tab], [role=menuitem], [role=checkbox], [role=switch]')) {
      if (!visible(e) || waived(e, 'tap-size')) continue;
      if (e.tagName === 'A' && e.closest('p, li, td') && text(e.closest('p, li, td')).length > text(e).length + 10) continue;   // inline link in prose
      const t = (e.tagName === 'INPUT' && /^(checkbox|radio)$/.test(e.type) && e.labels && e.labels[0]) ? e.labels[0] : e;
      const r = t.getBoundingClientRect();
      if (r.width < 24 || r.height < 24) tiny++;
      else if (r.width < 44 || r.height < 44) { small++; smallEl = smallEl || e; }
    }
    if (tiny) hit('FAIL', 'tap-size', `${tiny} control(s) under 24px`);
    if (small) hit('FAIL', 'tap-size', `${small} control(s) under 44px on a phone`, smallEl);
    for (const e of document.querySelectorAll('input:not([type=hidden]):not([type=checkbox]):not([type=radio]), select, textarea')) {
      if (visible(e) && parseFloat(getComputedStyle(e).fontSize) < 16) { hit('FAIL', 'input-zoom', 'input font under 16px (iOS zooms on focus)', e); break; }
    }
  }

  // --- the generic-AI look ---------------------------------------------------------------------
  const all = [...document.body.querySelectorAll('*')].filter((e) => !e.closest('svg,canvas,video,iframe'));
  let gradArea = 0, gradEl = null;
  const radii = new Set(), hues = new Set();
  const boxed = [];
  for (const e of all) {
    const cs = getComputedStyle(e);
    if ((cs.backgroundClip === 'text' || cs.webkitBackgroundClip === 'text') && text(e)) hit('FAIL', 'gradient-text', `"${text(e).slice(0, 40)}"`, e);
    if (/gradient\(/.test(cs.backgroundImage) && visible(e) && !waived(e, 'decor-gradient')) {
      const r = e.getBoundingClientRect(); const a = Math.max(0, Math.min(r.right, W) - Math.max(r.left, 0)) * Math.max(0, Math.min(r.bottom, H) - Math.max(r.top, 0));
      if (a > gradArea) { gradArea = a; gradEl = e; }
    }
    if (!visible(e)) continue;
    const rad = cs.borderTopLeftRadius;
    const r = e.getBoundingClientRect();
    if (rad && rad !== '0px' && !rad.includes('%') && parseFloat(rad) < Math.min(r.width, r.height) / 2 - 1) radii.add(Math.round(parseFloat(rad)));
    for (const c of [cs.color, cs.backgroundColor, cs.borderTopWidth !== '0px' ? cs.borderTopColor : null]) {
      if (!c) continue;
      const [R, G, B, A] = rgba(c); if (A < 0.3) continue;
      const mx = Math.max(R, G, B) / 255, mn = Math.min(R, G, B) / 255, l = (mx + mn) / 2, d = mx - mn;
      const s = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1));
      if (s < 0.25 || l < 0.12 || l > 0.94) continue;   // neutrals
      let h; const rr = R / 255, gg = G / 255, bb = B / 255;
      if (mx === rr) h = ((gg - bb) / d) % 6; else if (mx === gg) h = (bb - rr) / d + 2; else h = (rr - gg) / d + 4;
      hues.add(Math.round(((h * 60 + 360) % 360) / 30));   // 12 buckets of 30 degrees
    }
    const hasBorder = parseFloat(cs.borderTopWidth) > 0 && parseFloat(cs.borderLeftWidth) > 0;
    const hasShadow = cs.boxShadow && cs.boxShadow !== 'none';
    const hasBg = rgba(cs.backgroundColor)[3] > 0;
    if ((hasBorder || hasShadow) && hasBg && parseFloat(rad) >= 4 && r.width >= 120 && r.height >= 60 && !/^(BUTTON|INPUT|SELECT|TEXTAREA|A)$/.test(e.tagName) && !e.closest('dialog,[role=dialog],[role=menu],[role=listbox]')) {
      boxed.push({ e, hasShadow, big: parseFloat(rad) >= 16 });
    }
  }
  if (gradArea > W * H * 0.15) hit('FAIL', 'decor-gradient', `a gradient covers ${Math.round(gradArea / (W * H) * 100)}% of the screen`, gradEl);
  if (radii.size > 3) hit('WARN', 'radius-variety', `${radii.size} different corner radii (${[...radii].sort((a, b) => a - b).join(', ')} px); the design has one`);
  if (hues.size > 4) hit('WARN', 'colour-variety', `${hues.size} hue families in use; one accent plus status colours is the budget`);
  const sizeList = [...sizes].filter((s) => s > 0);
  if (sizeList.length > 6) hit('WARN', 'type-sizes', `${sizeList.length} font sizes (${sizeList.sort((a, b) => a - b).join(', ')} px)`);
  if (weights.size > 3) hit('WARN', 'type-weights', `${weights.size} font weights (${[...weights].join(', ')})`);
  if (families.size > 2) hit('WARN', 'type-families', `${families.size} font families (${[...families].join(', ')})`);
  if (!mobile && blocks >= 4 && centered / blocks > 0.6) hit('WARN', 'centered', `${centered} of ${blocks} text blocks are centred`);

  const nested = boxed.filter((b) => boxed.some((o) => o.e !== b.e && o.e.contains(b.e)));
  if (nested.length) hit('WARN', 'card-in-card', `${nested.length} boxed card(s) inside another card`, nested[0].e);
  if (boxed.length >= 4 && boxed.filter((b) => b.hasShadow).length / boxed.length > 0.6) hit('WARN', 'shadow-everywhere', `${boxed.filter((b) => b.hasShadow).length} of ${boxed.length} cards carry a shadow; shadows are for overlays`);
  if (boxed.length >= 4 && boxed.filter((b) => b.big).length / boxed.length > 0.6) hit('WARN', 'big-radius', 'most cards use a 16px+ radius');

  // three or more sibling cards, each led by a small round tinted icon badge: the feature grid
  const parents = new Map();
  for (const b of boxed) { const p = b.e.parentElement; if (p) parents.set(p, (parents.get(p) || []).concat(b.e)); }
  for (const [p, kids] of parents) {
    if (kids.length < 3) continue;
    const badged = kids.filter((k) => [...k.querySelectorAll('div,span')].some((d) => {
      const r = d.getBoundingClientRect(); const cs = getComputedStyle(d);
      return r.width >= 28 && r.width <= 72 && Math.abs(r.width - r.height) < 4 && parseFloat(cs.borderTopLeftRadius) >= r.width / 2 - 1
        && rgba(cs.backgroundColor)[3] > 0 && d.querySelector('svg,img');
    }));
    if (badged.length >= 3) { hit('FAIL', 'icon-badge-grid', `${badged.length} cards each led by an icon in a tinted circle`, p); break; }
  }

  // small uppercase tracked label right above a heading (eyebrow)
  for (const h of document.querySelectorAll('h1,h2,h3')) {
    const prev = h.previousElementSibling; if (!prev || !visible(prev)) continue;
    const cs = getComputedStyle(prev);
    if (cs.textTransform === 'uppercase' && parseFloat(cs.letterSpacing) > 0.5 && parseFloat(cs.fontSize) <= 14 && text(prev).length < 40) { hit('WARN', 'eyebrow', `"${text(prev)}" above "${text(h).slice(0, 30)}"`, prev); break; }
  }

  // --- copy ------------------------------------------------------------------------------------
  const emoji = /(?![©®™])\p{Extended_Pictographic}/u;
  for (const e of document.querySelectorAll('h1,h2,h3,h4,button,[role=button],label,th,nav a')) {
    if (visible(e) && emoji.test(text(e))) { hit('FAIL', 'emoji-ui', `"${text(e).slice(0, 40)}"`, e); break; }
  }
  const body = shown.map(text).join('\n');
  const tells = [
    ['FAIL', 'copy-filler', /\b(welcome back|streamline (your|the)|unlock (the|your)|supercharge|seamless(ly)?|effortless(ly)?|empower(s|ing)? you|elevate your|revolutioni[sz]e|next-level|game[- ]chang|cutting[- ]edge|all-in-one|at your fingertips|take .{1,20} to the next level)\b/i],
    ['FAIL', 'copy-placeholder', /\b(lorem ipsum|dolor sit amet|john doe|jane doe|acme (corp|inc)|foo ?bar|test test|asdf|placeholder text|todo:)\b/i],
    ['WARN', 'copy-oops', /\b(oops|whoops|uh[- ]oh)\b|something went wrong[.!]?\s*$/im],
    ['WARN', 'copy-proof-figure', /\b\d+(\.\d+)?[kKmM]\+|\b\d+x (faster|better|more)\b|\b99\.9+ ?%/],
    ['WARN', 'copy-process-talk', /\b(here you can|this (page|section) (shows|lets)|below,? you('|’)ll find|let('|’)s get started)\b/i],
  ];
  for (const [level, rule, re] of tells) { const m = body.match(re); if (m) hit(level, rule, `"${m[0]}"`); }
  if ((body.match(/!/g) || []).length > 1) hit('WARN', 'copy-exclaim', `${(body.match(/!/g) || []).length} exclamation marks on one screen`);
  for (const b of document.querySelectorAll('button, [role=button], input[type=submit]')) {
    if (!visible(b)) continue;
    const t = (b.value || text(b)).trim();
    if (/^(submit|ok|okay|click here|go|yes|no)$/i.test(t)) { hit('WARN', 'copy-vague-button', `"${t}": name the action and its object`, b); break; }
    const words = t.split(/\s+/).filter((w) => /^[A-Za-z]{3,}$/.test(w));
    if (words.length >= 2 && words.every((w) => /^[A-Z][a-z]/.test(w))) { hit('WARN', 'copy-title-case', `"${t}": use sentence case`, b); break; }
  }
  return out;
}

async function checkFocus(page) {
  await page.evaluate(() => { document.activeElement && document.activeElement.blur && document.activeElement.blur(); window.scrollTo(0, 0); });
  let seen = 0;
  for (let i = 0; i < 12; i++) {
    await page.keyboard.press('Tab');
    const r = await page.evaluate(() => {
      const e = document.activeElement;
      if (!e || e === document.body) return null;
      const cs = getComputedStyle(e);
      const ring = (cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0) || (cs.boxShadow && cs.boxShadow !== 'none');
      const w = e.closest('[data-orch-allow]');
      const ok = ring || (w && w.getAttribute('data-orch-allow').includes('focus'));
      return { ok, what: `${e.tagName.toLowerCase()} "${(e.innerText || e.getAttribute('aria-label') || '').trim().slice(0, 30)}"` };
    });
    if (!r) continue;
    seen++;
    if (!r.ok) return { level: 'FAIL', rule: 'focus-visible', detail: `no visible focus indicator on ${r.what}` };
  }
  return null;
}

function parseArgs(a) {
  const o = {};
  for (let i = 0; i < a.length; i++) {
    if (a[i] === '-h' || a[i] === '--help') o.help = true;
    else if (a[i].startsWith('--')) { const k = a[i].slice(2); o[k] = a[i + 1] && !a[i + 1].startsWith('--') ? a[++i] : true; }
  }
  return o;
}

function loadPlaywright() {
  const dirs = [process.env.ORCH_PLAYWRIGHT_DIR, repo, ...['apps/web', 'web', 'client', 'frontend'].map((d) => path.join(repo, d)), path.resolve(here, '..')];
  try { dirs.push(execSync('npm root -g', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim()); } catch {}
  for (const d of dirs.filter(Boolean)) {
    const req = createRequire(path.join(d, 'noop.js'));
    for (const name of ['playwright', 'playwright-core', '@playwright/test']) {
      try { const m = req(name); if (m && m.chromium) return m; } catch {}
      try { const m = req(path.join(d, name)); if (m && m.chromium) return m; } catch {}   // d is a global node_modules root
    }
  }
  return null;
}

async function launch(chromium) {
  for (const opts of [{}, { channel: 'chrome' }, { channel: 'msedge' }]) {
    try { return await chromium.launch({ headless: true, ...opts }); } catch {}
  }
  return null;
}
