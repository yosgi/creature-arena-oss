// 商店面板、背包（道具、选用的球、衣柜）和 HUD 上的效果倒计时。
// 图标全部用 SVG 在代码里画，不引外部素材。服务端规则见 shop.py：这里只负责显示和把操作发回去。
import { speakerColor } from './speakers.js'

const $ = id => document.getElementById(id)
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])

// 和野外精灵同一尺度也认得出来的小剪影。
const ICONS = {
  balls: '<circle cx="12" cy="12" r="10" fill="#fff3d6"/><path d="M2 12a10 10 0 0 1 20 0Z" fill="#fa6655"/><circle cx="12" cy="12" r="3" fill="#fff5cd"/>',
  bait: '<path d="M15 2v13a6 6 0 1 1-12 0l4 3" fill="none" stroke="#addde7"/><circle cx="15" cy="9" r="5" fill="#ec945e"/><path d="M12 6l6 6m-6 0 6-6" stroke="#ffdc86"/>',
  bread: '<path d="M2 14Q5 3 18 4Q26 7 20 15Q16 21 5 20Q1 19 2 14" fill="#e49140"/><path d="M6 9l3 4m1-7 3 4m1-5 3 3" stroke="#ffe698"/>',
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
// 服装图标：一件小衣服，颜色和 art.js 里的配色对应。
const OUTFIT_COLORS = {
  trainer: ['#d8434a', '#f2f0e6'], fisher: ['#e6b229', '#386076'], baker: ['#f4f1e8', '#7d5d48'],
  rose_dress:['#dc6793','#fff1dc'],blue_dress:['#5884c8','#d9f1ff'],green_dress:['#6a9e65','#dced9c'],purple_dress:['#8b61ac','#efd1ed'],gold_armor:['#ce9c43','#9f4147'],wizard: ['#52358a', '#f5c94a'], explorer: ['#ad9459', '#5c874a'], knight: ['#a6b0bf', '#c43f3a'], festival: ['#314597', '#ee7aa0'],
}
function outfitIcon(key) {
  const [a, b] = OUTFIT_COLORS[key] || ['#999', '#666']
  if(key.endsWith('_sword'))return '<path d="M10 18L14 3l4-1 1 4-5 13Z" fill="'+(key==='wood_sword'?'#b88b55':'#cce8f4')+'"/><path d="M6 16l10 4M10 18l-3 4" stroke="#d9ad58" stroke-width="3"/>'
  if(key.endsWith('_wand'))return '<path d="M7 22L14 8" stroke="#b99ae6" stroke-width="3"/><path d="M14 2l2 4 5 1-4 3 1 5-4-2-4 2 1-5-3-3 4-1Z" fill="#ffe183"/>'
  if(key.endsWith('_shield'))return '<path d="M12 2L21 6v7q-2 6-9 9-7-3-9-9V6Z" fill="'+(key==='round_shield'?'#b48857':'#4c86b8')+'"/><path d="M12 6v12m-5-6h10" stroke="#f4d480"/>'
  if(key.endsWith('_wings'))return '<path d="M12 17Q2 19 2 3Q10 3 12 13Q14 3 22 3Q22 19 12 17Z" fill="'+(key==='bat_wings'?'#8e6da2':key==='angel_wings'?'#f5f1dd':'#eab6e9')+'"/>'
  if(key.endsWith('_dress'))return '<path d="M8 3h8l-1 7 6 12H3l6-12Z" fill="'+a+'"/><path d="M8 10h8M6 18h12" stroke="'+b+'"/>'
  if(key==='maple_crown')return '<path d="M12 2l2 5 4-2-1 5 5 1-4 4 1 4-6-1-1 4-1-4-6 1 1-4-4-4 5-1-1-5 4 2Z" fill="#e2563f"/>'
  if(key.includes('crown'))return '<path d="M3 6l5 5 4-7 4 7 5-5-2 13H5Z" fill="#f5ce73"/>'
  if(key==='cat_ears')return '<path d="M3 17V4l8 8h2l8-8v13Z" fill="#d5a4c1"/>'
  if(key==='heart_glasses')return '<path d="M3 8q3-4 7 0l2 3 2-3q4-4 7 0-1 6-7 9l-2-3-2 3Q4 14 3 8Z" fill="#f3a1c1"/>'
  if(key==='red_cape')return '<path d="M8 3h8l5 18H3Z" fill="#b7384f"/><path d="M8 3l4 5 4-5" stroke="#e6c271"/>'

  return '<path d="M8 3l-6 4 3 4 2-1v11h10V10l2 1 3-4-6-4q-2 3-4 3t-4-3Z" fill="' + a + '"/><path d="M11 9h2v11h-2Z" fill="' + b + '" stroke="none"/>'
}
export function itemIcon(key, index) {
  const body = ICONS[key] || (index?.outfits?.[key] || OUTFIT_COLORS[key] ? outfitIcon(key) : ICONS.balls)
  return '<svg aria-hidden="true" class="itemIcon" viewBox="0 0 24 24" stroke="#17282e" stroke-width="2" stroke-linejoin="round" stroke-linecap="round">' + body + '</svg>'
}

const BALLS = ['balls', 'ball_feather', 'ball_night', 'ball_dream', 'ball_crown']
const TIMED = ['charm', 'compass', 'tonic', 'salve', 'lure']
const LABEL = { charm: '挂上', compass: '打开', tonic: '吃一个', salve: '抹一点', lure: '点燃' }
const EFFECT = { sprint: ['bread', '面包'], charm: ['charm', '香囊'], compass: ['compass', '罗盘'], tonic: ['tonic', '斗志'], salve: ['salve', '伤药'], lure: ['lure', '月光香'] }
const clock = s => Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0')
const effectsOf = a => Object.fromEntries((a.effects || []).map(([k, s]) => [k, s]))

// ---- 商店 ----
export function shopPanel(a, panel, { send, beep, index }) {
  const badges = a.badges || 0, owned = a.wardrobe || []
  const rows = panel.offers.map(([key, qty, cost, tag, need], i) => {
    const outfit = !!index.outfits?.[key]
    const [name, limit, desc] = outfit ? [index.outfits[key][0], 1, index.outfits[key][2]] : index.items[key]
    const have = outfit ? owned.includes(key) : a.bag[key] || 0
    const locked = badges < (need || 0)
    const full = outfit ? have : have + qty > limit
    const disabled = locked || full || a.coins < cost
    const label = locked ? '需 ' + need + ' 徽章' : outfit && have ? '已拥有' : full ? (qty === 1 ? '已满' : '装不下') : a.coins < cost ? '余额不足' : '购买'
    const count = outfit ? (have ? '已在衣柜' : (index.accessorySlots?.[key]?'配饰 · 永久拥有':'服装 · 永久拥有')) : '持有 ' + have + ' / ' + limit
    const extra = key === 'balls' && qty > 1 ? ' · 省 3 金' : ''
    return '<div class="itemRow' + (tag === 'special' ? ' special' : '') + (locked ? ' locked' : '') + '">' + itemIcon(key, index) +
      '<div><strong>' + esc(name) + (qty > 1 ? ' ×' + qty : '') + '</strong> <b>' + cost + ' 金</b>' +
      (tag === 'special' ? '<em class="deal">今日特价</em>' : '') +
      '<small>' + esc(desc) + '</small><small class="count">' + count + extra + '</small></div>' +
      '<button ' + (i === 0 ? 'id="purchase" ' : '') + 'data-buy="' + i + '" class="gold" ' + (disabled ? 'disabled' : '') +
      ' aria-label="' + esc(label + name) + ' ×' + qty + '，' + cost + ' 金币">' + label + '</button></div>'
  }).join('')
  $('conversation').innerHTML = '<header class="wallet"><h3>' + esc(panel.shop_name || '道具商店') + '</h3><strong>' + a.coins + ' 金币</strong></header>' +
    '<p><b class="speakerTag" style="--speaker:' + esc(speakerColor(panel.name)) + '">' + esc(panel.name) + '</b>　' + esc(panel.text) + '</p><section id="shop">' + rows + '</section>' +
    '<div role="status" id="receipt">' + esc(panel.message) + '</div>'
  let buying = false
  $('shop').querySelectorAll('button').forEach(b => b.onclick = () => {
    if (buying) return
    buying = true
    // 按下的这个不禁用：不然光标会跳去「返回」，想再买一个时一按就把店关了。
    const paused = [...$('shop').querySelectorAll('button')].filter(btn => btn !== b && !btn.disabled)
    paused.forEach(btn => { btn.disabled = true })
    b.setAttribute('aria-busy', 'true')
    send('buy', [panel.id, Number(b.dataset.buy)])
    // 买成了服务端会让面板整个重画；这一下被服务端当成过期操作丢掉时不会重画，过一会儿放开让人再按。
    setTimeout(() => {
      if (!b.isConnected) return
      buying = false
      b.removeAttribute('aria-busy')
      paused.forEach(btn => { btn.disabled = false })
    }, 1500)
  })
  if (panel.message.includes('+') || panel.message.startsWith('换上了')) beep('purchase')
}

// ---- 背包 ----
// 只在内容变了时重画（秒数另外就地更新，不重画，免得手柄焦点一秒跳一次）。
export function inventoryKey(a) {
  const fx = effectsOf(a)
  const party = (a.trip?.party || [0]).map(n => [n, a.book?.[n]?.level, a.book?.[n]?.next == null])
  return JSON.stringify([a.bag, !!a.sprint, Object.keys(fx), a.ball, party])
}
let feeding = false
export function inventory(a, { send, index, art, look, names }) {
  const bag = a.bag, fx = effectsOf(a)
  $('inventory').dataset.items = inventoryKey(a)
  const keys = Object.keys(index.items).filter(k => ['balls', 'bait', 'bread'].includes(k) || bag[k] > 0)
  const rows = keys.map(key => {
    let [name, limit, desc] = index.items[key]
    let action = ''
    if (key === 'bait') action = '<button data-toggle="autoBait" aria-pressed="' + bag.autoBait + '">' + (bag.autoBait ? '自动用' : '留着') + '</button>'
    if (key === 'bread') action = '<button id="eatBread" data-left="sprint" ' + (!bag.bread || a.sprint ? 'disabled' : '') + '>' + (a.sprint ? a.sprint + ' 秒' : '吃一个') + '</button>'
    if (BALLS.includes(key)) {
      const on = a.ball === key
      action = '<button data-ball="' + key + '" aria-pressed="' + on + '" ' + (!bag[key] && key !== 'balls' ? 'disabled' : '') + '>' + (on ? '使用中' : '选用') + '</button>'
    }
    if (TIMED.includes(key)) {
      const left = fx[key]
      action = '<button data-use="' + key + '" data-left="' + key + '" ' + (left ? 'disabled' : '') + '>' + (left ? clock(left) : LABEL[key]) + '</button>'
    }
    if (key === 'snack') action = '<button data-snack aria-expanded="' + feeding + '">喂一只</button>'
    if (key === 'balls' && !bag.balls) desc = '用完了，击败野生伙伴补 1 个。'
    let row = '<div class="itemRow">' + itemIcon(key, index) + '<div><strong>' + esc(name) + '</strong> <b>' + (bag[key] || 0) + ' / ' + limit +
      '</b><small>' + esc(desc) + '</small></div>' + action + '</div>'
    if (key === 'snack' && feeding) {
      const party = (a.trip?.party || [0]).filter(n => a.book?.[n])
      row += '<div class="feedRow">' + party.map(n => {
        const m = a.book[n], top = m.next == null
        return '<button data-feed="' + n + '" ' + (top ? 'disabled' : '') + '>' + esc(names[m.form] || m.form) + ' Lv.' + m.level + (top ? ' · 已到上限' : '') + '</button>'
      }).join('') + '</div>'
    }
    return row
  })
  $('inventory').innerHTML = rows.join('')
  const box = $('inventory')
  box.querySelectorAll('[data-toggle]').forEach(b => b.onclick = () => send('use', [b.dataset.toggle, !bag[b.dataset.toggle]]))
  box.querySelectorAll('[data-ball]').forEach(b => b.onclick = () => send('use', ['ball', b.dataset.ball]))
  box.querySelectorAll('[data-use]').forEach(b => b.onclick = () => { b.disabled = true; send('use', ['use', b.dataset.use]) })
  box.querySelectorAll('[data-feed]').forEach(b => b.onclick = () => { feeding = false; send('use', ['use', 'snack', Number(b.dataset.feed)]) })
  const snack = box.querySelector('[data-snack]')
  if (snack) snack.onclick = () => {
    feeding = !feeding
    inventory(a, { send, index, art, look, names })
    box.querySelector('[data-feed]:not(:disabled)')?.focus()
  }
  if ($('eatBread')) $('eatBread').onclick = () => send('use', 'bread')
}
export function wardrobeKey(a) {
  return JSON.stringify([a.wardrobe, a.outfit, a.accessories])
}
export function wardrobe(a, {send,index,art,look}) {
  const box=$('wardrobe')
  box.dataset.items=wardrobeKey(a)
  const owned = a.wardrobe || [], equipment=a.accessories||{}, slots=index.accessorySlots||{}
  const groups=[['outfit','服装'],['head','头饰'],['hand','手持'],['offhand','盾牌'],['back','背部']]
  const faces=[0,2,4,6], directions=['正面','左侧','背面','右侧']
  let angle=Number(box.dataset.angle)||0
  box.innerHTML = '<aside class="wardrobePreview" aria-label="人物搭配预览">'+
    '<h4>当前搭配</h4><canvas id="wardrobePreview" width="224" height="224" role="img" aria-label="当前装扮"></canvas>'+
    '<div class="wardrobeRotate"><button id="wardrobeLeft" data-rotate="-1" aria-label="向左旋转">↶</button>'+
    '<span id="wardrobeDirection" aria-live="polite"></span><button id="wardrobeRight" data-rotate="1" aria-label="向右旋转">↷</button></div></aside>'+
    '<div class="wardrobeGroups">'+groups.map(([slot,label])=>{
    const choices=['',...owned.filter(k=>(slots[k]||'outfit')===slot)]
    const active=slot==='outfit'?(a.outfit||''):(equipment[slot]||'')
    return '<section class="wardrobeGroup"><h5>'+label+'</h5><div class="wardrobeChoices">'+choices.map(key=>
      '<button data-outfit="'+esc(key)+'" data-slot="'+slot+'" aria-pressed="'+(key===active)+'"><canvas width="72" height="74"></canvas><span>'+
      esc(key?index.outfits[key][0]:slot==='outfit'?'原本的样子':'不佩戴')+'</span>'+
      (index.gearEffects?.[key]?'<small class="gearEffect">'+esc(index.gearEffects[key])+'</small>':'')+'</button>'
    ).join('')+'</div></section>'
  }).join('')+(owned.length===0?'<small>旧照相馆出售服装和配饰。</small>':'')+'</div>'
  const drawPreview=()=>{
    box.dataset.angle=angle
    $('wardrobeDirection').textContent=directions[angle]
    if(art?.previewTrainer)art.previewTrainer($('wardrobePreview'),art.dressed(look,a.outfit,equipment),null,faces[angle],6)
  }
  for(const button of box.querySelectorAll('[data-rotate]'))button.onclick=()=>{
    angle=(angle+Number(button.dataset.rotate)+faces.length)%faces.length
    drawPreview()
  }
  drawPreview()
  box.querySelectorAll('[data-outfit]').forEach(b => {
    const {outfit:key,slot}=b.dataset
    const preview=slot==='outfit'?equipment:{...equipment,[slot]:key}
    if (art?.previewTrainer) art.previewTrainer(b.firstChild, art.dressed(look,slot==='outfit'?key:a.outfit,preview),null)
    b.onclick = () => send('use',slot==='outfit'?['outfit',key]:['accessory',slot,key])
  })
}
// 每帧（服务端快照）就地更新按钮上的秒数。
export function tickInventory(a) {
  const fx = effectsOf(a)
  for (const b of document.querySelectorAll('#inventory [data-left]')) {
    const k = b.dataset.left, left = k === 'sprint' ? a.sprint : fx[k]
    if (left) b.textContent = k === 'sprint' ? left + ' 秒' : clock(left)
  }
}

// ---- HUD：起效中的道具，带剩余时间 ----
export function hud(a, ui) {
  let box = $('effectChips')
  if (!box) {
    box = document.createElement('div')
    box.id = 'effectChips'
    box.setAttribute('aria-label', '起效中的道具')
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

// 服务端下发当前球。快速换球始终跳过空库存。
export function ballInfo(a, index) {
  const bag = a.bag
  if (!bag) return { kind:'balls', count:0, empty:false, label:'投球', name:'精灵球' }
  const kind = BALLS.includes(a.ball) ? a.ball : 'balls'
  const count = bag[kind] || 0
  const short = kind === 'balls' ? '投球' : index.items[kind][0].replace(/球$/, '')
  return { kind, count, name:index.items[kind][0], empty: !count, label: count ? short + ' ' + count : '用完' }
}

export function nextBall(a) {
  const start=BALLS.indexOf(a.ball)
  for(let step=1;step<=BALLS.length;step++) {
    const kind=BALLS[(start+step)%BALLS.length]
    if(a.bag?.[kind]>0) return kind
  }
  return null
}
