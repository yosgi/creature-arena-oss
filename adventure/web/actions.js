// 野外的单一动作键：身边能做的事很多时，只挑「现在最该做的一件」放在右下角大按钮上，
// 最多再带一个小副键。纯逻辑（挑选、描边颜色）和描边的绘制都在这里，field.js 只负责收集候选和摆按钮。
//
// 候选 cand = { act, d, tier, closest?, alt?, alone? }
//   act     'interact' | 'challenge' | 'throw'（field.js 里对应 #inspectPlace / #challenge / #throwBall）
//   d       到玩家的像素距离
//   tier    0 = 人、路牌；1 = 剧情地点、门、道具、树石、钓鱼点；2 = 野生伙伴
//   closest 自己打趴、能投球的野生伙伴：只要它是最近的，就压过别的
//   alt     野生伙伴同时还能做的第二件事（站着但能潜行偷投 → 'throw'）
//   alone   看得见但现在做不了（走远了、好友打趴的）：只在身边没有别的事时才显示（灰的），给个「靠近」提示
//
// 规则：
//   1. 档次只是有限的距离加成，不是绝对优先：人 / 路牌按近 24 像素算，剧情地点、门和道具按近 12 像素算，野生伙伴不加。
//      所以贴在身边的伙伴压得过七八十像素外的门或地点；走近那个地点，它又会变回主键。
//   2. 打趴的伙伴能投球时按实际远近比：它最近就压过别的。
//   3. 上一次选中的那件事少算 KEEP_ACTION 像素，两件事距离差不多时按钮不来回跳。
//   副键：野生伙伴能偷投时副键总是「投球」（它是主键时主键是「挑战」）；它不是主键时副键是它的动作；
//        它是主键、又没有偷投时，副键放另一件事。
//   好友的「邀请对战」只做副键，而且只在身边没有野生伙伴、副键空着时出现（见 peerAvailable）。
//   商店里的「自助柜台」站到台前才显示为主键。
//   好友发来的邀请不占动作区：只能点邀请条上的按钮，或按 Y 接受（键盘和手柄都是）。

export const KEEP_ACTION = 12
export const TIER_BONUS = [24, 12, 0]

export function pickAction(cands, prev = null, counter = false, peer = false) {
  const all = cands.filter(Boolean)
  const live = all.filter(c => !c.alone)
  const pool = live.length ? live : all.filter(c => c.alone).slice(0, 1)
  const raw = c => c.d - (c.act === prev ? KEEP_ACTION : 0)
  const score = c => raw(c) - (TIER_BONUS[c.tier] ?? 0)
  const beats = (a, b) => {
    if (!!a.front !== !!b.front) return !!a.front
    const [x, y] = a.closest || b.closest ? [raw(a), raw(b)] : [score(a), score(b)]
    return x < y || (x === y && a.tier < b.tier)
  }
  const order = [...pool].sort((a, b) => Number(!!b.front) - Number(!!a.front) || score(a) - score(b) || a.tier - b.tier)
  const best = order.find(a => pool.every(b => b === a || beats(a, b))) || order[0] || null
  const wild = pool.find(c => c.tier === 2)
  let chip = null
  if (best) {
    const rest = order.filter(c => c !== best)
    if (wild) chip = wild.alt || (best === wild ? rest[0]?.act : wild.act) || null
    else chip = rest[0]?.act || null
  }
  let primary = best ? best.act : null
  // 柜台：只在柜台前出现，原来的主键退成副键。
  if (counter === 'near' && (!best?.front || best.act === 'interact')) {
    chip = primary || chip
    primary = 'counter'
  }
  if (peer && !chip && !all.some(c => c.tier === 2)) chip = 'duel'
  return { primary, chip }
}

// 好友能不能当副键「邀请对战」：同屏（couch）不给（手记里照样能约）；单人的 AI 同伴、好友离线、已有邀请、
// 冷却中（婉拒或过期后 30 秒，服务端也拦）、谁在对战、自己在钓鱼、离得远都不给。
export const PEER_REACH = 48
export function peerAvailable({ couch, solo, trip, me, peer, region, busy, fishing, d }) {
  if (couch || solo || fishing || busy || !trip || trip.bot || trip.invited || trip.duelWait > 0) return false
  if (!peer || peer.offline || peer.region !== region || me?.battling || peer.battling) return false
  return d < PEER_REACH
}

// 互动目标 → 候选。人和路牌按「说话」档；已经站到长椅、秋千跟前（相邻一格，含斜角）时，旁边路过的野生伙伴不抢这一下，退成副键。
export const SEAT_STEP = 36
export function interactCandidate(pick) {
  if (!pick) return null
  const here = !!pick.id?.play && pick.d < SEAT_STEP
  return { act: 'interact', d: here ? 0 : pick.d, front: pick.front || here, tier: here || pick.kind === 'talk' || pick.kind === 'sign' ? 0 : 1 }
}

// 野生伙伴目标 → 候选。t：{ d, reach, down, mine, rate, reason, empty }。
export function wildCandidate(t) {
  if (!t) return null
  const throwable = !!t.rate && !t.empty
  const live = !!t.reach && (t.down ? !!t.mine && throwable : true)
  return { act: t.down ? 'throw' : 'challenge', d: t.d, front: t.front, tier: 2, closest: !!t.down && live,
    alt: !t.down && throwable && !t.reason ? 'throw' : null, alone: !live }
}

// 动作区的完整决定（field.js 的 layoutActions 只负责收集输入和摆按钮）：
//   o.interact  互动目标的候选（或 null）    o.wild  wildCandidate 的输入（或 null）
//   o.peer      peerAvailable 的输入（或 null）  o.counter  'near' | false   o.fishing  正在钓鱼
// 钓鱼时动作区整个让给收线 / 放生按钮。
export function decide(o, prev = null) {
  if (o.fishing) return { primary: null, chip: null }
  const cands = [o.interact, wildCandidate(o.wild)].filter(Boolean)
  return pickAction(cands, prev, o.counter || false, !!o.peer && peerAvailable(o.peer))
}

// 一个互动候选的附加信息和按钮小字。人物、亮光、坐船这些没有附加信息（extra 不给）。
// 动作本身就说清楚了的（抛绳、开门），小字不再重复写一遍。
export function offerText(detail, extra = {}) {
  const small = extra.detail ?? detail
  return { ...extra, detail: extra.verb && extra.verb === small ? '' : small }
}
// 互动键候选（field.js 的 offer）按 kind 决定按钮上的动词、图标和描边的形状、颜色。
// 人物和宝可梦沿精灵轮廓描，物体在脚下画细圈。
export const OFFER_KINDS = {
  talk: { verb: '对话', icon: 'talk', shape: 'person', color: 'talk' },
  spot: { verb: '查看', icon: 'look', shape: 'ring', color: 'talk' },
  sign: { verb: '查看', icon: 'look', shape: 'tile', color: 'talk' },
  inspect: { verb: '查看', icon: 'look', shape: 'desk', color: 'item' },
  furniture: { verb: '查看', icon: 'look', shape: 'furniture', color: 'item' },
  door: { verb: '进门', icon: 'door', shape: 'tile', color: 'item' },
  gym: { verb: '', icon: 'pick', shape: 'ring', color: 'item' },
  apprentice: { verb: '对话', icon: 'talk', shape: 'ring', color: 'talk' },
  route: { verb: '前往', icon: 'door', shape: 'ring', color: 'item' },
  glint: { verb: '调查', icon: 'pick', shape: 'ring', color: 'item' },
  tree: { verb: '摇树', icon: 'tree', shape: 'prop', color: 'item' },
  rock: { verb: '翻找', icon: 'pick', shape: 'prop', color: 'item' },
  fish: { verb: '钓鱼', icon: 'fish', shape: 'tile', color: 'item' },
  lava: { verb: '查看', icon: 'look', shape: 'tile', color: 'item' },
  skill: { verb: '', icon: 'skill', shape: 'obstacle', color: 'item' },
}
// 剧情地点的按钮：label 里自带动词的（「和阿岸说话」「看看脚印」）拆成动词和对象，免得写成「查看看看脚印」。
export function spotPrompt(label) {
  const talk = /^和(.+)说话$/.exec(label), seen = /^(?:查看|看看)(.+)$/.exec(label), go = /^去(.+)看看$/.exec(label)
  if (talk) return { verb: '对话', detail: talk[1], icon: 'talk' }
  if (seen) return { verb: '查看', detail: seen[1] }
  if (go) return { verb: '查看', detail: go[1] }
  const own = /^(.+?) · (.+)$/.exec(label)   // 「梳毛 · 雾面狐」：动词自己写
  return own ? { verb: own[1], detail: own[2] } : { detail: label }
}
// 头顶的按键提示：「F 进门」和「旧校舍」两段，中间用换行隔开传给画面，画的时候后一段小一点、淡一点。
// 太长会盖住人，超出的收成省略号。
const clip = (text, n) => { const s = [...text.replace(/\s+/g, ' ').trim()]; return s.length > n ? s.slice(0, n - 1).join('') + '…' : s.join('') }
export const overhead = (key, verb, detail = '') => key + ' ' + clip(verb, 10) + (detail.trim() ? '\n' + clip(detail, 8) : '')
export function drawOverhead(c, text, x, y, color, size) {
  const [main, detail = ''] = text.split('\n'), big = 'bold ' + size + 'px system-ui', small = Math.round(size * .86) + 'px system-ui'
  c.font = big
  const w = c.measureText(main).width
  c.font = small
  const d = detail ? c.measureText(detail).width : 0, gap = detail ? 6 : 0, left = x - (w + gap + d) / 2
  c.fillStyle = '#122b41e8'
  c.beginPath()
  c.roundRect(left - 6, y - 9, w + gap + d + 12, 14, 7)
  c.fill()
  c.textAlign = 'left'
  if (detail) {
    c.fillStyle = '#d3e4dc'
    c.fillText(detail, left + w + gap, y + 1.2)
  }
  c.font = big
  c.fillStyle = color
  c.fillText(main, left, y + 1.5)
}
// 野生宝可梦的轮廓颜色与其难度按钮一致。
export const DIFFICULTY_COLORS = { weak: '#91d397', medium: '#f8ce76', strong: '#f39b8c' }
// 其他颜色区分对话、物体、对战和投球。
export const FOCUS_COLORS = { talk: '#ffffff', item: '#4ff0ff', battle: '#ff6a2b', throw: '#ffcc1a', duel: '#ff6a2b' }

// 主键 → 要描边的东西。pick 是互动键选中的 offer。返回 null 表示不描。
export function focusFor(primary, pick, difficulty) {
  if (primary === 'challenge') return { shape: 'wild', color: DIFFICULTY_COLORS[difficulty] || FOCUS_COLORS.battle }
  if (primary === 'throw') return { shape: 'wild', color: DIFFICULTY_COLORS[difficulty] || FOCUS_COLORS.throw }
  if (primary === 'duel') return { shape: 'partner', color: FOCUS_COLORS.duel }
  // 商店柜台和屋里要查看的东西都在里屋的台子上。
  if (primary === 'counter') return { shape: 'desk', color: FOCUS_COLORS.item }
  if (primary === 'interact' && pick) {
    const k = OFFER_KINDS[pick.kind]
    if (k) return { shape: k.shape, color: FOCUS_COLORS[k.color] }
  }
  return null
}

// 对精灵的当前帧做一圈细描边，保留朝向、动作和换装后的实际轮廓。
let source, outline
function canvas(old, w, h) {
  const cv = old || document.createElement('canvas')
  if (cv.width < w || cv.height < h) {
    cv.width = Math.max(cv.width, w)
    cv.height = Math.max(cv.height, h)
  }
  return cv
}
export function traceOutline(c, drawOn, box, color, paint, alpha = 1) {
  const m = c.getTransform(), s = m.a
  const r = Math.max(1, Math.round(s * .7)), pad = r + 1
  const w = Math.ceil((box[2] - box[0]) * s) + pad * 2, h = Math.ceil((box[3] - box[1]) * s) + pad * 2
  source = canvas(source, w, h)
  outline = canvas(outline, w, h)
  const g = source.getContext('2d'), out = outline.getContext('2d')
  g.resetTransform()
  g.clearRect(0, 0, w, h)
  g.imageSmoothingEnabled = false
  g.setTransform(s, 0, 0, s, pad - box[0] * s, pad - box[1] * s)
  drawOn(g, () => paint(g))
  out.clearRect(0, 0, outline.width, outline.height)
  for (let i = 0; i < 8; i++) {
    const angle = i * Math.PI / 4
    out.drawImage(source, 0, 0, w, h, Math.round(Math.cos(angle)*r), Math.round(Math.sin(angle)*r), w, h)
  }
  out.globalCompositeOperation = 'source-in'
  out.fillStyle = color
  out.fillRect(0, 0, w, h)
  out.globalCompositeOperation = 'destination-out'
  out.drawImage(source, 0, 0, w, h, 0, 0, w, h)
  out.globalCompositeOperation = 'source-over'
  c.save()
  c.resetTransform()
  c.globalAlpha = alpha
  c.drawImage(outline, 0, 0, w, h, Math.round(s * box[0] + m.e) - pad, Math.round(s * box[1] + m.f) - pad, w, h)
  c.restore()
}
export function focusRing(c, x, y, w, h, color, alpha = 1) {
  c.save()
  c.globalAlpha = alpha
  c.strokeStyle = color
  c.lineWidth = 1.15
  c.beginPath()
  c.ellipse(x, y, w, h, 0, 0, Math.PI * 2)
  c.stroke()
  c.restore()
}
// 轻微的呼吸感；系统设置了减少动态就不闪。
const still = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches
export function pulse(t) {
  return still ? 1 : .86 + .14 * Math.sin(t * 5)
}
