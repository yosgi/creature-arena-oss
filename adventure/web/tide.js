// Tide Town on the map: Ampharos looking out to sea, what the five residents do with their hands, and
// the staging of scenes 1 to 4. The server says which scene runs (trip.tide, stories/tide_scenes.py)
// and this page plays it on the server's clock; gestures during a dialogue follow the line on screen.
// World coordinates, 24 px per tile; a person's feet are at the middle of the cell.
import { drawEmote, EMOTES } from './emotes.js'
import { clock } from './bay.js'
import { pat } from './dragon.js'
import { BITE, OPEN, SHUT, petSheet } from './dragon_head.js'
import { oneScreen, playsHere, running } from './world/ear.js'
import { folkAct, folkHop, folkLook, isFolk } from './tide_folk.js'
import { partner } from './maps/tide_town_state.js'
import { feed, within, show as holdUp, wave, write } from './gestures.js'

const T = 24, px = v => v * T + 12
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const ease = k => { k = clamp(k); return k * k * (3 - 2 * k) }
const mix = (a, b, k) => a + (b - a) * k
const toward = (dx, dy) => (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8

// ---- Small pictures, drawn once from letters ----
const INK = { k: '#2a2030', b: '#a5622f', B: '#d9924a', h: '#f6d08c', w: '#fff8e6', W: '#dccba6', r: '#d8503f', R: '#f58a6b', y: '#f0b92f', Y: '#ffe58a',
  g: '#7f8896', G: '#c3c9d3', n: '#3c4a63', m: '#3f7fa6', M: '#8cc8de', l: '#7d5238', L: '#c08a55', s: '#f1c9a2', e: '#4f9a5c' }
const PICTURES = {
  loaf: ['..kkkkkkk..', '.kBhhBhhBk.', 'kBBhBBhBBBk', 'kBBBBBBBBBk', 'kbBBBBBBBbk', '.kbbbbbbbk.', '..kkkkkkk..'],
  half: ['..kkkk.....', '.kBhhk.....', 'kBBhBwk....', 'kBBBBBwk...', 'kbBBBwk....', '.kbbbbk....', '..kkkk.....'],
  crumb: ['..........', 'b..h...b..', '..b...h...'],
  bun: ['.kkkk.', 'kBhhBk', 'kBBBBk', '.kkkk.'],
  camera: ['...kkk....', 'kkkkGkkkkk', 'knnnnnnnyk', 'kGGkkkGGGk', 'kGkMMwkGGk', 'knkMMMknnk', 'knnkkknnnk', 'kkkkkkkkkk'],
  page: ['kkkkkkk', 'kwwwwwk', 'kwwwwwk', 'kwwwwwk', 'kwwwwwk', 'kwwwwWk', 'kwwwWWk', 'kkkkkkk'],
  fold: ['kkkkkkkk', 'kwWwwWwk', 'kwwWWwwk', 'kwwwwwwk', 'kkkkkkkk'],
  tin: ['.kkkkkkkkkkkk.', 'kMMMMMMMMMMMMk', 'kmmmmmmmmmmmmk', 'kkkkkkkkkkkkkk', 'kmmmmYYYYmmmmk', 'kmMmYBhBBYmmmk', 'kmmmYBBhBYmmmk', 'kmmmmYYYYmmmmk', 'kkkkkkkkkkkkkk'],
  coat: ['..kkkkkk..', '.kYyyyyYk.', 'kYyyyyyyyk', 'kyykyykyyk', 'kyyyyyyyyk', 'kYyyyyyyyk', '.kyyyyyyk.', '..kkkkkk..'],
  notes: ['kkkkkkkk', 'kwwwkwwk', 'kwgwkwgk', 'kwwwkwwk', 'kwgwkwgk', 'kkkkkkkk'],
  boat: ['......k......', '.....kwk.....', '.....kwwk....', '....kwkwwk...', '....kwkwwwk..', '...kwwkwwwwk.', '..kkkkkkkkkk.', 'kkkkkkkkkkkkk', 'krrrrrrrrrrrk', '.kRrrrrrrrrk.', '..kkkkkkkkk..'],
  medal: ['.kk.kk.', '.krkrk.', '..kkk..', '.kYYyk.', 'kYyyyyk', 'kYyyyyk', '.kyyyk.', '..kkk..'],
  cup: ['kkkkkkkkk', 'kyYYyyyyk', '.kYyyyyk.', '.kYyyyyk.', '..kyyyk..', '...kyk...', '..kkkkk..', '..kyyyk..', '..kkkkk..'],
  moon: ['..kkkk..', '.kYYk...', 'kYYk....', 'kYYk....', 'kYYYk..k', '.kYYYkYk', '..kkkkk.'],
  sea: ['...kkk...', '..kMMMk..', '.kMMkkMk.', 'kMMk..kk.', 'kMMk....k', 'kMMMkkkMk', 'kmmmmmmmk', 'kkkkkkkkk'],
  milk: ['..kkk..', '..kGk..', '.kwwwk.', 'kwwwwwk', 'kwMMMwk', 'kwwwwwk', 'kwwwwwk', 'kkkkkkk'],
  coin: ['.kkk.', 'kYyyk', 'kYyyk', 'kyyyk', '.kkk.'],
  lamb: ['k.....k', 'kykkkyk', '.kyyyk.', 'kykykyk', 'kyyyyyk', '.kyryk.', '..kkk..'],
}
const baked = new Map()
function picture(name) {
  if (baked.has(name)) return baked.get(name)
  const rows = PICTURES[name], canvas = document.createElement('canvas')
  canvas.width = rows[0].length; canvas.height = rows.length
  const g = canvas.getContext('2d')
  rows.forEach((row, y) => [...row].forEach((k, x) => { if (INK[k]) { g.fillStyle = INK[k]; g.fillRect(x, y, 1, 1) } }))
  baked.set(name, canvas)
  return canvas
}
// The middle of the lower edge is at x, y.
const put = (c, name, x, y) => { const p = picture(name); c.drawImage(p, Math.round(x - p.width / 2), Math.round(y - p.height)) }

// A thought: a white bubble with one picture.
function thought(c, name, x, y, since) {
  const p = picture(name), w = p.width + 10, h = p.height + 8, k = ease(since * 6)
  if (k <= 0) return
  c.save()
  c.translate(Math.round(x + 15), Math.round(y - 47 + Math.sin(since * 2) * 1.2))
  c.scale(k, k)
  const box = (a, b, m, n, color) => { c.fillStyle = color; c.fillRect(a, b, m, n) }
  box(-3, -h + 1, w + 2, h - 2, INK.k); box(-1, -h - 1, w - 2, h + 2, INK.k); box(-2, -h, w, h, INK.k)
  box(-1, -h, w - 2, h, '#fffdf4'); box(-2, -h + 2, w, h - 4, '#fffdf4')
  for (const [a, b, r] of [[-4, 4, 4], [-9, 9, 3]]) { box(a - 1, b - 1, r + 2, r + 2, INK.k); box(a, b, r, r, '#fffdf4') }
  c.drawImage(p, 3, -h + 4)
  c.restore()
}

// ---- What the line on screen asks for ----
// {line: {A, B: pose or thought of the two, who: thought over the speaker}}. A thought is a picture and
// belongs to whoever speaks. A panel with other words in another situation has a row of its own (rows()).
const POSES = new Set(['tie', 'jog', 'hop', 'wave', 'yawn', 'kneel', 'page', 'show'])
const CUES = {
  tide_opening: [{ B: 'tie' }, { A: ['jog', 'medal'], B: 'tie' }, { B: 'moon' }, { A: 'yawn' }, { B: 'cup' }, { A: 'hop' }, { B: 'hop' }, { A: ['jog', 'sea'], B: 'jog' }],
  tide_quest: [],
  tide_quest_ask: [{ who: 'loaf' }, { who: 'loaf' }],
  meet: [{ B: 'kneel' }, { B: 'kneel' }, { A: 'wave', B: 'kneel' }, {}, { A: ['hop', 'sea'] }, { B: 'hop' }],
  tide_reveal: [{ who: 'medal' }, { A: ['hop', 'medal'] }, { B: 'lamb' }, { who: 'boat' }, { who: 'lamb' }, { A: 'boat' }, { B: 'loaf' }, {}],
  back: [{ B: 'kneel' }, { A: 'boat', B: 'kneel' }, { B: ['kneel', 'loaf'] }, {}],
  tide_outcome: [{ B: 'kneel' }, { B: 'kneel' }, { A: 'loaf', B: 'kneel' }, {}],
  tide_outcome_keep: [{}, { A: 'loaf' }, { B: 'loaf' }],
  dragon_photo: [{ who: 'camera' }, {}, {}, {}, {}],
  dragon_print: [{}, {}, {}, {}, { A: 'boat' }],
  tide_letter: [{}, {}, { who: 'page' }],
  tide_letter_again: [{ who: 'page' }],
  tide_letter_same: [{ A: 'page', B: 'page' }, { A: 'page', B: 'page' }, { A: 'show', B: 'show' }, { A: 'show', B: 'show' }, { A: ['show', 'hop'], B: 'show' }, { A: 'show', B: 'show' }, {}],
  tide_departure: [{ A: 'medal' }, { B: 'medal' }, { B: 'milk' }, { A: 'jog' }],
}
const rows = (key, tide) => CUES[key === 'tide_quest' && tide?.asks ? 'tide_quest_ask'
  : key === 'tide_outcome' && tide?.kept ? 'tide_outcome_keep' : key === 'tide_letter' && tide?.again ? 'tide_letter_again' : key]
const NEAR_DRAGON = new Set(['meet', 'back', 'lamplight', 'tide_outcome', 'dragon_photo', 'dragon_print', 'tide_letter', 'tide_letter_same'])
const now = { key: '', line: -1, since: 0 }
let sated = null // {at: which meal, eaten, since}: ended on this page, because the words say that it sits up
let posed = -9 // when the last words before the picture went; the scene itself comes a moment later
let show = null // what this frame shows, set by begin()

// From this line on it sits between them and looks into the camera.
const upright = (key, line) => key === 'dragon_photo' && line >= 3
// Far from each other only one of them speaks (tide_cast_lines), so nobody acts out the friend's lines.
const apart = ([a, b]) => !a || !b || Math.hypot(a[0] - b[0], a[1] - b[1]) > 168
// Once per camera, before anything is drawn. players: [x, y] of each trainer here, or null.
export function begin(trip, talks, players, t) {
  const tide = trip?.tide
  const spot = trip?.spots?.find(s => s.id === 'lamplight')
  const talk = talks.find(o => o.spot === 'lamplight' || CUES[o.spot])
  let key = talk?.spot || ''
  if (key === 'lamplight') key = tide?.heard ? spot && !spot.done ? 'back' : key : tide && !tide.met ? 'meet' : key
  const line = talk?.line ?? -1
  if (now.key !== key || now.line !== line) {
    if (upright(now.key, now.line) && !key) posed = t
    Object.assign(now, { key, line, since: t })
  }
  const cook = trip?.eggs?.scene?.cast.partner
  partner.at = cook?.at || null
  partner.big = cook?.form === 'charizard'
  if (!tide && !key) return show = null
  const at = tide?.scene || tide?.moment ? clock(tide, t) : 0
  const scene = tide?.scene && { ...tide.scene, age: Math.max(0, at - tide.scene.at) }
  const moment = tide?.moment && { ...tide.moment, age: Math.max(0, at - tide.moment.at) }
  show = { tide: tide || {}, scene, moment, key, line, age: t - now.since, cue: !scene && !apart(players) && rows(key, tide)?.[line] || {}, players, t, talk,
    dragon: spot && [px(spot.x), px(spot.y)], spot, acts: tide?.acts || {} }
  // While the bread is being eaten the words are already on screen.
  // Called away in the middle (until), it stops where it was, sits up, and does not go on afterwards.
  const eat = scene?.kind === 'feed' ? scene : moment?.kind === 'eat' ? moment : null
  if (eat && eat.age < 14 && eat.until === undefined && upright(key, line) && sated?.at !== eat.at) sated = { at: eat.at, eaten: eat.age, since: t }
  const own = eat && sated?.at === eat.at ? sated : null
  const since = own ? t - own.since : eat?.until === undefined ? -1 : at - eat.until
  show.eating = !eat || since >= RISE ? null : since < 0 ? eat.age : own ? own.eaten : Math.max(0, eat.until - eat.at)
  show.rise = show.eating !== null && since >= 0 ? since : null
  return show
}

// ---- The camera ----
// Scenes at the lighthouse are about Ampharos and the sea in front of it: the view moves there, low
// enough that the dialogue box covers only water. The third value says that they lead it. In a merged view (merged) both cameras move alike.
const lean = {}
const LOOK = [[0, 0], [1.5, 0], [2.7, 1], [3.7, 1], [4.8, 0]]
export function camera(me, cx, cy, t, merged) {
  const s = show, slot = merged ? 'both' : me, l = lean[slot] ||= { k: 0, t, at: null }
  const dt = clamp(t - l.t, 0, .1)
  l.t = t
  const near = s?.dragon && (merged ? [0, 1] : [me]).every(i => s.players[i] && Math.hypot(s.players[i][0] - s.dragon[0], s.players[i][1] - s.dragon[1]) < 300)
  const want = near && (s.scene || NEAR_DRAGON.has(s.key))
  if (s?.dragon) l.at = s.dragon
  l.k = clamp(l.k + (want ? dt : -dt) * 1.3)
  if (!l.k || !l.at) return [cx, cy, false]
  let [x, y] = l.at
  y += 30
  if (near && s.scene?.kind === 'sea') {
    const n = Math.max(1, LOOK.findIndex(q => q[0] > s.scene.age)), a = LOOK[n - 1], b = LOOK[n]
    const k = ease(mix(a[1], b[1], (s.scene.age - a[0]) / (b[0] - a[0])))
    x += 40 * k; y += 20 * k // Ampharos stays at the upper edge: it is about what it looks at
  }
  return [mix(cx, x, ease(l.k)), mix(cy, y, ease(l.k)), l.k > .5]
}

// ---- Ampharos ----
// The frames of its sheets: 0 sits with its head low, 1 stands up, 2 looks up high.
const SEA = 7
const PASS = { every: 46, across: 20 }
// A sail far out, now and then: it gets up, follows it, and sits down again when it was the wrong one.
const passing = t => { const k = (t % PASS.every) / PASS.across; return k < 1 ? k : null }
const sailAt = k => [px(4 + 40 * k), px(42.6)]
// Every loaf the same way: a look at it, up to the mouth, a bite with the eyes shut, chewing, the rest.
// {n: which loaf, frame: the face, dip, up: how far the loaf is at the mouth, whole, gone}
const MOUTH = [21, -20] // from its feet, with the head down to the right
const LOAF = { from: 2.4, each: 3.8 }
export function bite(eating) {
  const n = Math.min(2, Math.floor((eating - LOAF.from) / LOAF.each)), k = eating - LOAF.from - n * LOAF.each
  const bites = k > 1.3 && k < 1.6 || k > 2.5 && k < 2.8, chews = k >= 1.6 && !bites
  return { n, frame: k < 1.1 ? OPEN : bites ? BITE : SHUT, dip: chews && Math.sin(k * 14) > 0 ? 1 : 0,
    up: ease((k - .75) * 2.6), whole: k < 1.45, gone: k > 2.65, chews }
}
// Somebody takes a picture, writes, or wants to pet it: the rest goes down in one gulp, then the head
// comes up. What the scene wants of it comes after that. The same second as RISE in tide_scenes.py.
export const RISE = 1
// How far loaf n is on its way to the mouth, since seconds after it was called; 1: swallowed.
export function gulp(eating, n, since) {
  const now = eating >= LOAF.from ? bite(eating) : { n: 0, up: .4 }
  if (n < now.n || eating >= 14 || n === now.n && now.gone) return 1
  return mix(n === now.n ? now.up : 0, 1, ease((since - (n - now.n) * .1) / .3))
}
export function drawAmpharos(art, c, x, y, t, scale, friend) {
  const s = show
  if (!s || !art.imgs.lampIdle) return false
  y = Math.round(y)
  let face = SEA, frame = 0, glow = .45 + .15 * Math.sin(t * 1.3), dip = 0, emote = 0, bowed = null // bowed: the face of the lowered head (dragon_head.js)
  const scene = s.scene, age = scene?.age ?? 0, still = !scene && s.eating === null
  if (s.rise !== null) {
    face = 6; frame = 1; glow = .9
    if (s.eating >= 14 || s.rise > .88) face = 7
    else if (s.rise < .7) { bowed = s.rise < .5 ? OPEN : SHUT; dip = s.rise > .58 ? 1 : 0 }
  } else if (s.eating !== null) {
    if (s.eating < 1.3) frame = 0
    else if (s.eating < 2.4) { face = 6; frame = 1; glow = .8 }
    else if (s.eating < 14) { const now = bite(s.eating); face = 6; bowed = now.frame; dip = now.dip; glow = .9 }
    else { face = 0; frame = 1; glow = 1; emote = EMOTES.heart }
  } else if (scene?.kind === 'sit') {
    // It bends down to them, has a look at both and then stays there with its eyes shut.
    if (age > 2 && age < 5.2) { face = 6; frame = 1; glow = 1; if (age > 2.3 && age < 4.9) bowed = age < 3.3 ? OPEN : SHUT }
  } else if (scene?.kind === 'shoot') {
    frame = age > 3.3 && age < 4 ? 2 : 1; glow = 1
    face = 0 // as in the last words before it
  } else if (scene?.kind === 'write') {
    frame = 1; glow = .9
    face = age < 1.4 ? SEA : Math.floor(age / 1.6) % 2 ? 6 : 2
  } else if (s.key === 'back' && s.line >= 3) {
    face = s.age < .5 ? SEA : s.age < .9 ? 6 : 5; frame = 1; glow = 1
    if (s.age > 1) emote = EMOTES.note
  } else if (['dragon_photo', 'dragon_print', 'tide_letter', 'tide_letter_same'].includes(s.key)) {
    frame = 1; face = upright(s.key, s.line) ? 0 : 7; glow = .9
  } else if (!s.key && s.t - posed >= 0 && s.t - posed < .8) {
    face = 0; frame = 1; glow = .9
  } else if (friend !== null) {
    face = friend; frame = 1; glow = .9
    // Whoever talks to it is greeted: the lamp twice, then the head comes down to them.
    if (s.key === 'lamplight' && s.tide.heard) {
      if (s.age < 1.2) glow = Math.sin(s.age * 10.5) > 0 ? 1 : .2
      else if (s.age < 4.2 && friend % 4) { face = friend < 4 ? 2 : 6; bowed = OPEN }
    }
  }
  if (still && friend === null && !s.key) {
    const k = passing(t)
    if (k !== null && k > .2) {
      const [bx] = sailAt(k)
      frame = 1; face = bx < x - 60 ? 1 : bx > x + 60 ? 7 : 0
      glow = Math.sin(t * 6) > 0 ? 1 : .3  // the light on its tail calls the boat
    } else if (t % PASS.every < PASS.across + 2.4) { dip = 1; glow = .15 }
  }
  const [dx, dy] = { 0: [0, -8], 1: [9, -12], 2: [13, -12], 5: [9, -7], 6: [-13, -12], 7: [-9, -12] }[face] || [0, -8]
  c.save()
  c.globalAlpha *= glow
  art.glow(x + dx * scale, y + dy * scale, 24, '#ffd77acc')
  c.restore()
  if (bowed !== null && petSheet(art)) art.sprite('lamp', x, y + dip, face, 'Pet', scale, (bowed + .5) / 10, false, true)
  else art.sprite('lamp', x, y + dip, face, 'Idle', scale, (frame + .5) / 6, false, true)
  if (emote) drawEmote(c, emote, x, y, t, 52)
  return true
}

// ---- The two trainers ----
function poseOf(i) {
  const s = show
  if (!s || !s.players[i]) return null
  const { scene } = s, hand = pat(s.spot?.act, i, s.t)
  if (hand) return { kind: 'pat', ...hand }
  if (scene?.seats.includes(i)) {
    if (scene.age < 1.15) return null
    if (scene.kind === 'feed') return { kind: 'kneel', face: i ? 1 : 7 }
    if (scene.kind === 'sit') return { kind: 'sit', face: 0 }
    if (scene.kind === 'write') return { kind: scene.age > 6.4 ? 'show' : 'page', face: 0, busy: true }
    return null
  }
  const own = [s.cue[i ? 'B' : 'A']].flat().find(k => POSES.has(k))
  if (own) return { kind: own }
  // While they talk they look at each other, or at Ampharos when it is about it.
  if (!CUES[s.key] || s.scene) return null
  const [x, y] = s.players[i], to = NEAR_DRAGON.has(s.key) ? s.dragon : s.players[1 - i]
  return to && Math.hypot(to[0] - x, to[1] - y) < 160 ? { kind: 'look', face: toward(to[0] - x, to[1] - y) } : null
}
// Whoever has a hand on Ampharos is drawn over it, though they stand a little further back.
export const nearer = i => show?.players[i] && pat(show.spot?.act, i, show.t) ? 20 : 0
const side = i => { const s = show, a = s.players[i], b = s.players[1 - i]; return a && b && a[0] > b[0] ? 1 : -1 }
// Draw this trainer in the pose of the moment. False when they stand as usual.
export function drawTrainer(art, c, i, look, x, y, face, t) {
  const pose = poseOf(i)
  if (!pose) return false
  const s = show, { kind } = pose, other = s.players[1 - i]
  if (kind === 'look') return art.hero(look, x, y, pose.face, null, 1), true
  if (kind === 'jog') return art.hero(look, x, y, other && s.key !== 'tide_opening' ? face : 6, t * 11, 1), true
  if (kind === 'hop') return art.hero(look, x, y - Math.abs(Math.sin(Math.min(s.age, 1) * Math.PI * 2)) * 7, face, null, 1), true
  if (kind === 'yawn') { art.hero(look, x, y, 0, null, 1); drawEmote(c, EMOTES.sleep, x, y, t, 40); return true }
  const low = art.stowed(look), hold = (g, turn) => art.hero(low, x, y, turn, null, 1, g.hands, g.low)
  if (kind === 'pat') return hold({ hands: pose.hand && [within(pose.hand), null], low: null }, pose.side < 0 ? 6 : 2), true
  if (kind === 'wave') { const up = wave(face, t); return art.hero(look, x, y, face, null, 1, up.hands), true }
  if (kind === 'sit') return hold({ hands: null, low: 'sit' }, 0), true
  if (kind === 'kneel') {
    // On one knee beside Ampharos; the first loaf is held out to it.
    const turn = pose.face ?? (s.dragon ? toward(s.dragon[0] - x, s.dragon[1] - y) : 0), age = s.scene?.kind === 'feed' ? s.scene.age : 99
    const g = feed(turn, age < 90 ? ease((age - 1.2) * 2) : .55 + .12 * Math.sin(t * 1.6 + i))
    hold(g, turn)
    if (i && age < 2.5 && g.hands[0]) put(c, 'loaf', x + g.hands[0][0] * 1.25, y + g.hands[0][1])
    return true
  }
  if (kind === 'tie') {
    // Both hands at the laces of the boot in front.
    const pull = Math.round(Math.sin(t * 8))
    hold({ hands: [[-6, -3], [-1, -3]], low: 'crouch' }, 0)
    c.fillStyle = '#fffdf4'
    for (const d of [-1, 1]) { c.fillRect(x - 4 + d * 2, y - 3, 1, 2); c.fillRect(x - 4 + d * (4 + pull), y - 5, 1, 2); c.fillRect(x - 4 + d * 3, y - 4, 1, 1) }
    return true
  }
  // Held up for the other to read: the player only sees the back of the sheet.
  if (kind === 'show') {
    const to = -side(i), g = holdUp(to, t + i), hand = g.hands[to < 0 ? 0 : 1]
    hold(g, 0); put(c, 'page', x + hand[0] + to, y + hand[1] + 1)
    return true
  }
  // Writing with the sheet in the lap; it stays blank here. The other one covers it as soon as
  // somebody peeks.
  const age = pose.busy ? s.scene.age : 0, peek = i === 1 && age > 3.2 && age < 4.6 ? side(1) : 0, hidden = i === 0 && age > 3.5 && age < 4.8
  if (peek) {
    art.hero(low, x - peek * 2, y, peek > 0 ? 2 : 6, null, 1, [[-peek * 6, -5], null], 'sit')
    put(c, 'page', x + peek * 3, y - 1)
    drawEmote(c, EMOTES.question, x, y, t, 34)
    return true
  }
  const g = hidden ? { hands: [[2, -6], [-3, -5]], low: 'write' } : write(0, t + i * 2, !!pose.busy)
  hold(g, 0)
  if (hidden) {
    c.save(); c.beginPath(); c.rect(x - 9, y - 3, 18, 5); c.clip(); put(c, 'page', x, y + 1); c.restore()
    drawEmote(c, EMOTES.alert, x, y, t, 34)
    return true
  }
  put(c, 'page', x + 2, y)
  const [a, b] = g.hands[0], skin = art.wearColors(look).skin
  c.fillStyle = INK.k; c.fillRect(x + a, y + b - 5, 3, 6)
  c.fillStyle = INK.y; c.fillRect(x + a + 1, y + b - 4, 1, 5)
  c.fillStyle = skin; c.fillRect(x + a, y + b, 2, 2)
  return true
}

// ---- Residents ----
export const LOOKS = { 弥生: [9, 'grandpa'], 老汀: [20, 'fisher'], 麦子: [11, 'baker'] }
const PLAYERS = ['乔叔', '老汀'], LEADER = '海音' // i18n: skip, ids of people
const act = name => show?.acts[name]
export const residentLook = (art, name, look) => LOOKS[name] ? art.dressed(...LOOKS[name]) : folkLook(art, name) || look
// The direction somebody keeps while working; null: as usual (they look up when you come close).
export const residentFace = name => act(name)?.[1] ?? null
export const residentDoes = name => act(name)?.[0]
export const residentHop = (name, u, t) => folkHop(act(name)?.[0], u, t)
export function residentAct(art, c, name, u, v, t) {
  const kind = act(name)?.[0]
  if (!kind) return
  if (isFolk(name)) return folkAct(art, c, kind, u, v, t)
  const line = (a, b, d, e, color, w = 1) => { c.strokeStyle = color; c.lineWidth = w; c.beginPath(); c.moveTo(a, b); c.lineTo(d, e); c.stroke() }
  const beat = (every, long) => { const k = (t + u) % every; return k < long ? k / long : -1 }
  if (kind === 'notes') {
    put(c, 'notes', u + 1, v - 7)
    const a = Math.sin(t * 9) * 1.5
    if (t % 5 < 3.4) line(u + 3 + a, v - 9, u + 7 + a, v - 15, INK.y, 1.5)
  } else if (kind === 'measure') {
    // Little cups turning in the wind.
    line(u + 8, v - 9, u + 8, v - 33, INK.k, 3); line(u + 8, v - 9, u + 8, v - 33, INK.G, 1)
    for (let n = 0; n < 3; n++) { const a = t * 5 + n * 2.1, x = u + 8 + Math.cos(a) * 7, y = v - 33 + Math.sin(a) * 2; line(u + 8, v - 33, x, y, INK.k); art.oval(x, y, 2.4, 2, INK.r) }
  } else if (kind === 'bun') {
    const k = beat(3, .7)
    put(c, 'bun', u + 3, v - 9 - (k >= 0 ? Math.sin(k * Math.PI) * 5 : 0))
  } else if (kind === 'camera') {
    const up = (t + u) % 9 > 5
    put(c, 'camera', u, up ? v - 14 : v - 7)
    const k = beat(9, .25)
    if (up && t % 9 > 8.6 || k >= 0 && k < .5) art.glow(u, v - 18, 26, '#fffbe6cc')
  } else if (kind === 'frame') {
    const x = u + Math.sin(t * .8) * 4, y = v - 20
    for (const d of [-1, 1]) { line(x + d * 8, y - 5, x + d * 8, y + 4, INK.k, 3); line(x + d * 8, y + d * 4, x + d * 3, y + d * 4, INK.k, 3); line(x + d * 8, y - 4, x + d * 8, y + 3, INK.s, 1); line(x + d * 8, y + d * 4, x + d * 4, y + d * 4, INK.s, 1) }
  } else if (kind === 'hang') {
    line(u - 18, v - 32, u + 18, v - 30, INK.k)
    for (let n = 0; n < 4; n++) { c.fillStyle = INK.k; c.fillRect(u - 15 + n * 8, v - 31 + Math.sin(t * 2 + n), 6, 8); c.fillStyle = n % 2 ? INK.M : INK.h; c.fillRect(u - 14 + n * 8, v - 30 + Math.sin(t * 2 + n), 4, 5) }
  } else if (kind === 'net') {
    c.strokeStyle = '#e9dcb8'; c.lineWidth = 1
    c.beginPath()
    for (let n = -3; n <= 3; n++) { c.moveTo(u + n * 3, v - 10); c.lineTo(u + n * 4 + 3, v + 1); c.moveTo(u + n * 3, v - 10); c.lineTo(u + n * 4 - 3, v + 1) }
    c.stroke()
    const k = Math.sin(t * 3)
    line(u + k * 7, v - 8, u + k * 7 + 5, v - 12 - Math.abs(k) * 4, INK.L, 2)
  } else if (kind === 'rod') {
    const tug = beat(11, .9), bend = tug >= 0 ? Math.sin(tug * Math.PI * 3) * 3 : 0
    line(u - 5, v - 10, u - 24, v - 26 + bend, INK.k, 3); line(u - 5, v - 10, u - 24, v - 26 + bend, INK.L, 1)
    line(u - 24, v - 26 + bend, u - 30, v + 12 + bend, '#ffffff99')
    art.oval(u - 30, v + 13 + bend + Math.sin(t * 3), 2, 2, INK.r)
  } else if (kind === 'chess') {
    const mine = name === PLAYERS[1], turn = Math.floor(t / 4) % 2 === (mine ? 0 : 1), k = (t % 4) / 4
    if (turn && k > .4 && k < .7) line(u + (mine ? -5 : 5), v - 11, u + (mine ? -13 : 13), v - 9, INK.s, 3)
    if (!mine && Math.floor(t / 4) % 6 === 1 && k > .7) drawEmote(c, EMOTES.question, u, v, t, 36) // takes a move back
  } else if (kind === 'tray') {
    c.fillStyle = INK.k; c.fillRect(u - 10, v - 9, 21, 4); c.fillStyle = INK.L; c.fillRect(u - 9, v - 8, 19, 2)
    for (const d of [-6, 1, 8]) put(c, 'bun', u + d - .5, v - 8)
    c.globalAlpha *= .5
    for (let n = 0; n < 2; n++) { const q = (t * .6 + n / 2) % 1; art.oval(u - 4 + n * 8 + Math.sin(t * 3 + n) * 2, v - 14 - q * 10, 1.5, 2, `rgba(255,255,255,${1 - q})`) }
    c.globalAlpha /= .5
  } else if (kind === 'sweep') {
    const a = Math.sin(t * 3.4) * 7
    line(u + 5, v - 18, u + 8 + a, v - 1, INK.k, 3); line(u + 5, v - 18, u + 8 + a, v - 1, INK.L, 1)
    line(u + 5 + a, v, u + 12 + a, v, INK.y, 4)
    if (Math.cos(t * 3.4) > .3) art.oval(u + 15 + a, v - 2, 3, 2, '#d8c9a266')
  } else if (kind === 'knead') {
    const k = Math.abs(Math.sin(t * 2.6))
    art.oval(u, v - 6, 8 + k * 2, 5 - k * 1.5, INK.k); art.oval(u, v - 6, 7 + k * 2, 4 - k * 1.5, INK.w)
  } else if (kind === 'watch') {
    // Hand above the eyes; now and then he looks at Ampharos and sighs.
    if (t % 9 < 6) { line(u + 6, v - 13, u + 7, v - 21, INK.k, 3); line(u + 1, v - 22, u + 8, v - 22, INK.k, 3); line(u + 1, v - 22, u + 7, v - 22, INK.s, 1) }
    else art.oval(u + 8 + (t % 9 - 6) * 4, v - 16, 2, 1.5, `rgba(255,255,255,${.8 - (t % 9 - 6) * .25})`)
  } else if (kind === 'polish') {
    art.oval(u + 6 + Math.cos(t * 5) * 3, v - 13 + Math.sin(t * 5) * 3, 3, 2.5, INK.w)
    if (t % 3 < .5) art.glow(u + 9, v - 17, 10, '#fff3b0')
  } else if (kind === 'coat') put(c, 'coat', u, v - 6)
  else if (kind === 'paper') { put(c, 'fold', u - 2, v - 7); put(c, 'fold', u + 2, v - 9) }
  else if (kind === 'tin') { put(c, 'tin', u, v - 5); if (show.moment?.kind === 'tin' && show.moment.age < 1.4) put(c, 'fold', u, v - 12 - (1.4 - show.moment.age) * 6) }
}

// ---- Things on the ground ----
export function things(art, c, objects, people, view, t) {
  const s = show
  if (!s?.dragon) return
  const [x, y] = s.dragon
  // The pieces move on the board of the two old men (the table belongs to the map).
  const two = PLAYERS.map(name => people?.find(p => (p[8] ?? p[1]) === name))
  if (two.every(Boolean) && PLAYERS.every(name => act(name)?.[0] === 'chess')) {
    const u = px(two[0][3]) + T, v = px(two[0][4]) // the table stands east of Uncle Qiao
    objects.push([v + 10, () => {
      for (let n = 0; n < 5; n++) { const a = (Math.floor(t / 4) * (n + 3)) % 8; c.fillStyle = n % 2 ? INK.r : INK.k; c.fillRect(u - 7 + a * 2, v - 8 + n % 2 * 2, 2, 2) }
    }])
  }
  if (x < view.x - 420 || x > view.x + view.w + 420) return
  const eats = s.eating !== null, now = eats && s.eating >= LOAF.from && s.eating < 14 ? bite(s.eating) : null
  const left = eats ? now ? now.n : s.eating < 14 ? 0 : 3 : 0
  if (s.rise !== null) objects.push([y + 6, () => {
    const crumbs = s.eating >= 14 ? 3 : s.eating < LOAF.from ? 0 : now.n + (now.up > .5 ? 1 : 0)
    for (let n = 0; n < 3; n++) {
      const u = x + 21 + n * 10, v = y + 6 + n % 2 * 3, up = gulp(s.eating, n, s.rise)
      if (n < crumbs) { c.save(); c.globalAlpha *= 1 - clamp(s.rise / RISE); put(c, 'crumb', u, v); c.restore() }
      if (up < 1) put(c, now?.n === n && !now.whole ? 'half' : 'loaf', mix(u, x + MOUTH[0], up), mix(v, y + MOUTH[1], up) - Math.sin(up * Math.PI) * 6)
    }
  }])
  else if (eats || (s.key === 'meet' || s.scene?.kind === 'sea') && s.tide.bread) objects.push([y + 6, () => {
    for (let n = 0; n < 3; n++) {
      const u = x + 21 + n * 10, v = y + 6 + n % 2 * 3
      if (!n && eats && s.eating < LOAF.from) continue // still in a hand
      if (n < left) put(c, 'crumb', u, v)
      else if (n > left || !now) put(c, 'loaf', u, v)
      else {
        if (now.up > .5) put(c, 'crumb', u, v)
        if (!now.gone) put(c, now.whole ? 'loaf' : 'half', u + (x + MOUTH[0] - u) * now.up, v + (y + MOUTH[1] - v) * now.up)
      }
    }
    if (now?.chews) for (let n = 0; n < 3; n++) { c.fillStyle = INK.h; c.fillRect(x + 14 + n * 4, y - 12 + (s.eating * 22 + n * 5) % 14, 1, 1) }
  }])
  const k = passing(t)
  if (k !== null && !s.scene && !s.key) {
    const [u, v] = sailAt(k)
    objects.push([v, () => {
      c.globalAlpha = clamp(Math.min(k, 1 - k) * 8)
      c.fillStyle = '#dff6ff88'; c.fillRect(u - 22, v, 14, 1); c.fillRect(u - 16, v + 2, 22, 1)
      put(c, 'boat', u, v + Math.sin(t * 1.7) * 1.4)
      c.globalAlpha = 1
    }])
  }
}

// ---- Above everything: thoughts, coins in the air, the countdown and the flash ----
export function above(art, c, view, people, seats, t) {
  const s = show
  if (!s) return
  const picked = v => [v].flat().find(k => PICTURES[k] && !POSES.has(k))
  for (const i of [0, 1]) {
    const at = s.players[i], name = picked(s.cue[i ? 'B' : 'A'])
    if (at && name) thought(c, name, at[0], at[1], s.age)
  }
  const find = name => { const p = people?.find(q => (q[8] ?? q[1]) === name); return p && [px(p[3]), px(p[4])] }
  const said = picked(s.cue.who)
  if (said && s.talk?.who) {
    const gym = s.talk.who === LEADER && seats.haiyin, at = find(s.talk.who) || gym
    if (at) thought(c, said, at[0], at[1], s.age)
  }
  const qiao = find(PLAYERS[0])
  if (s.moment?.kind === 'coins' && qiao) for (const i of s.moment.seats) for (let n = 0; n < 3; n++) {
    const k = clamp((s.moment.age - .2 - n * .22 - i * .1) / .7), to = s.players[i]
    if (to && k > 0 && k < 1) put(c, 'coin', mix(qiao[0], to[0], k), mix(qiao[1], to[1], k) - 12 - Math.sin(k * Math.PI) * 26)
  }
  if (s.scene?.kind === 'shoot') {
    const left = Math.floor(s.scene.age - 1.1), at = qiao || s.dragon
    if (left >= 0 && left < 3 && s.scene.age < 3.6) {
      c.save()
      c.font = 'bold 20px system-ui'; c.textAlign = 'center'; c.lineWidth = 4
      c.strokeStyle = INK.k; c.fillStyle = INK.Y
      c.strokeText(3 - left, at[0], at[1] - 42); c.fillText(3 - left, at[0], at[1] - 42)
      c.restore()
    }
    const f = s.scene.age - 3.7
    if (f > 0 && f < .8) { c.save(); c.globalAlpha = f < .08 ? .95 : .95 * (1 - (f - .08) / .72); c.fillStyle = '#fffdf2'; c.fillRect(view.x, view.y, view.w, view.h); c.restore() }
  }
  // The same words on both sheets: a surprise over each head, never the words.
  if (s.key === 'tide_letter_same' && (s.line === 2 || s.line === 3)) for (const at of s.players) if (at) drawEmote(c, EMOTES.alert, at[0], at[1], t, 42)
}

// ---- Sounds of the scenes ----
// [seconds after the start, cue, options], played once on every page whose trainer sees it; two on one
// screen (couch) hear it once.
const NOISE = {
  shoot: [[1.1, 'ui'], [2.1, 'ui'], [3.1, 'ui'], [3.7, 'shutter']],
  feed: [[2.6, 'step', { surface: 'sand', volume: .8 }]],
  eat: [4.2, 5.4, 7.6, 9, 11.2, 12.6].map(at => [at, 'step', { surface: 'sand', volume: .8 }]),
  write: [1.6, 2.1, 2.8, 3.3, 5, 5.5, 6].map(at => [at, 'step', { surface: 'sand', volume: .5 }]).concat([[6.4, 'pageTurn']]),
  coins: [[.9, 'coin'], [1.15, 'coin'], [1.4, 'coin']],
  tin: [[1.4, 'confirm']],
}
const heard = {}
// On one screen ear.js says which page is heard; online only those who take part hear it.
export function sounds(s, t, me, beep, couch = oneScreen()) {
  const tide = s.scene.trip?.tide, here = playsHere(s, me, couch), follows = running('tide', s, me, t)
  for (const slot of ['scene', 'moment']) {
    const row = tide?.[slot]
    if (!row) continue
    const id = row.kind + row.at, age = Math.min(clock(tide, t), row.until ?? Infinity, sated?.at === row.at ? row.at + sated.eaten : Infinity) - row.at
    // Kept up to date by the silent page too, which may have to go on in the middle. Whoever comes
    // late or slept for a while does not hear at once what has passed (ear.js).
    const last = !follows ? age : heard[slot]?.id === id ? heard[slot].age : -1
    heard[slot] = { id, age }
    if (!(couch ? here : row.seats.includes(me))) continue
    for (const [at, cue, options] of NOISE[row.kind] || []) if (at > last && at <= age) beep(cue, 0, 0, options || {})
  }
}
