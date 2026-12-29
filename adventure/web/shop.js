// Shop panel, bag (items, chosen ball, wardrobe) and effect timers in the HUD. Icons are SVG drawn
// in code. The rules are in shop.py; this module displays them and sends actions back.
import { tr, idOf } from './i18n.js'
import { speakerColor } from './speakers.js'
import { gearIcon } from './gear_art.js'
import * as pad from './pad.js'
import { tabKeys } from './field/menu.js'

const $ = id => document.getElementById(id)
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])

// Small silhouettes, recognisable at the scale of field sprites.
const ICONS = {
  balls: '<circle cx="12" cy="12" r="10" fill="#fff3d6"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#fa6655"/><circle cx="12" cy="12" r="3" fill="#fff5cd"/>',
  bait: '<path d="M15 2v13a6 6 0 1 1-12 0l4 3" fill="none" stroke="#addde7"/><circle cx="15" cy="9" r="5" fill="#ec945e"/><path d="M12 6l6 6m-6 0 6-6" stroke="#ffdc86"/>',
  bread: '<path d="M2 14Q5 3 18 4Q26 7 20 15Q16 21 5 20Q1 19 2 14" fill="#e49140"/><path d="M6 9l3 4m1-7 3 4m1-5 3 3" stroke="#ffe698"/>',
  lunch: '<path d="M2 9h20v12H2Z" fill="#a8452f" stroke="#ffcf96" stroke-width="1.3"/><path d="M4 11h7v8H4Z" fill="#fff4dc" stroke="none"/><path d="M13 11h7v8h-7Z" fill="#8fb45c" stroke="none"/><path d="M16.5 12l1 2 2-.4-1.2 1.7 1 1.7-2.1-.2-.7 1.6-.7-1.6-2.1.2 1-1.7-1.2-1.7 2 .4Z" fill="#ef8a3c" stroke="none"/><path d="M2 7.5V6Q12-.5 22 6v1.5Z" fill="#e8855a" stroke="#ffcf96" stroke-width="1.3"/>',
  skewer: '<path d="M4 21 20 4" fill="none" stroke="#e8c68c" stroke-width="2.4"/><path d="M4.5 13.5l4-4 5 5-4 4Z" fill="#9b4a22"/><path d="M9 9.5l3-3 5 5-3 3Z" fill="#7fae4e"/><path d="M12.5 6l3.5-3.5 5 5-3.5 3.5Z" fill="#c46c34"/><path d="M7 13.5l2 2m6-9.5 2 2" stroke="#ffd08a" stroke-width="1.4"/>',
  ball_feather: '<circle cx="12" cy="12" r="10" fill="#e9fbf4"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#2fb59a"/><path d="M7 7q5-5 10 0" fill="none" stroke="#bff7e4"/><circle cx="12" cy="12" r="3" fill="#effff8"/>',
  ball_night: '<circle cx="12" cy="12" r="10" fill="#dfe6ff"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#283e86"/><path d="M15 4a4 4 0 1 0 3 6a3 3 0 1 1-3-6Z" fill="#ffe680" stroke="none"/><circle cx="12" cy="12" r="3" fill="#f2f5ff"/>',
  ball_dream: '<circle cx="12" cy="12" r="10" fill="#fbeefe"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#a67ad8"/><path d="M8 5h4l-4 4h4" fill="none" stroke="#fff3ff" stroke-width="1.6"/><circle cx="12" cy="12" r="3" fill="#fff6ff"/>',
  ball_crown: '<circle cx="12" cy="12" r="10" fill="#fff6dc"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#e6a51c"/><path d="M7 9l1-4 2.5 2.5L12 4l1.5 3.5L16 5l1 4Z" fill="#fff1a0" stroke-width="1.4"/><circle cx="12" cy="12" r="3" fill="#fffbe6"/>',
  snack: '<path d="M5 6h14l-2 15H7Z" fill="#c98a4b"/><path d="M5 6l2-3h10l2 3" fill="#e3b06f"/><circle cx="10" cy="13" r="2.4" fill="#f06b4f"/><circle cx="14.5" cy="16" r="2.2" fill="#ffbe4d"/>',
  charm: '<path d="M8 6q4 3 8 0l2 4q2 11-6 11T6 10Z" fill="#6aa86b"/><path d="M8 6q4-4 8 0" fill="none" stroke="#f1d27a"/><path d="M10 13l2 2 2-2" fill="none" stroke="#e8ffd9"/>',
  lure: '<path d="M11 22V10h2v12" fill="#9c6a3f"/><circle cx="12" cy="9" r="2" fill="#ffd36b"/><path d="M12 7q-3-2 0-4t0-3M13 6q3-2 1-4" fill="none" stroke="#e6d8ff" stroke-width="1.4"/><path d="M6 22h12" stroke="#5c4a3a"/>',
  compass: '<circle cx="12" cy="12" r="10" fill="#d9b56a"/><circle cx="12" cy="12" r="7" fill="#fff6dc"/><path d="M12 6l2 6-2 6-2-6Z" fill="#e04b3f" stroke-width="1.2"/><path d="M12 12l2 0-2 6-2-6Z" fill="#3a5f8a" stroke="none"/>',
  salve: '<path d="M9 2h6v4l3 4v10q0 2-2 2H8q-2 0-2-2V10l3-4Z" fill="#e9f8f4"/><path d="M6 13h12v7q0 2-2 2H8q-2 0-2-2Z" fill="#57b79c"/><path d="M12 14v6m-3-3h6" stroke="#fff"/>',
  tonic: '<path d="M12 3q9 9 8 14q-1 4-8 4t-8-4q-1-5 8-14Z" fill="#fffaf0"/><path d="M5 15h14v3q-2 3-7 3t-7-3Z" fill="#253b3a"/><circle cx="12" cy="11" r="1.6" fill="#e8564a" stroke="none"/>',
}
// Outfit icons: a small garment in the colours used by art.js.
const OUTFIT_COLORS = {
  trainer: ['#d8434a', '#f2f0e6'], fisher: ['#e6b229', '#386076'], baker: ['#f4f1e8', '#7d5d48'],
  elf: ['#4f8f4e', '#ffe08a'], assassin: ['#35364a', '#c8323f'], priest: ['#f1f0fa', '#f2bf4a'], pirate: ['#3a4686', '#ffcf5a'], robot: ['#9db5c1', '#ff9f43'], fox: ['#dc4a54', '#fff0dc'], rabbit: ['#f4eefa', '#ff9fbe'],
  frog: ['#74c456', '#ffe066'], dragon: ['#d9573f', '#ffd97a'], cat_hoodie: ['#5f668a', '#ffb0c4'], snow: ['#a6cdea', '#ffffff'], star_gown: ['#5560c4', '#ffe28a'], peach_robe: ['#a9e0cc', '#ff9db4'], prince: ['#f2f1f6', '#f8c955'],
  rose_dress:['#dc6793','#fff1dc'],blue_dress:['#5884c8','#d9f1ff'],green_dress:['#6a9e65','#dced9c'],purple_dress:['#8b61ac','#efd1ed'],gold_armor:['#ce9c43','#9f4147'],wizard: ['#52358a', '#f5c94a'], explorer: ['#ad9459', '#5c874a'], knight: ['#a6b0bf', '#c43f3a'], festival: ['#314597', '#ee7aa0'],
}
function outfitIcon(key) {
  const [a, b] = OUTFIT_COLORS[key] || ['#999', '#666']
  const drawn = gearIcon(key)
  if (drawn) return drawn
  if(key.endsWith('_dress'))return '<path d="M8 3h8l-1 7 6 12H3l6-12Z" fill="'+a+'"/><path d="M8 10h8M6 18h12" stroke="'+b+'"/>'
  return '<path d="M8 3l-6 4 3 4 2-1v11h10V10l2 1 3-4-6-4q-2 3-4 3t-4-3Z" fill="' + a + '"/><path d="M11 9h2v11h-2Z" fill="' + b + '" stroke="none"/>'
}
export function itemIcon(key, index) {
  const body = ICONS[key] || (index?.outfits?.[key] || OUTFIT_COLORS[key] ? outfitIcon(key) : ICONS.balls)
  return '<svg aria-hidden="true" class="itemIcon" viewBox="0 0 24 24" stroke="#17282e" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">' + body + '</svg>'
}

const BALLS = ['balls', 'ball_feather', 'ball_night', 'ball_dream', 'ball_crown']
const TIMED = ['charm', 'compass', 'tonic', 'salve', 'lure']
const LABEL = { charm: tr('挂上'), compass: tr('打开'), tonic: tr('吃一个'), salve: tr('抹一点'), lure: tr('点燃') }
const EFFECT = { sprint: ['bread', tr('快步')], charm: ['charm', tr('香囊')], compass: ['compass', tr('罗盘')], tonic: ['tonic', tr('斗志')], salve: ['salve', tr('伤药')], lure: ['lure', tr('月光香')] }
const clock = s => Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0')
const effectsOf = a => Object.fromEntries((a.effects || []).map(([k, s]) => [k, s]))

// ---- Shop ----
// A shop opens with the cursor on "back", so buying takes a step to the item first. The presses that led through
// the talk do nothing at all, neither buy nor leave, until no key was pressed for a moment.
export const BUY_REST = 600 // ms
let buyFrom = -Infinity, freshTimer = 0
export function shopOpens(box) {
  buyFrom = performance.now() + BUY_REST
  box.classList.add('freshShop')
  clearTimeout(freshTimer)
  freshTimer = setTimeout(function calm() {
    const left = buyFrom - performance.now()
    if (left > 0) freshTimer = setTimeout(calm, left)
    else box.classList.remove('freshShop')
  }, BUY_REST)
}
// For the confirm key: is this press left over from the talk?
export const shopRests = () => !!$('fieldSheet')?.open && $('fieldSheet').classList.contains('freshShop') && buyRests()
export function buyRests() {
  const now = performance.now()
  if (now >= buyFrom) return false
  buyFrom = now + BUY_REST
  return true
}
export function shopPanel(a, panel, { send, beep, index, art, look, again }) {
  if (panel.offers.filter(([key]) => index.outfits?.[key]).length > 6) return boutique(a, panel, { send, beep, index, art, look, again })
  const badges = a.badges || 0, owned = a.wardrobe || []
  const rows = panel.offers.map(([key, qty, cost, tag, need], i) => {
    const outfit = !!index.outfits?.[key]
    const [name, limit, desc] = outfit ? [index.outfits[key][0], 1, index.outfits[key][2]] : index.items[key]
    const have = outfit ? owned.includes(key) : a.bag[key] || 0
    const locked = badges < (need || 0)
    const full = outfit ? have : have + qty > limit
    const disabled = locked || full || a.coins < cost
    const label = locked ? tr('需 {need} 徽章', { need }) : outfit && have ? tr('已拥有') : full ? (qty === 1 ? tr('已满') : tr('装不下')) : a.coins < cost ? tr('余额不足') : tr('购买')
    const count = outfit ? (have ? '' : (index.accessorySlots?.[key]?tr('配饰 · 永久拥有'):tr('服装 · 永久拥有'))) : tr('持有 {have} / {limit}', { have, limit })
    const extra = key === 'balls' && qty > 1 ? ' · '+tr('省 3 金') : ''
    return '<div class="itemRow' + (tag === 'special' ? ' special' : '') + (locked ? ' locked' : '') + '">' + itemIcon(key, index) + '<div><strong>' + esc(name) +
      (qty > 1 ? ' ×' + qty : '') + '</strong> <b>' + tr('{cost} 金', { cost }) + '</b>' +
      (tag === 'special' ? '<em class="deal">' + tr('今日特价') + '</em>' : '') + '<small>' + esc(desc) + '</small><small class="count">' + count + extra +
      '</small></div><button ' + (i === 0 ? 'id="purchase" ' : '') + 'data-buy="' + i + '" class="gold" ' + (disabled ? 'disabled' : '') + ' aria-label="' +
      tr('{label}{name} ×{qty}，{cost} 金币', { label, name: esc(name), qty, cost }) + '">' + label + '</button></div>'
  }).join('')
  $('conversation').innerHTML = '<header class="wallet"><h3>' + esc(panel.shop_name || tr('道具商店')) + '</h3><strong>' + tr('{coins} 金币', { coins: a.coins }) +
    '</strong></header><p><b class="speakerTag" style="--speaker:' + esc(speakerColor(idOf(panel))) + '">' + esc(panel.name) + '</b>　' + esc(panel.text) +
    '</p><section id="shop">' + rows + '</section><div role="status" id="receipt">' + esc(panel.message) + '</div>'
  let buying = false
  $('shop').querySelectorAll('button').forEach(b => b.onclick = () => {
    if (buying || buyRests()) return
    buying = true
    // Keep the pressed button enabled, or the focus would jump to "back" and the next press would
    // close the shop.
    const paused = [...$('shop').querySelectorAll('button')].filter(btn => btn !== b && !btn.disabled)
    paused.forEach(btn => { btn.disabled = true })
    b.setAttribute('aria-busy', 'true')
    send('buy', [panel.id, Number(b.dataset.buy)])
    // A purchase makes the server redraw the panel. If it dropped the action as outdated there is
    // no redraw, so release the buttons after a moment.
    setTimeout(() => {
      if (!b.isConnected) return
      buying = false
      b.removeAttribute('aria-busy')
      paused.forEach(btn => { btn.disabled = false })
    }, 1500)
  })
  if (panel.bought) beep('purchase')
}

// ---- Bag ----
// Redraw only when the content changes. Seconds are updated in place, so controller focus does not
// jump.
export function inventoryKey(a) {
  const fx = effectsOf(a)
  const party = (a.trip?.party || [0]).map(n => [n, a.book?.[n]?.level, a.book?.[n]?.next == null])
  return JSON.stringify([a.bag, !!a.sprint, Object.keys(fx), a.ball, party])
}
let feeding = false
export function stopFeeding() { feeding = false }
// A grid of tiles with one description beside it (bag, wardrobe, people): the description follows
// the cursor, the mouse and the focus. A finger has no cursor: its first tap only shows the
// description, the second one acts.
export function described(box, tile, show) {
  let shown = null, finger = false
  const pick = el => {
    if (!el || el === shown) return
    shown?.classList.remove('told')
    shown = el
    el.classList.add('told')
    show(el)
  }
  const over = e => { finger = false; pick(e.target.closest?.(tile)) }
  box.onpointerdown = e => { finger = e.pointerType === 'touch' && e.target.closest(tile) !== shown }
  box.onpointerover = e => { if (e.pointerType !== 'touch') over(e) }
  box.onpointercancel = () => { finger = false }
  if (box.told) { box.removeEventListener('padmark', box.told); box.removeEventListener('focusin', box.focused) }
  box.addEventListener('focusin', box.focused = e => { if (!finger) over(e) })
  box.addEventListener('padmark', box.told = over)
  if (box.tapped) box.removeEventListener('click', box.tapped, true)
  box.addEventListener('click', box.tapped = e => {
    const el = e.target.closest(tile), first = finger
    finger = false
    if (!el) return
    pick(el)
    if (first || el.getAttribute('aria-disabled') === 'true') { e.preventDefault(); e.stopPropagation() }
  }, true)
  return pick
}
// All descriptions lie on one another and one is visible: the box keeps the height of the longest,
// so nothing moves with the cursor.
const descriptions = (id, entries) => '<div id="' + id + '" class="about">' + entries.map(([key, name, text]) =>
  '<p id="' + id + '-' + esc(key) + '" data-about="' + esc(key) + '"><strong>' + esc(name) + '</strong>' + esc(text) + '</p>').join('') + '</div>'
const describe = (id, key) => {
  for (const p of $(id).children) p.classList.toggle('on', p.dataset.about === key)
}
let toldItem = ''
// Moves the controller's cursor when it is in use, otherwise the keyboard focus.
const moveTo = (el, padded) => padded ? pad.mark(el) : el.focus()
export function inventory(a, { send, index, art, look, names }) {
  const bag = a.bag, fx = effectsOf(a)
  $('inventory').dataset.items = inventoryKey(a)
  const keys = Object.keys(index.items).filter(k => ['balls', 'bait', 'bread'].includes(k) || bag[k] > 0)
  const about = {}
  const rows = keys.map(key => {
    let [name, limit, desc] = index.items[key]
    if (key === 'balls' && !bag.balls) desc = tr('用完了，击败野生伙伴补 1 个。')
    about[key] = desc
    // attributes of the tile, its label, whether it can be used now, whether it is switched on
    let use = '', label = '', off = false, on = false, left = ''
    if (key === 'bait') { on = !!bag.autoBait; use = 'data-toggle="autoBait"'; label = on ? tr('自动用') : tr('留着') }
    if (key === 'bread') { off = !bag.bread || !!a.sprint; use = 'id="eatBread"'; left = 'sprint'; label = a.sprint ? tr('{sprint} 秒', { sprint: a.sprint }) : tr('吃一个') }
    if (BALLS.includes(key)) { on = a.ball === key; off = !bag[key] && key !== 'balls'; use = 'data-ball="' + key + '"'; label = on ? tr('使用中') : tr('选用') }
    if (TIMED.includes(key)) { off = !!fx[key]; use = 'data-use="' + key + '"'; left = key; label = fx[key] ? clock(fx[key]) : LABEL[key] }
    if (['skewer', 'lunch'].includes(key)) { off = !!a.sprint; use = 'data-use="' + key + '"'; left = 'sprint'; label = a.sprint ? tr('{sprint} 秒', { sprint: a.sprint }) : tr('吃一个') }
    if (key === 'snack') { on = feeding; use = 'data-snack aria-expanded="' + feeding + '"'; label = tr('喂一只') }
    return '<button class="itemTile" data-item="' + key + '" aria-describedby="itemInfo-' + key + '" ' + use + (on ? ' aria-pressed="true"' : '') + (off ? ' aria-disabled="true"' : '') + '>' + itemIcon(key, index) +
      '<b>' + (bag[key] || 0) + '<i>/' + limit + '</i></b><strong>' + esc(name) + '</strong><em' + (left ? ' data-left="' + left + '"' : '') + '>' + label + '</em></button>'
  })
  if (!bag.snack) feeding = false
  // Who eats it is asked below the description, so nothing above moves.
  const feed = !feeding ? '' : '<div class="feedRow">' + (a.trip?.party || [0]).filter(n => a.book?.[n]).map(n => {
    const m = a.book[n], top = m.next == null
    return '<button data-feed="' + n + '" ' + (top ? 'disabled' : '') + '>' + esc(names[m.form] || m.form) + ' Lv.' + m.level + (top ? tr(' · 已到上限') : '') + '</button>'
  }).join('') + '</div>'
  $('inventory').innerHTML = rows.join('') + descriptions('itemInfo', keys.map(key => [key, index.items[key][0], about[key]])) + feed
  const box = $('inventory')
  const tell = described(box, '.itemTile', el => {
    toldItem = el.dataset.item
    describe('itemInfo', toldItem)
  })
  tell(box.querySelector('[data-item="' + toldItem + '"]') || box.querySelector('.itemTile'))
  box.querySelectorAll('[data-toggle]').forEach(b => b.onclick = () => send('use', [b.dataset.toggle, !bag[b.dataset.toggle]]))
  box.querySelectorAll('[data-ball]').forEach(b => b.onclick = () => send('use', ['ball', b.dataset.ball]))
  box.querySelectorAll('[data-use]').forEach(b => b.onclick = () => { b.setAttribute('aria-disabled', 'true'); send('use', ['use', b.dataset.use]) })
  box.querySelectorAll('[data-feed]').forEach(b => b.onclick = () => { feeding = false; moveTo(box.querySelector('[data-snack]'), pad.marked()); send('use', ['use', 'snack', Number(b.dataset.feed)]) })
  const snack = box.querySelector('[data-snack]')
  if (snack) snack.onclick = () => {
    const by = pad.marked()
    feeding = !feeding
    inventory(a, { send, index, art, look, names })
    moveTo(box.querySelector('[data-feed]:not(:disabled)') || box.querySelector('[data-snack]'), by)
  }
  if ($('eatBread')) $('eatBread').onclick = () => send('use', 'bread')
}
export function wardrobeKey(a) {
  return JSON.stringify([a.wardrobe, a.outfit, a.accessories])
}
// ---- Trying clothes on: wardrobe and clothes shop ----
const KINDS = [['outfit', tr('服装')], ['head', tr('头饰')], ['hand', tr('手持')], ['offhand', tr('副手')], ['back', tr('背部')]]
const FACES = [[0, tr('正面')], [2, tr('左侧')], [4, tr('背面')], [6, tr('右侧')]]
const kindTabs = (groups, slot) => '<div class="tripTabs">' + groups.map(([id, label]) =>
  '<button data-wear="' + id + '"' + (id === slot ? ' class="gold"' : '') + '>' + label + '</button>').join('') + '</div>'
const ARROW = '<path d="M8 4 3.5 8.5 8 13M4 8.5h9.5a5.5 5.5 0 0 1 0 11H8" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/></svg>'
const figure = title => '<aside class="wardrobePreview" aria-label="' + tr('人物预览') + '"><h4>' + title + '</h4><canvas id="wardrobePreview" width="288" height="288" role="img" aria-label="' + title +
  '"></canvas><div class="wardrobeRotate"><button id="wardrobeLeft" data-rotate="-1" aria-label="' + tr('向左旋转') + '"><svg viewBox="0 0 24 24" aria-hidden="true">' + ARROW +
  '</button><span id="wardrobeDirection"></span><button id="wardrobeRight" data-rotate="1" aria-label="' + tr('向右旋转') + '"><svg viewBox="0 0 24 24" aria-hidden="true" style="transform:scaleX(-1)">' + ARROW + '</button></div></aside>'
// The figure turns with the arrows and walks on the spot, so scarves, hair and hems move. Returns a
// function that draws it again.
let strolling = 0
function turnable(box, art, costume) {
  let angle = Number(box.dataset.angle) || 0
  const draw = () => {
    box.dataset.angle = angle
    $('wardrobeDirection').textContent = FACES[angle][1]
    if (art?.previewTrainer) art.previewTrainer($('wardrobePreview'), costume(), Math.floor(performance.now() / 150) % 6, FACES[angle][0], 6)
  }
  for (const button of box.querySelectorAll('[data-rotate]')) button.onclick = () => {
    angle = (angle + Number(button.dataset.rotate) + FACES.length) % FACES.length
    draw()
  }
  const canvas = $('wardrobePreview')
  clearInterval(strolling)
  strolling = setInterval(() => { if (canvas.isConnected && canvas.closest('dialog')?.open !== false) draw(); else clearInterval(strolling) }, 150)
  draw()
  return draw
}
// Painting a new costume takes some milliseconds: a few per frame, first those on this page.
function drawTiles(box, art, tiles) {
  if (!art?.previewTrainer) return
  const turn = box.drawing = {}
  const next = () => {
    if (box.drawing !== turn || !box.isConnected) return
    const start = performance.now()
    while (tiles.length && performance.now() - start < 10) {
      const shown = tiles.findIndex(([canvas]) => !canvas.closest('[data-page-hidden]'))
      const [canvas, costume] = tiles.splice(Math.max(0, shown), 1)[0]
      art.previewTrainer(canvas, costume(), null)
    }
    if (tiles.length) requestAnimationFrame(next)
  }
  requestAnimationFrame(next)
}
// Clothes shop: laid out like the wardrobe. Choosing a piece tries it on, a separate button buys it.
const browsing = { slot: 'outfit', key: '', had: [] }
function boutique(a, panel, { send, beep, index, art, look, again }) {
  const badges = a.badges || 0, owned = a.wardrobe || [], slots = index.accessorySlots || {}, equipment = a.accessories || {}
  const slotOf = key => slots[key] || 'outfit'
  // Today's offer takes the place of the normal row of the same piece.
  const rows = new Map(panel.offers.flatMap(([key, , cost, tag, need], n) => index.outfits[key] ? [[key, { n, cost, need: need || 0, special: tag === 'special' }]] : []))
  if (!panel.message) Object.assign(browsing, { slot: 'outfit', key: '', had: owned })
  const groups = KINDS.filter(([slot]) => [...rows.keys()].some(key => slotOf(key) === slot))
  const slot = groups.some(([id]) => id === browsing.slot) ? browsing.slot : groups[0][0]
  // The offer first, then by price; pieces owned on entering last. The order
  // stays during a visit, so that what was just bought keeps its place.
  const keys = [...rows.keys()].filter(key => slotOf(key) === slot).map(key => [key, browsing.had.includes(key) ? 1e6 : rows.get(key).special ? -1 : rows.get(key).cost])
    .sort((x, y) => x[1] - y[1] || rows.get(x[0]).cost - rows.get(y[0]).cost).map(([key]) => key)
  if (!keys.includes(browsing.key)) browsing.key = keys[0]
  browsing.slot = slot
  const worn = key => slot === 'outfit' ? art.dressed(look, key, equipment) : art.dressed(look, a.outfit, { ...equipment, [slot]: key })
  const price = key => { const { cost, need } = rows.get(key); return owned.includes(key) ? tr('已拥有') : badges < need ? tr('需 {need} 徽章', { need }) : tr('{cost} 金', { cost }) }
  $('conversation').innerHTML = '<header class="wallet"><h3>' + esc(panel.shop_name || tr('服饰柜台')) + '</h3><strong>' + tr('{coins} 金币', { coins: a.coins }) + '</strong></header>' +
    '<section id="wardrobe" class="boutique">' + kindTabs(groups, slot) + figure(tr('试穿')) + '<div class="wardrobeGroups"><div class="wardrobeChoices">' + keys.map(key =>
      '<button data-try="' + esc(key) + '" aria-describedby="outfitInfo-' + esc(key) + '"' + (owned.includes(key) ? ' class="have"' : '') + '><canvas width="96" height="74"></canvas><span>' + esc(index.outfits[key][0]) + '</span><b>' + (rows.get(key).special && !owned.includes(key) ? '<em class="deal">' + tr('今日特价') + '</em> ' : '') + price(key) + '</b>' +
      (index.gearEffects?.[key] ? '<i class="gearMark" title="' + esc(index.gearEffects[key]) + '">✦</i>' : '') + '</button>').join('') + '</div></div>' +
    descriptions('outfitInfo', keys.map(key => [key, index.outfits[key][0], index.outfits[key][2]])) +
    '<div class="boutiqueBuy"><span role="status" id="receipt"></span><button id="purchase" class="gold"></button></div></section>'
  const box = $('wardrobe'), buy = $('purchase')
  box.dataset.slot = slot
  box.dataset.angle = browsing.angle || 0
  const draw = turnable(box, art, () => { browsing.angle = box.dataset.angle; return worn(browsing.key) })
  let message = panel.message
  const tryOn = key => {
    browsing.key = key
    for (const tile of box.querySelectorAll('[data-try]')) tile.setAttribute('aria-pressed', String(tile.dataset.try === key))
    describe('outfitInfo', key)
    const { n, cost, need } = rows.get(key), have = owned.includes(key)
    buy.dataset.buy = n
    buy.disabled = have || badges < need || a.coins < cost
    buy.textContent = have ? tr('已拥有') : badges < need ? tr('需 {need} 徽章', { need }) : a.coins < cost ? tr('还差 {coins} 金', { coins: cost - a.coins }) : tr('购买 · {cost} 金币', { cost })
    $('receipt').textContent = message || (have && (slot === 'outfit' ? a.outfit : equipment[slot]) !== key ? tr('在衣柜里换上') : '')
    message = ''
    draw()
  }
  tabKeys()
  for (const tab of box.querySelectorAll('[data-wear]')) tab.onclick = () => {
    const by = pad.marked(), here = by === tab || document.activeElement === tab
    browsing.slot = tab.dataset.wear
    boutique(a, { ...panel, message: ' ' }, { send, beep: null, index, art, look })
    if (here) moveTo($('wardrobe').querySelector('[data-wear="' + browsing.slot + '"]'), by === tab)
  }
  const tiles = [...box.querySelectorAll('[data-try]')]
  // Choosing puts the cursor on the buy button: a key still held, or tapped on from a dialogue,
  // must not spend the money.
  let chosen = performance.now()
  buy.onkeydown = e => { if (e.repeat && (e.key === 'Enter' || e.key === ' ')) e.preventDefault() }
  for (const tile of tiles) tile.onclick = () => {
    const padded = pad.marked() === tile
    tryOn(tile.dataset.try)
    chosen = performance.now()
    if (!buy.disabled) moveTo(buy, padded)
  }
  // The cursor of a controller and the keyboard try on as they move; a mouse has to click.
  const over = e => { const tile = e.target.closest?.('[data-try]'); if (tile && tile.dataset.try !== browsing.key) tryOn(tile.dataset.try) }
  box.addEventListener('padmark', over)
  box.addEventListener('focusin', over)
  buy.onclick = () => {
    if (buy.disabled || buy.hasAttribute('aria-busy') || performance.now() - chosen < 300) return
    buy.setAttribute('aria-busy', 'true')
    send('buy', [panel.id, Number(buy.dataset.buy)])
    // A dropped action brings no new panel: release the button after a moment.
    setTimeout(() => { if (buy.isConnected) buy.removeAttribute('aria-busy') }, 1500)
  }
  tryOn(browsing.key)
  drawTiles(box, art, tiles.map(tile => [tile.firstChild, () => worn(tile.dataset.try)]))
  // After a purchase the cursor returns to the piece.
  if (again) moveTo(box.querySelector('[data-try="' + browsing.key + '"]'), again === 'pad')
  if (panel.bought) beep?.('purchase')
}
export function wardrobe(a, {send,index,art,look}) {
  const box=$('wardrobe')
  box.dataset.items=wardrobeKey(a)
  const owned = a.wardrobe || [], equipment=a.accessories||{}, slots=index.accessorySlots||{}
  // Hide empty categories; only "wear nothing" would be left to choose.
  const groups=KINDS.filter(([slot])=>slot==='outfit'||owned.some(k=>slots[k]===slot))
  // One kind of clothes at a time, so that everything of it is on one screen.
  const slot=groups.some(([id])=>id===box.dataset.slot)?box.dataset.slot:'outfit'
  box.dataset.slot=slot
  const choices=['',...owned.filter(k=>(slots[k]||'outfit')===slot)]
  const active=slot==='outfit'?(a.outfit||''):(equipment[slot]||'')
  const nameOf=key=>key?index.outfits[key][0]:slot==='outfit'?tr('原本的样子'):tr('不佩戴')
  box.innerHTML = kindTabs(groups, slot) + figure(tr('当前装扮')) + '<div class="wardrobeGroups"><div class="wardrobeChoices">' +
    choices.map(key=>
      '<button data-outfit="'+esc(key)+'" data-slot="'+slot+'" aria-describedby="outfitInfo-'+esc(key)+'" aria-pressed="'+(key===active)+'"><canvas width="96" height="74"></canvas><span>'+
      esc(nameOf(key))+'</span>'+(index.gearEffects?.[key]?'<i class="gearMark" title="'+esc(index.gearEffects[key])+'">✦</i>':'')+'</button>'
    ).join('') + '</div>' +
    (owned.length===0?'<small>' + tr('旧照相馆出售服装和配饰。') + '</small>':'') + '</div>' +
    descriptions('outfitInfo',choices.map(key=>[key,nameOf(key),key?index.outfits[key][2]:'']))
  tabKeys()
  for(const tab of box.querySelectorAll('[data-wear]'))tab.onclick=()=>{
    const by=pad.marked(), here=by===tab||document.activeElement===tab
    box.dataset.slot=tab.dataset.wear
    wardrobe(a,{send,index,art,look})
    if(here)moveTo(box.querySelector('[data-wear="'+box.dataset.slot+'"]'),by===tab)
  }
  described(box,'[data-outfit]',el=>{
    describe('outfitInfo',el.dataset.outfit)
  })(box.querySelector('[data-outfit][aria-pressed=true]')||box.querySelector('[data-outfit]'))
  turnable(box,art,()=>art.dressed(look,a.outfit,equipment))
  const tiles=[]
  box.querySelectorAll('[data-outfit]').forEach(b => {
    const {outfit:key,slot}=b.dataset
    const preview=slot==='outfit'?equipment:{...equipment,[slot]:key}
    tiles.push([b.firstChild,()=>art.dressed(look,slot==='outfit'?key:a.outfit,preview)])
    b.onclick = () => send('use',slot==='outfit'?['outfit',key]:['accessory',slot,key])
  })
  drawTiles(box,art,tiles)
}
// Update the seconds on buttons in place with every snapshot.
export function tickInventory(a) {
  const fx = effectsOf(a)
  for (const b of document.querySelectorAll('#inventory [data-left]')) {
    const k = b.dataset.left, left = k === 'sprint' ? a.sprint : fx[k]
    if (left) b.textContent = k === 'sprint' ? tr('{left} 秒', { left }) : clock(left)
  }
}

// ---- HUD: active items with time left ----
export function hud(a, ui) {
  let box = $('effectChips')
  if (!box) {
    box = document.createElement('div')
    box.id = 'effectChips'
    box.setAttribute('aria-label', tr('起效中的道具'))
    ui.appendChild(box)
  }
  const list = (a.sprint ? [['sprint', a.sprint]] : []).concat((a.effects || []).filter(([k]) => k !== 'lure'))
  const key = list.map(([k]) => k).join(',')
  if (box.dataset.key !== key) {
    box.dataset.key = key
    box.innerHTML = list.map(([k]) => '<span class="effectChip" data-fx="' + k + '">' + itemIcon(EFFECT[k][0]) + '<span>' + EFFECT[k][1] + '</span><b></b></span>').join('')
  }
  box.hidden = !list.length
  for (const [k, s] of list) {
    const b = box.querySelector('[data-fx="' + k + '"] b')
    if (b) b.textContent = clock(s)
  }
}

// The server sends the current ball. Quick switching always skips kinds you have none of.
export function ballInfo(a, index) {
  const bag = a.bag
  if (!bag) return { kind:'balls', count:0, empty:false, label:tr('投球'), name:tr('精灵球') }
  const kind = BALLS.includes(a.ball) ? a.ball : 'balls'
  const count = bag[kind] || 0
  const short = kind === 'balls' ? tr('投球') : index.items[kind][0].replace(/球$| Ball$/, '')
  return { kind, count, name:index.items[kind][0], empty: !count, label: count ? short + ' ' + count : tr('用完') }
}

export function nextBall(a) {
  const start=BALLS.indexOf(a.ball)
  for(let step=1;step<=BALLS.length;step++) {
    const kind=BALLS[(start+step)%BALLS.length]
    if(a.bag?.[kind]>0) return kind
  }
  return null
}
