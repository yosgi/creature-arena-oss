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
//   商店里的「自助柜台」就在里屋的台子上：站到台前它是主键；离得远只做一个不显眼的小副键。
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
    const [x, y] = a.closest || b.closest ? [raw(a), raw(b)] : [score(a), score(b)]
    return x < y || (x === y && a.tier < b.tier)
  }
  const order = [...pool].sort((a, b) => score(a) - score(b) || a.tier - b.tier)
  const best = order.find(a => pool.every(b => b === a || beats(a, b))) || order[0] || null
  const wild = pool.find(c => c.tier === 2)
  let chip = null
  if (best) {
    const rest = order.filter(c => c !== best)
    if (wild) chip = wild.alt || (best === wild ? rest[0]?.act : wild.act) || null
    else chip = rest[0]?.act || null
  }
  let primary = best ? best.act : null
  // 柜台：站到柜台前（counter === 'near'）才是主键，原来的主键退成副键；
  // 离得远只在副键空着时挂一个小副键，告诉你这里能买东西，不和主键抢。
  if (counter === 'near') {
    chip = primary || chip
    primary = 'counter'
  } else if (counter && !chip) chip = 'counter'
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

// 野生伙伴目标 → 候选。t：{ d, reach, down, mine, rate, reason, empty }。
export function wildCandidate(t) {
  if (!t) return null
  const throwable = !!t.rate && !t.empty
  const live = !!t.reach && (t.down ? !!t.mine && throwable : true)
  return { act: t.down ? 'throw' : 'challenge', d: t.d, tier: 2, closest: !!t.down && live,
    alt: !t.down && throwable && !t.reason ? 'throw' : null, alone: !live }
}

// 动作区的完整决定（field.js 的 layoutActions 只负责收集输入和摆按钮）：
//   o.interact  互动目标的候选（或 null）    o.wild  wildCandidate 的输入（或 null）
//   o.peer      peerAvailable 的输入（或 null）  o.counter  'near' | 'far' | false   o.fishing  正在钓鱼
// 钓鱼时动作区整个让给收线 / 放生按钮。
export function decide(o, prev = null) {
  if (o.fishing) return { primary: null, chip: null }
  const cands = [o.interact, wildCandidate(o.wild)].filter(Boolean)
  return pickAction(cands, prev, o.counter || false, !!o.peer && peerAvailable(o.peer))
}

// 互动键候选（field.js 的 offer）按 kind 决定按钮上的动词、图标和描边的形状、颜色。
// shape：sprite 类（person / partner / wild / prop / obstacle）沿着精灵轮廓描；没有形状可描的用 tile（圆角方框）或 ring（脚下光圈）。
export const OFFER_KINDS = {
  talk: { verb: '对话', icon: 'talk', shape: 'person', color: 'talk' },
  spot: { verb: '查看', icon: 'look', shape: 'ring', color: 'talk' },
  sign: { verb: '查看', icon: 'look', shape: 'tile', color: 'talk' },
  inspect: { verb: '查看', icon: 'look', shape: 'desk', color: 'item' },
  furniture: { verb: '查看', icon: 'look', shape: 'furniture', color: 'item' },
  door: { verb: '进门', icon: 'door', shape: 'tile', color: 'item' },
  route: { verb: '前往', icon: 'door', shape: 'ring', color: 'item' },
  glint: { verb: '调查', icon: 'pick', shape: 'ring', color: 'item' },
  tree: { verb: '摇树', icon: 'tree', shape: 'prop', color: 'item' },
  rock: { verb: '翻找', icon: 'pick', shape: 'prop', color: 'item' },
  fish: { verb: '钓鱼', icon: 'fish', shape: 'tile', color: 'item' },
  lava: { verb: '查看', icon: 'look', shape: 'tile', color: 'item' },
  skill: { verb: '', icon: 'skill', shape: 'obstacle', color: 'item' },
}
// 亮色在草地、沙地、夜色里都要显眼；外面再垫一圈深色，浅色地面上也看得清。
export const FOCUS_COLORS = { talk: '#ffffff', item: '#4ff0ff', battle: '#ff6a2b', throw: '#ffcc1a', duel: '#ff6a2b' }

// 主键 → 要描边的东西。pick 是互动键选中的 offer。返回 null 表示不描。
export function focusFor(primary, pick) {
  if (primary === 'challenge') return { shape: 'wild', color: FOCUS_COLORS.battle }
  if (primary === 'throw') return { shape: 'wild', color: FOCUS_COLORS.throw }
  if (primary === 'duel') return { shape: 'partner', color: FOCUS_COLORS.duel }
  // 商店柜台和屋里要查看的东西都在里屋的台子上。
  if (primary === 'counter') return { shape: 'desk', color: FOCUS_COLORS.item }
  if (primary === 'interact' && pick) {
    const k = OFFER_KINDS[pick.kind]
    if (k) return { shape: k.shape, color: FOCUS_COLORS[k.color] }
  }
  return null
}

// ---- 描边绘制 ----
// 把目标这一帧单独画到小画布上（只画精灵本身），用位移叠加把轮廓向外扩 r 像素，涂色后挖掉原图，剩下一圈边。
// 全程只用 drawImage / fillRect，不读回像素，GPU 上一次十几次小图拷贝；静止的东西（树、石头、障碍）按 key 缓存。
const RING = Array.from({ length: 12 }, (_, i) => [Math.cos(i * Math.PI / 6), Math.sin(i * Math.PI / 6)])
let src = null, tmp = null, shared = null
const cache = new Map()
function canvas(old, w, h) {
  const cv = old || document.createElement('canvas')
  if (cv.width < w || cv.height < h) { cv.width = Math.max(cv.width, w); cv.height = Math.max(cv.height, h) }
  return cv
}
function dilate(into, from, w, h, r, color) {
  const g = into.getContext('2d')
  g.globalCompositeOperation = 'source-over'
  // 只处理用得到的 w×h 一块（画布会被更大的目标撑大，没必要每次清整张）。from 的整张在 traceOutline 里清过，位移时不会带进旧像素。
  g.clearRect(0, 0, w, h)
  for (const [x, y] of RING) g.drawImage(from, 0, 0, w, h, Math.round(x * r), Math.round(y * r), w, h)
  g.globalCompositeOperation = 'source-in'
  g.fillStyle = color
  g.fillRect(0, 0, w, h)
  g.globalCompositeOperation = 'source-over'
}
// box：世界坐标 [左, 上, 右, 下]，要能装下整个精灵。paint(g) 在世界坐标里画目标。
export function traceOutline(c, drawOn, box, color, paint, alpha = 1, key = null) {
  const m = c.getTransform(), s = m.a
  const r = Math.max(2, Math.round(s * 1.5)), halo = r + Math.max(2, Math.round(s)), pad = halo + 1
  const w = Math.ceil((box[2] - box[0]) * s) + pad * 2, h = Math.ceil((box[3] - box[1]) * s) + pad * 2
  const id = key && key + '|' + s + '|' + color
  let hit = id && cache.get(id)
  if (!hit) {
    src = canvas(src, w, h)
    const g = src.getContext('2d')
    g.setTransform(1, 0, 0, 1, 0, 0)
    g.clearRect(0, 0, src.width, src.height)
    g.imageSmoothingEnabled = false
    g.setTransform(s, 0, 0, s, pad - box[0] * s, pad - box[1] * s)
    drawOn(g, () => paint(g))
    g.setTransform(1, 0, 0, 1, 0, 0)
    tmp = canvas(tmp, w, h)
    const out = id ? canvas(null, w, h) : (shared = canvas(shared, w, h))
    const o = out.getContext('2d')
    o.clearRect(0, 0, w, h)
    dilate(tmp, src, w, h, halo, '#0b1a22')
    o.globalAlpha = .85
    o.drawImage(tmp, 0, 0)
    o.globalAlpha = 1
    dilate(tmp, src, w, h, r, color)
    o.drawImage(tmp, 0, 0)
    o.globalCompositeOperation = 'destination-out'
    o.drawImage(src, 0, 0)
    o.globalCompositeOperation = 'source-over'
    hit = { out, x: box[0] - pad / s, y: box[1] - pad / s, w, h }
    if (id) {
      if (cache.size > 24) cache.delete(cache.keys().next().value)
      cache.set(id, hit)
    }
  }
  c.save()
  c.setTransform(1, 0, 0, 1, 0, 0)
  c.globalAlpha = alpha
  c.drawImage(hit.out, 0, 0, hit.w, hit.h, Math.round(m.a * hit.x + m.e), Math.round(m.d * hit.y + m.f), hit.w, hit.h)
  c.restore()
}
// 没有形状可描的目标：圆角方框（路牌、门、水面）或脚下光圈（地点、亮光）。同样先垫深色再描亮色。
export function frameOutline(c, shape, x, y, w, h, color, alpha = 1) {
  c.save()
  c.globalAlpha = alpha
  for (const [style, width] of [['#0b1a22d9', 4.5], [color, 2.2]]) {
    c.strokeStyle = style
    c.lineWidth = width
    c.beginPath()
    if (shape === 'ring') c.ellipse(x, y, w, h, 0, 0, Math.PI * 2)
    else c.roundRect(x, y, w, h, 4)
    c.stroke()
  }
  c.restore()
}
// 轻微的呼吸感；系统设置了减少动态就不闪。
const still = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches
export function pulse(t) {
  return still ? 1 : .86 + .14 * Math.sin(t * 5)
}
