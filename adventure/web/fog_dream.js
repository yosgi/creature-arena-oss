// Easter egg 6 of the misty woods (server/stories/fog_dream.py): an evening that comes back. Here: who
// is drawn as whom, the white that covers the change, and the mist in which the fox finds its way by
// the sound of the comb. Everything follows `trip.misty.dream`; only fading is remembered, per camera.
import { PLAYER_COLORS } from './speakers.js'
import { granny, leaf, lyingFox, comb } from './fog_art.js'

const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), ease = k => { k = clamp(k); return k * k * (3 - 2 * k) }
export const dreamOf = trip => trip?.misty?.dream || null
// The part trainer i plays once everybody has changed places under the white.
export const dreamRole = (trip, i) => { const d = dreamOf(trip); return d?.placed && d.seats[i] || null }
// An ending is being told, or has just been: no marks, arrows, hearts or hints on the map.
export const hushed = trip => !!trip?.misty?.hush

// Nothing is to be seen but white: the mist that takes them, and the turning of an hour. The page puts its
// buttons away and takes no key meanwhile (field.js, game/walking.js); the screen parts under it.
export const veiled = (trip, me) => {
  const m = trip?.misty
  return m?.part?.[me] === 'rise' || m?.dream?.seats[me] !== undefined && ['back', 'forth'].includes(m.dream.phase)
}

// The story has the picture to itself: no buttons, no labels, and no key but for reading.
export const bare = (trip, me) => veiled(trip, me) || hushed(trip) || !!trip?.misty?.arrive

// Whether the ring round their feet is left out: nobody walks there.
export const dreamHides = (trip, i) => { const role = dreamRole(trip, i); return !!role && !dreamOf(trip).walks?.includes(i) }

// When a phase, and a knock, was first seen here: the state comes only a few times a second.
const begun = new Map()
const since = (key, value, t) => {
  const old = begun.get(key)
  if (!old || old.value !== value || t < old.t) begun.set(key, { value, t })
  return t - begun.get(key).t
}

// Instead of the trainer. The old woman is drawn by the bridge itself (landmark in fog_art.js), and so
// is the fox once its head is on her knees.
export function dreamBody(art, c, ids, trip, i, x, y, face, moving, t) {
  const d = dreamOf(trip), role = d.seats[i]
  if (role === 'fox' && ['back', 'walk'].includes(d.phase)) art.sprite(ids.hazefox, x, y, face, moving ? 'Walk' : 'Idle', 1.15, t, false, true)
  if (role === 'little' || role === 'second') {
    // The place that waits for each of them, a ring in the colour of the player: in front first one step off, then
    // the right one; on the left for the second.
    const set = d.there?.includes(i), [i0, j0] = role === 'second' ? [28, 20] : d.phase === 'walk' ? [31, 20] : [30, 20]
    if (!set && ['walk', 'left'].includes(d.phase)) {
      const u = i0 * 24 + 12, v = j0 * 24 + 12, k = (t * .7) % 1
      c.save(); c.strokeStyle = PLAYER_COLORS[i]; c.lineWidth = 1.6
      for (const n of [k, (k + .5) % 1]) { c.globalAlpha = Math.sin(n * Math.PI) * .9; c.beginPath(); c.ellipse(u, v + 2, 7 + n * 11, 3 + n * 4.5, 0, 0, 7); c.stroke() }
      c.restore()
    }
    // In front it holds its breath and grows a little, like the big one.
    const proud = d.phase === 'home' ? .08 + Math.max(0, Math.sin(t * 2.2)) * .08 : 0
    art.sprite(ids.koffing, x, y + (moving ? Math.sin(t * 9) * 1.5 : Math.sin(t * 2 + i) * 1.5), set || d.phase === 'home' ? 0 : face, 'Idle', .52 + proud)
  }
}

// She combs it, slower and slower, until the comb rests on its back. A withered leaf comes out of the fur.
export function combing(art, c, u, v, t) {
  const k = since('comb', 1, t)
  granny(art, c, u, v, { pose: 'rest' }, t)
  lyingFox(art, c, u + 6, v, false, t)
  const slow = 15 * (1 - Math.exp(-k * .42)), x = u + 19 + Math.sin(slow) * 8 * clamp(1.15 - k / 6), y = v - 9
  art.line(u + 8, v - 8, x - 3, y, '#8a5674', 3.4)
  art.oval(x - 2, y, 2.4, 1.9, '#f4cba6')
  comb(art, x + 2, y)
  if (k > 1.6 && k < 4.2) { const f = (k - 1.6) / 2.6; leaf(art, u + 14 + Math.sin(f * 7) * 5, v - 14 + f * 16, '#a8713a', f * 4) }
}

// ---- Over the picture ----
let carried = null  // where the fox with the comb is drawn
const LONGEST = 8 // seconds of white
const covers = new Map(), sheets = new Map()
const SCALE = 6
function sheet(me, w, h) {
  let s = sheets.get(me)
  if (!s) sheets.set(me, s = document.createElement('canvas'))
  if (s.width !== w || s.height !== h) { s.width = w; s.height = h }
  return s
}
const flecks = Array.from({ length: 16 }, (_, n) => [(n * 137) % 997 / 997, (n * 71) % 389 / 389, n % 3])

// pos: where the trainers are drawn. knock: she is heard from here, and the mist opens for a moment.
export function dreamVeil(art, c, trip, me, view, pos, t) {
  const d = dreamOf(trip), old = covers.get(me), home = trip?.eggs?.scene?.cast?.fox
  // On its way to the society the fox carries the comb itself.
  if (home?.walk && !d) {
    // As smoothly as eggs.js moves the fox itself.
    const from = carried && t - carried.t < 1 ? carried : { at: home.at, t }, far = Math.hypot(home.at[0] - from.at[0], home.at[1] - from.at[1])
    const k = far < .1 ? 1 : Math.min(1, Math.max(50, far * 9) * (t - from.t) / far)
    carried = { at: from.at.map((v, n) => v + (home.at[n] - v) * k), t }
    comb(art, carried.at[0] + [0, -11, -14, -11, 0, 11, 14, 11][home.face], carried.at[1] - 8)
  }
  const part = trip?.misty?.part?.[me]
  if (!d && !old && !part) return
  const a = old || { sweep: 0, white: 0, blind: 0, dusk: 0, gold: 0, t }, dt = clamp(t - a.t, 0, .1)
  a.t = t
  // However long the server says so (a lost connection, a page left in the background): white for a few seconds only.
  const white = part === 'rise' || d && ['back', 'forth'].includes(d.phase)
  a.from = white ? a.from ?? t : null
  const over = white && t - a.from > LONGEST
  const phase = d?.phase, evening = d?.kind === 'fog_evening', mine = !d || d.seats[me] !== undefined
  const near = (value, goal, seconds) => goal > value ? Math.min(goal, value + dt / seconds) : Math.max(goal, value - dt / seconds)
  a.sweep = near(a.sweep, part === 'rise' && !over ? 1 : 0, part === 'rise' ? 1.45 : 2)
  a.white = near(a.white, mine && !over && (phase === 'back' || phase === 'forth') ? 1 : 0, phase === 'back' ? (evening ? 1.4 : .7) : phase === 'forth' ? 1.5 : .8)
  if (mine && evening && d.placed && phase === 'back') a.blind = 1
  else if (phase !== 'walk') a.blind = near(a.blind, 0, 2.2)
  a.dusk = near(a.dusk, mine && d?.placed && phase !== 'dawn' && phase !== 'forth' ? (evening ? 1 : .45) : 0, 1.8)
  a.gold = near(a.gold, mine && phase === 'dawn' ? 1 : 0, 1.8)
  covers.set(me, a)
  if (!d && !part && a.sweep + a.white + a.blind + a.dusk + a.gold < .01) { covers.delete(me); return }
  const { x, y, w, h } = view
  if (a.dusk) { const g = c.createLinearGradient(0, y, 0, y + h); g.addColorStop(0, `rgba(196,96,86,${.3 * a.dusk})`); g.addColorStop(1, `rgba(66,52,104,${.3 * a.dusk})`); c.fillStyle = g; c.fillRect(x, y, w, h) }
  if (a.gold) { c.fillStyle = `rgba(255,232,178,${.3 * a.gold})`; c.fillRect(x, y, w, h) }
  // The hour runs back: withered leaves rise to their branches, and fall again on the way forth.
  if (phase === 'back' || phase === 'forth') {
    const k = since('turn' + me, phase, t), up = phase === 'back' ? -1 : 1
    for (const [a0, b0, kind] of flecks) {
      const run = ((b0 + up * k * (.34 + kind * .07)) % 1 + 1) % 1
      leaf(art, x + (a0 + Math.sin(k * 2 + b0 * 9) * .02) * w, y + run * h, ['#c98a3e', '#a8713a', '#7f9a4a'][kind], k * 3 * up + a0 * 6, 1.6)
    }
  }
  if (a.blind) {
    const W = Math.ceil(w / SCALE), H = Math.ceil(h / SCALE), s = sheet(me, W, H), g = s.getContext('2d')
    g.globalCompositeOperation = 'source-over'
    g.clearRect(0, 0, W, H)
    g.fillStyle = `rgba(240,240,238,${.97 * a.blind})`; g.fillRect(0, 0, W, H)
    for (let n = 0; n < 7; n++) { g.fillStyle = 'rgba(255,255,255,.5)'; g.beginPath(); g.ellipse(((n * 37 + t * 2.4) % (W + 50)) - 25, (n * 29 + 11) % H, 24, 3, 0, 0, 7); g.fill() }
    g.globalCompositeOperation = 'destination-out'
    const open = (u, v, r, k) => {
      if (r < 2 || k <= 0) return
      const p = (u - x) / SCALE, q = (v - y) / SCALE, z = r / SCALE, f = g.createRadialGradient(p, q, z * .25, p, q, z)
      f.addColorStop(0, `rgba(0,0,0,${k})`); f.addColorStop(1, 'rgba(0,0,0,0)')
      g.fillStyle = f; g.fillRect(p - z, q - z, z * 2, z * 2)
    }
    const heard = d && d.knock > 0 ? since('knock', d.knock, t) : 9, ring = clamp(1 - heard / 2.4), wide = ease(clamp(heard / .35)) * ring
    const fox = Object.keys(d?.seats || {}).find(i => d.seats[i] === 'fox'), her = [7 * 24 + 12, 22 * 24 + 4]
    if (fox !== undefined && pos[fox]) open(pos[fox][0], pos[fox][1] - 8, 44 + wide * 62, 1)
    // Close to her the fox sees her as well, so that both halves of a shared screen show the same.
    const at = fox !== undefined && pos[fox], close = d?.seats[me] === 'granny' ? 1 : at ? ease((230 - Math.hypot(at[0] - her[0], at[1] - her[1])) / 80) : 0
    open(...her, Math.max(84 * close, 26 + wide * 74), Math.max(close, wide))
    c.save()
    c.imageSmoothingEnabled = true
    c.drawImage(s, x, y, W * SCALE, H * SCALE)
    // The sound itself: a warm ring that runs out from the comb towards the fox.
    if (ring > 0 && phase === 'walk') {
      const r = 20 + heard * 150
      c.globalAlpha = ring * .75; c.lineWidth = 2; c.strokeStyle = '#e0a95c'
      c.beginPath(); c.arc(her[0], her[1], r, 0, 7); c.stroke()
      c.globalAlpha = ring * .35; c.beginPath(); c.arc(her[0], her[1], r * .72, 0, 7); c.stroke()
    }
    // Who brought the evening back flies beside it, no more than a green light.
    if (phase === 'walk' && fox !== undefined && pos[fox]) {
      const u = pos[fox][0] + Math.cos(t * 1.7) * 26, v = pos[fox][1] - 20 + Math.sin(t * 2.3) * 9
      c.globalAlpha = .9; art.glow(u, v, 9, '#a8e88a99'); art.oval(u, v, 1.6, 1.6, '#f4ffe2')
    }
    c.restore()
  }
  // The mist wells up from below until nothing is left of the bridge, and thins out everywhere at once.
  if (a.sweep) {
    c.save()
    const thick = ease(a.sweep)
    if (part === 'rise') {
      const top = 1.25 - a.sweep * 1.55, g = c.createLinearGradient(0, y + h * top, 0, y + h * (top + .3))
      g.addColorStop(0, '#eef2ee00'); g.addColorStop(1, '#eef2ee')
      c.fillStyle = g; c.fillRect(x - 1, y - 1, w + 2, h + 2)
      c.fillStyle = '#f7faf6'
      for (let n = 0; n < 9; n++) {
        const u = x + ((n * 137 + t * (18 + n % 3 * 9)) % 997 / 997) * w, v = y + h * (top + .16 + (n * 71 % 100) / 100 * .22)
        c.globalAlpha = .55 * Math.min(1, a.sweep * 3); c.beginPath(); c.ellipse(u, v, w * .13, h * .05, 0, 0, 7); c.fill()
      }
    } else { c.globalAlpha = thick; c.fillStyle = '#eef2ee'; c.fillRect(x - 1, y - 1, w + 2, h + 2) }
    c.restore()
  }
  if (a.white) { c.save(); c.globalAlpha = ease(a.white); c.fillStyle = '#eef2ee'; c.fillRect(x - 1, y - 1, w + 2, h + 2); c.restore() }
}
