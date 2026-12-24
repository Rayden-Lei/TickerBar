import { items } from './data.js';

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const isCalm = matchMedia('(prefers-reduced-motion: reduce)').matches;
const wait = (ms) => new Promise((done) => setTimeout(done, ms));

// ---------- 贯穿首屏的红线：外面一条，屏幕里同一条，位置对齐 ----------

/**
 * 红线经过的点，按屏幕的位置和大小来定：从左下升上来，从侧面进屏幕，在里面起伏时不碰底边，从右上角出去。
 * 要是只按首屏的宽高定，窗口一变，低谷就会掉到底座下面，看着像断了
 */
function route(w, { x, y, width, height }) {
  const at = (px, ratio) => [px, y + height * ratio], isBeside = x > 200;
  const start = isBeside
    ? [at(-0.03 * w, 1.3), at(x * 0.27, 1.15), at(x * 0.55, 1.2), at(x - 62, 0.93)]
    : [at(-0.05 * w, 0.9)];
  return [...start, at(x + width * 0.15, 0.7), at(x + width * 0.3, 0.79), at(x + width * 0.53, 0.36), at(x + width * 0.68, 0.46), at(x + width * 0.97, 0.06), at(1.06 * w, -0.2)];
}

/** 过所有点的平滑曲线 */
function curve(points) {
  return points.reduce((path, [x, y], i) => {
    if (i === 0) return `M${x} ${y}`;
    const a = points[i - 1], before = points[i - 2] ?? a, after = points[i + 1] ?? [x, y];
    return `${path}C${a[0] + (x - before[0]) / 6} ${a[1] + (y - before[1]) / 6} ${x - (after[0] - a[0]) / 6} ${y - (after[1] - a[1]) / 6} ${x} ${y}`;
  }, '');
}

function drawRibbon() {
  const hero = $('.hero'), screen = $('.screen'), box = hero.getBoundingClientRect(), inner = screen.getBoundingClientRect();
  const [w, h] = [box.width, box.height];
  const line = curve(route(w, { x: inner.left - box.left, y: inner.top - box.top, width: inner.width, height: inner.height })), stroke = Math.max(22, Math.min(44, w * 0.03));
  const draw = (svg, id, fade) => {
    svg.setAttribute('viewBox', `0 0 ${w} ${h}`);
    svg.style.width = `${w}px`; svg.style.height = `${h}px`;
    svg.innerHTML = `<defs>
      <linearGradient id="${id}-line" gradientUnits="userSpaceOnUse" x1="0" x2="${w}"><stop offset="0" stop-color="#ffa04a"/><stop offset=".55" stop-color="#f2403f"/><stop offset="1" stop-color="#e0245a"/></linearGradient>
      <linearGradient id="${id}-fill" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#ff4a4d" stop-opacity="${fade}"/><stop offset="1" stop-color="#ff4a4d" stop-opacity="0"/></linearGradient></defs>
      <path d="${line}V${h}H0Z" fill="url(#${id}-fill)"/><path class="stroke" pathLength="1" d="${line}" fill="none" stroke="url(#${id}-line)" stroke-width="${stroke}" stroke-linecap="round"/>`;
  };
  draw($('.hero > .ribbon'), 'out', 0.16);
  const inside = $('.ribbon.inside');
  draw(inside, 'in', 0.32);
  inside.style.left = `${box.left - inner.left}px`; inside.style.top = `${box.top - inner.top}px`;
}
new ResizeObserver(drawRibbon).observe($('.hero'));

// ---------- 菜单栏那一小条 ----------

let index = 0, isHidden = false, hasTouched = false;
const tickers = $$('.ticker');

function tickerHTML(item) {
  const trend = item.percent.startsWith('+') ? 'up' : 'down';
  return `<span class="row ${trend}"><span class="name">${item.name}</span>
    <svg viewBox="0 0 40 14" preserveAspectRatio="none" aria-hidden="true"><path d="${item.path}"/><path class="now" d="M${item.end[0]} ${item.end[1]}h0"/></svg>
    <span class="numbers"><span>${item.percent}</span><b>${item.price}</b></span></span>`;
}
const neutral = '<svg class="neutral" viewBox="0 0 18 22" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" d="M5.3 6h7.4a2.8 2.8 0 0 1 2.8 2.8v4.9a2.8 2.8 0 0 1-2.8 2.8H5.3a2.8 2.8 0 0 1-2.8-2.8V8.8A2.8 2.8 0 0 1 5.3 6ZM5.6 9.7h6.8M5.6 12.8h4"/></svg>';

/** step: 1 往上滑，-1 往下滑，0 不动 */
function showTicker(step = 0) {
  const item = items[index];
  for (const node of tickers) {
    node.classList.toggle('hidden-style', isHidden);
    const old = $('.row', node);
    if (isHidden) { node.innerHTML = neutral; continue; }
    if (!old || !step || isCalm) { node.innerHTML = tickerHTML(item); continue; }
    $$('.leaving', node).forEach((row) => row.remove());
    old.classList.add('leaving'); old.style.setProperty('--to', `${-step * 100}%`);
    node.insertAdjacentHTML('beforeend', tickerHTML(item));
    node.lastElementChild.style.setProperty('--from', `${step * 100}%`);
    node.lastElementChild.classList.add('entering');
    setTimeout(() => old.remove(), 420);
  }
  $('#ticker').setAttribute('aria-label', isHidden ? '已隐藏，点一下恢复' : `${item.name} ${item.price} ${item.percent}，点一下打开或收起面板`);
  $('#bubble img').src = `img/bubble-${item.code}.webp`;
}

let rotation;
function startRotation() {
  clearInterval(rotation);
  if (isCalm) return;
  rotation = setInterval(() => {
    // 和程序一样：气泡或面板开着时不换。没人碰过时照换，让人看见它在动
    if (document.hidden || isHidden || !$('#bubble').hidden || (hasTouched && isOpen())) return;
    step(1, false);
  }, 5000);
}
function step(offset, isManual = true) {
  if (isHidden) return;
  index = (index + offset + items.length) % items.length;
  showTicker(offset);
  if (isManual) startRotation();
}
function toggleHidden() {
  isHidden = !isHidden;
  if (isHidden) { closePanel(); hideBubble(); }
  showTicker();
}

// ---------- 面板：图片加可点的位置，坐标按 672 像素宽的原图量 ----------

const stocks = { '000001': '平安银行', '600519': '贵州茅台', '510300': '沪深300ETF', '300750': '宁德时代', '600036': '招商银行', '00700': '腾讯控股', AAPL: '苹果', NVDA: '英伟达' };
const mainland = ['000001', '600519', '510300', '300750', '600036'], abroad = ['00700', 'AAPL', 'NVDA'];
const toMainland = [30, 20, 100, 50, 'watch', 'A 股'], toGlobal = [130, 20, 104, 50, 'global', '全球'];
const rows = (codes, top) => codes.map((code, i) => [12, top + 96 * i, 648, 92, `${code}-min`, `打开${stocks[code]}`]);
const holdSpots = (next, label) => [toGlobal, [30, 522, 104, 50, 'watch', '自选'], [592, 520, 56, 54, next, label], [12, 692, 648, 102, '000001-min', '打开平安银行']];

const views = {
  watch: { height: 1140, alt: 'A 股页：三大指数、涨跌家数和自选股', spots: [toGlobal, [134, 522, 104, 50, 'hold', '持仓'], ...rows(mainland, 584)] },
  hold: { height: 1092, alt: '持仓页：今日盈亏、持仓盈亏、市值和买卖记录', spots: holdSpots('hold-masked', '隐藏金额') },
  'hold-masked': { height: 1092, alt: '持仓页，金额打码', spots: holdSpots('hold', '显示金额') },
  global: { height: 1080, alt: '全球页：港股美股指数走势、各国指数、黄金原油和港美股自选', spots: [toMainland, ...rows(abroad, 718)] },
};
for (const [code, name] of Object.entries(stocks)) {
  const back = [14, 20, 60, 54, 'back', '返回'];
  views[`${code}-min`] = { height: 912, alt: `${name}的分时图`, spots: [back, [134, 230, 104, 50, `${code}-day`, '日 K']] };
  views[`${code}-day`] = { height: 912, alt: `${name}的日 K 图`, spots: [back, [30, 230, 104, 50, `${code}-min`, '分时']] };
}

const loaded = new Map();
function load(name) {
  if (!loaded.has(name)) {
    const image = new Image();
    image.src = `img/${name}.webp`;
    loaded.set(name, image.decode().catch(() => loaded.delete(name)));
  }
  return loaded.get(name);
}

/** 让一个面板显示某一页。`only` 限定能去的页，给下面那个不能到处点的面板用 */
function mount(panel, first, only) {
  let home = 'watch', current = first, turn = 0;
  async function show(name, isFirst = false) {
    if (name === 'back') name = home;
    if (!name.includes('-min') && !name.includes('-day')) home = name;
    const mine = ++turn;
    if (!isFirst) await load(name);
    if (mine !== turn) return; // 连着点时只认最后一次
    current = name;
    const view = views[name], image = $('img', panel), spots = view.spots.filter((spot) => !only || only.includes(spot[4]));
    image.src = `img/${name}.webp`; image.height = view.height / 2; image.alt = view.alt;
    const label = document.activeElement?.closest('.spots') === $('.spots', panel) ? document.activeElement.dataset.key : null;
    $('.spots', panel).replaceChildren(...spots.map(([x, y, w, h, target, text]) => {
      const button = document.createElement('button');
      button.type = 'button'; button.dataset.key = `${x},${y}`; button.setAttribute('aria-label', text);
      button.style.cssText = `left:${x / 6.72}%;top:${y / view.height * 100}%;width:${w / 6.72}%;height:${h / view.height * 100}%`;
      button.addEventListener('click', () => { hasTouched = true; show(target); });
      button.addEventListener('pointerenter', () => load(target === 'back' ? home : target), { once: true });
      return button;
    }));
    // 用键盘操作时，换页后光标留在面板里
    if (label !== null) ($(`[data-key="${label}"]`, panel) ?? $('.spots button', panel))?.focus();
  }
  show(first, true);
  return { show, get current() { return current; } };
}

const panel = $('#panel'), bubble = $('#bubble'), ticker = $('#ticker');
const isOpen = () => !panel.classList.contains('closed');
function openPanel() { hideBubble(); panel.classList.remove('closed'); panel.inert = false; ticker.setAttribute('aria-expanded', 'true'); }
function closePanel() { panel.classList.add('closed'); panel.inert = true; ticker.setAttribute('aria-expanded', 'false'); }
function showBubble() { bubble.hidden = false; }
function hideBubble() { bubble.hidden = true; }

mount(panel, 'watch');
mount($('#hold'), 'hold-masked', ['hold', 'hold-masked']);

ticker.addEventListener('click', () => {
  hasTouched = true;
  if (isHidden) return toggleHidden();
  isOpen() ? closePanel() : openPanel();
});
let hoverTimer;
ticker.addEventListener('pointerenter', (event) => {
  if (event.pointerType === 'touch') return;
  hoverTimer = setTimeout(() => { if (!isOpen() && !isHidden) showBubble(); }, 200);
});
ticker.addEventListener('pointerleave', () => { clearTimeout(hoverTimer); hideBubble(); });

// ---------- 快捷键：和程序里的默认键一样 ----------

const acts = { previous: () => step(-1), next: () => step(1), hide: toggleHidden };
$$('.caps button').forEach((button) => button.addEventListener('click', () => { hasTouched = true; acts[button.dataset.act](); }));
addEventListener('keydown', (event) => {
  if (!event.ctrlKey || !event.altKey || event.metaKey) return;
  const act = { ArrowLeft: 'previous', ArrowRight: 'next', KeyH: 'hide' }[event.code];
  if (!act) return;
  event.preventDefault();
  hasTouched = true;
  acts[act]();
  const button = $(`.caps [data-act="${act}"]`);
  button.classList.add('pressed');
  setTimeout(() => button.classList.remove('pressed'), 160);
});

// ---------- 提醒 ----------

const alerts = [
  ['涨到某个价', '贵州茅台 1550.00', '涨到 1550.00', '到了就响，一天一次。'],
  ['跌到某个价', '贵州茅台 1500.00', '跌到 1500.00', '到了就响，一天一次。'],
  ['收盘低于', '平安银行 11.58', '收盘低于 11.60', '等收盘价出来才判断，盘中跌破不算。'],
  ['当天涨跌幅', '招商银行 44.25', '今天涨 3.07%', '涨和跌各算各的，一天各响一次。'],
  ['5 分钟急涨急跌', '宁德时代 214.10', '5 分钟涨 2.09%', '突然拉升或者跳水就响。响过后从那一刻重新算，再动这么多才会再响。'],
];
const options = $('.options');
function pickAlert(at, isUser = true) {
  const [, title, body, explain] = alerts[at], note = $('.note');
  $$('button', options).forEach((button, i) => { button.setAttribute('aria-checked', i === at); button.tabIndex = i === at ? 0 : -1; });
  $('.note-title').textContent = title; $('.note-body').textContent = body; $('.explain').textContent = explain;
  if (isUser && !isCalm) { note.classList.remove('arrive'); void note.offsetWidth; note.classList.add('arrive'); }
}
alerts.forEach(([name], i) => {
  const button = document.createElement('button');
  button.type = 'button'; button.role = 'radio'; button.textContent = name;
  button.addEventListener('click', () => pickAlert(i));
  options.append(button);
});
options.addEventListener('keydown', (event) => {
  const offset = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
  if (!offset || event.ctrlKey || event.altKey) return;
  event.preventDefault();
  const next = ($$('button', options).indexOf(document.activeElement) + offset + alerts.length) % alerts.length;
  pickAlert(next); $$('button', options)[next].focus();
});
pickAlert(4, false);

// ---------- 复制命令 ----------

$('.copy-code').addEventListener('click', async (event) => {
  const button = event.currentTarget;
  try { await navigator.clipboard.writeText($('.code code').textContent); button.textContent = '已复制'; }
  catch { button.textContent = '没复制上，请手动选中'; }
  setTimeout(() => { button.textContent = '复制'; }, 1800);
});

// ---------- 开场：抬头、停一下、点开 ----------

showTicker();
startRotation();
(async () => {
  if (isCalm) return;
  document.documentElement.classList.add('intro');
  setTimeout(() => document.documentElement.classList.remove('intro'), 1700); // 摘掉，不然改窗口大小时又画一遍
  closePanel();
  await Promise.all([wait(900), load('bubble-600519')]);
  if (hasTouched) return;
  showBubble();
  await wait(1500);
  if (hasTouched) return;
  openPanel();
})();
