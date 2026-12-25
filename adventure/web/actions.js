// The single field action button: of everything within reach, put the most pressing one on the
// large bottom-right button, with at most one small secondary button (the "chip"). Selection,
// outline colours and outline drawing live here; field.js gathers candidates and places buttons.
//
// Candidate = { act, d, tier, closest?, alt?, alone? }
//   act      'interact' | 'challenge' | 'throw' (#inspectPlace / #challenge / #throwBall)
//   d        distance to the player in pixels
//   tier     0 = people and signs; 1 = story spots, doors, items, trees, rocks, fishing; 2 = wild
//   closest  a wild creature you knocked down and can throw at: beats everything if nearest
//   alt      a second thing the wild creature allows (standing but catchable by stealth: 'throw')
//   far      somebody a step out of reach: only when no creature can be battled or thrown at
//   alone    visible but not possible yet: shown greyed out, only when nothing else is near
//
// Rules:
// 1. A tier is a bounded distance bonus (24 px for people and signs, 12 px for spots, doors and
//    items), not a priority: a creature beside you still beats a door 80 px away.
// 2. A knocked-down creature competes on its real distance.
// 3. People, signs, doors and what belongs to a story (first) come before a standing creature, whatever
//    the distances, unless one looks at the creature and not at them. Battling is then on the chip.
// 4. The previous choice gets KEEP_ACTION px off, so the button does not flicker between equals.
//
// The chip is "throw" when a stealth throw is possible, otherwise the runner-up action. A duel
// invitation only appears there when no wild creature is near (see peerAvailable). A shop's
// self-service counter is primary only right in front of it. Invitations from a friend never use
// this area: they are answered on their own bar, or with Y.

import { tr } from './i18n.js'
export const KEEP_ACTION = 12
export const TIER_BONUS = [24, 12, 0]

export function pickAction(cands, prev = null, counter = false, peer = false) {
  const all = cands.filter(Boolean)
  const close = all.filter(c => !c.alone && !c.far), live = close.length ? close : all.filter(c => !c.alone)
  const pool = live.length ? live : all.filter(c => c.alone).slice(0, 1)
  const raw = c => c.d - (c.act === prev ? KEEP_ACTION : 0)
  const score = c => raw(c) - (TIER_BONUS[c.tier] ?? 0)
  const beats = (a, b) => {
    if (!!a.front !== !!b.front) return !!a.front
    if (a.first && b.tier === 2 && !b.closest || b.first && a.tier === 2 && !a.closest) return !!a.first
    const [x, y] = a.closest || b.closest ? [raw(a), raw(b)] : [score(a), score(b)]
    return x < y || (x === y && a.tier < b.tier)
  }
  const order = [...pool].sort((a, b) => Number(!!b.front) - Number(!!a.front) || (beats(a, b) ? -1 : beats(b, a) ? 1 : 0) || score(a) - score(b) || a.tier - b.tier)
  const best = order.find(a => pool.every(b => b === a || beats(a, b))) || order[0] || null
  const wild = pool.find(c => c.tier === 2)
  let chip = null
  if (best) {
    const rest = order.filter(c => c !== best)
    if (wild) chip = wild.alt || (best === wild ? rest[0]?.act : wild.act) || null
    else chip = rest[0]?.act || null
  }
  let primary = best ? best.act : null
  // The counter only shows up right in front of it, and pushes the primary action to the chip.
  if (counter === 'near' && (!best?.front || best.act === 'interact')) {
    chip = primary || chip
    primary = 'counter'
  }
  if (peer && !chip && !all.some(c => c.tier === 2)) chip = 'duel'
  return { primary, chip }
}

// Whether "challenge your friend" may use the chip. Not in couch play (the journal still offers
// it), nor with an AI partner, an offline friend, a pending invitation, during a scene of
// either, during the 30 s cooldown (also enforced by the server), in a battle, while fishing, or too
// far away.
export const PEER_REACH = 48
export function peerAvailable({ couch, solo, trip, me, peer, region, busy, fishing, d }) {
  if (couch || solo || fishing || busy || !trip || trip.bot || trip.invited || trip.duelWait > 0 || trip.hush?.some(Boolean)) return false
  if (!peer || peer.offline || peer.region !== region || me?.battling || peer.battling) return false
  return d < PEER_REACH
}

// Interaction target to candidate. People and signs use the "talk" tier. Once you stand next to a
// bench or swing (one tile, diagonals included) a passing creature drops to the chip.
export const SEAT_STEP = 36
const PLAIN = ['tree', 'rock', 'fish', 'lava', 'glint', 'skill'] // these are everywhere, creatures too
export function interactCandidate(pick) {
  if (!pick) return null
  if (pick.doorway) return { act: 'interact', d: -99, front: true, tier: 0, doorway: true }   // before everything, see promptNear
  const here = !!pick.id?.play && pick.d < SEAT_STEP
  return { act: 'interact', far: !!pick.far, first: !pick.far && !PLAIN.includes(pick.kind) && (!pick.id?.play || here), d: here ? 0 : pick.d, front: pick.front || here, tier: here || pick.kind === 'talk' || pick.kind === 'sign' ? 0 : 1 }
}

// Wild target { d, reach, down, rate, reason, empty } to candidate.
export function wildCandidate(t) {
  if (!t) return null
  const throwable = !!t.rate && !t.empty
  const live = !!t.reach && (!t.down || throwable)
  return { act: t.down ? 'throw' : 'challenge', d: t.d, front: t.front, tier: 2, closest: !!t.down && live,
    alt: !t.down && throwable && !t.reason ? 'throw' : null, alone: !live }
}

// Full decision for the action area:
//   o.interact  interaction candidate or null    o.wild      wildCandidate input or null
//   o.peer      peerAvailable input or null      o.counter   'near' | false
//   o.fishing   while fishing the area belongs to the reel / release buttons
// The answer is { primary, chip }, and door: true while the small key is the way out of a doorway.
export function decide(o, prev = null) {
  if (o.fishing) return { primary: null, chip: null }
  // A creature knocked down in front of somebody in a doorway is there for a few seconds only: the
  // throw keeps the large key and the way through is on the small one. Then it is up again, so
  // nobody is locked in.
  const wild = wildCandidate(o.wild), last = o.interact?.doorway && wild?.closest && wild.front
  const cands = [last ? { ...o.interact, d: wild.d + 1, front: false } : o.interact, wild].filter(Boolean)
  const r = pickAction(cands, prev, o.counter || false, !!o.peer && peerAvailable(o.peer))
  // Nothing that asks for the small key later may take the only way out (pickMate, ballChip, pickRide).
  if (last) r.door = true
  return r
}

// A partner further back in the party wants to come out (stories/eggs.py): it takes the small key
// from everything but a wild creature, an invitation of the friend and the way out of a doorway.
export function ballChip(r, { ball, quiet }) {
  if (ball && !quiet && !r.door && !['throw', 'challenge', 'mate'].includes(r.chip)) r.chip = 'ball'
}

// The friend is in a battle close by: joining takes the large key, whatever else is near, and what was
// on it goes to the small one. The hint above the head is read from the same button (controller.js).
// What finds no place there gets a third key as long as the battle is on: r.extra.
export function joinFirst(r, asked) {
  if (!asked) return
  if (r.primary && !r.door) { r.extra = r.chip; r.chip = r.primary }
  else r.extra = r.primary
  r.primary = 'join'
}
// Somebody who is just pressing the large key means what was on it: joining works a moment later.
export const JOIN_AFTER = 500 // ms

// Extra details and small print for an interaction. People, glints and boats have none, and an
// action that already explains itself (throw a rope, open the door) is not repeated.
export function offerText(detail, extra = {}) {
  const small = extra.detail ?? detail
  return { ...extra, detail: extra.verb && extra.verb === small ? '' : small }
}
// Verb, icon, outline shape and colour by offer kind (see promptNear in field/nearby.js). People and creatures
// are outlined along their sprite; objects get a thin ring at their base.
export const OFFER_KINDS = {
  talk: { verb: tr('对话'), icon: 'talk', shape: 'person', color: 'talk' },
  spot: { verb: tr('查看'), icon: 'look', shape: 'ring', color: 'talk' },
  sign: { verb: tr('查看'), icon: 'look', shape: 'tile', color: 'talk' },
  inspect: { verb: tr('查看'), icon: 'look', shape: 'desk', color: 'item' },
  furniture: { verb: tr('查看'), icon: 'look', shape: 'furniture', color: 'item' },
  door: { verb: tr('进门'), icon: 'door', shape: 'tile', color: 'item' },
  gym: { verb: '', icon: 'pick', shape: 'ring', color: 'item' },
  apprentice: { verb: tr('对话'), icon: 'talk', shape: 'ring', color: 'talk' },
  route: { verb: tr('前往'), icon: 'door', shape: 'ring', color: 'item' },
  glint: { verb: tr('调查'), icon: 'pick', shape: 'ring', color: 'item' },
  tree: { verb: tr('摇树'), icon: 'tree', shape: 'prop', color: 'item' },
  rock: { verb: tr('翻找'), icon: 'pick', shape: 'prop', color: 'item' },
  fish: { verb: tr('钓鱼'), icon: 'fish', shape: 'tile', color: 'item' },
  lava: { verb: tr('查看'), icon: 'look', shape: 'tile', color: 'item' },
  skill: { verb: '', icon: 'skill', shape: 'obstacle', color: 'item' },
}
// Story spot button. A label that already contains a verb is split into verb and object, so the
// button never reads "inspect look at footprints".
const HAN = /[\u3400-\u9fff]/
export function spotPrompt(label) {
  const talk = /^和(.+)说话$/.exec(label), seen = /^(?:查看|看看)(.+)$/.exec(label), go = /^去(.+)看看$/.exec(label)
  if (talk) return { verb: tr('对话'), detail: talk[1], icon: 'talk' }
  if (seen) return { verb: tr('查看'), detail: seen[1] }
  if (go) return { verb: tr('查看'), detail: go[1] }
  const own = /^(.+?) · (.+)$/.exec(label)   // "Brush · Hazefox": the label brings its own verb
  if (own) return { verb: own[1], detail: own[2] }
  // A translated label is a whole phrase, such as "Talk to Mia".
  return HAN.test(label) || !label ? { detail: label } : { verb: label, detail: '' }
}
// Overhead key prompt: verb and object, separated by a newline; the second part is drawn smaller
// and dimmer. Never cut off with dots: an object that would make the hint too long is left out, and
// the large button shows it in full.
const LONGEST = 17 // Chinese characters
const length = text => [...text].length / (HAN.test(text) ? 1 : 2.4) // Latin letters are narrower
export const overhead = (key, verb, detail = '') => {
  const [main, more] = [verb, detail].map(text => text.replace(/\s+/g, ' ').trim())
  return key + ' ' + main + (more && length(main) + length(more) <= LONGEST ? '\n' + more : '')
}
// Width of that hint with its background. second: the other trainer's key on the same hint.
export function overheadWidth(c, text, size, second = '') {
  const [main, detail = ''] = text.split('\n')
  c.font = 'bold ' + size + 'px system-ui'
  const w = c.measureText(main).width + (second ? c.measureText(second).width + 5 : 0)
  if (!detail) return w + 12
  c.font = Math.round(size * .86) + 'px system-ui'
  return w + 18 + c.measureText(detail).width
}
// second: { key, color } of the other trainer, right after the first key.
export function drawOverhead(c, text, x, y, color, size, second) {
  const [main, detail = ''] = text.split('\n'), big = 'bold ' + size + 'px system-ui', small = Math.round(size * .86) + 'px system-ui'
  c.font = big
  const key = second ? main.slice(0, main.indexOf(' ')) : '', one = key && c.measureText(key).width, two = second ? c.measureText(second.key).width + 5 : 0
  const w = c.measureText(main).width + two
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
  if (!second) return c.fillText(main, left, y + 1.5)
  c.fillText(key, left, y + 1.5)
  c.fillStyle = second.color
  c.fillText(second.key, left + one + 5, y + 1.5)
  c.fillStyle = '#fff6dc'
  c.fillText(main.slice(key.length), left + one + two, y + 1.5)
}
// Outline colours of wild creatures match their difficulty button.
export const DIFFICULTY_COLORS = { weak: '#91d397', medium: '#f8ce76', strong: '#f39b8c' }
// The remaining colours separate dialogue, objects, battles and throws.
export const FOCUS_COLORS = { talk: '#ffffff', item: '#4ff0ff', battle: '#ff6a2b', throw: '#ffcc1a', duel: '#ff6a2b' }

// Primary action to the thing to outline. pick is the offer chosen by the interact button. Null
// means no outline.
export function focusFor(primary, pick, difficulty) {
  if (primary === 'challenge') return { shape: 'wild', color: DIFFICULTY_COLORS[difficulty] || FOCUS_COLORS.battle }
  if (primary === 'throw') return { shape: 'wild', color: DIFFICULTY_COLORS[difficulty] || FOCUS_COLORS.throw }
  if (primary === 'duel') return { shape: 'partner', color: FOCUS_COLORS.duel }
  // Shop counters and things to inspect indoors sit on the desk at the back.
  if (primary === 'counter') return { shape: 'desk', color: FOCUS_COLORS.item }
  if (primary === 'interact' && pick) {
    const k = OFFER_KINDS[pick.kind]
    if (k) return { shape: k.shape, color: FOCUS_COLORS[k.color] }
  }
  return null
}

// Thin outline around the sprite's current frame, so facing, motion and outfit all match.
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
// A faint breathing effect, disabled by reduced motion.
const still = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches
export function pulse(t) {
  return still ? 1 : .86 + .14 * Math.sin(t * 5)
}
