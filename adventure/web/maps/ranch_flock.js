// The eleven sheep of the ranch. By day they graze under the oak, from 17:00 they walk home in
// single file past old Damai, sleep in the fold and go out again at 6:30. Where a sheep is follows
// from the clock alone; only small things (making way, seeking shelter) are remembered.
import { inMinutes } from '../world/day.js'
const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v)), mix = (a, b, k) => a + (b - a) * k, soft = k => k * k * (3 - 2 * k)
const rnd = (a, b = 0) => { const s = Math.sin(a * 127.1 + b * 311.7) * 43758.5453; return s - Math.floor(s) }
const FACE = (dx, dy) => (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
export const COUNT = 11
const LEAVE = 1020, OUT = 390  // minutes of the day
// Real seconds, however long an hour of the game is (server/world/ranch_flock.py has the same).
const SECOND = inMinutes(1), PACE = 40.5 / SECOND, GAP = 4 * SECOND, HURRY = 4 / 3 * SECOND  // pixels per minute; minutes
const DOG_ROW = V(25)
// Grazing places in the paddock and sleeping places in the fold.
const GRASS = [[9, 38.4], [10.4, 32.2], [13, 36], [16.6, 36.4], [8.9, 33.4], [11.6, 38.6], [13.4, 40.2], [17.6, 38], [10.8, 40.4], [12.8, 33.2], [16.8, 33.8]]
// What stands in the paddock, as rounded boxes no sheep walks into: oak, both troughs, hay, feed
// post; centre and half size in cells.
const BLOCKS = [[8.5, 42, 1.4], [10, 35, 1.3], [16.5, 42, 1.4], [15.5, 39, 1.4], [18, 31, .9]].map(([x, y, a]) => [U(x), V(y) - 6, a * T, .72 * T])
function keep(u, v) {
  if (v < V(30)) return [u, v]
  for (const [a, b, w, h] of BLOCKS) { const x = (u - a) / w, y = (v - b) / h, d = (x ** 4 + y ** 4) ** .25; if (d < 1) { u = a + (d ? x / d : 1) * w; v = b + (d ? y / d : 0) * h } }
  return [clamp(u, U(8), U(18)), Math.abs(u - U(15)) < 26 ? Math.min(v, V(42)) : clamp(v, V(30.6), V(42))]
}
const BED = [[14, 19], [16, 20], [18, 20], [14.4, 20.6], [15.4, 19.2], [18.4, 19.2], [16.4, 18.4], [17.4, 19.6], [15.2, 17.8], [19, 20.1], [14, 18]]
const GATE = [[14.6, 32], [15.1, 29], [15.4, 25], [15.5, 22], [15.6, 20]]
const paths = GRASS.map((g, i) => [g, ...GATE, BED[i]].map(([x, y]) => [U(x), V(y)]))
const measure = p => p.slice(1).reduce((s, [a, b], n) => s + Math.hypot(a - p[n][0], b - p[n][1]), 0)
const lengths = paths.map(measure)
const toDog = paths.map(p => { let s = 0; for (let n = 1; n < p.length; n++) { const [a, b] = p[n - 1], [x, y] = p[n], d = Math.hypot(x - a, y - b); if (y <= DOG_ROW) return s + d * (b - DOG_ROW) / (b - y); s += d } return s })
const leaves = (() => { // those next to the gate go first, and each passes the dog after the last one
  const order = toDog.map((d, i) => i).sort((a, b) => toDog[a] - toDog[b]), first = toDog[order[0]] / PACE, out = []
  order.forEach((i, n) => { out[i] = LEAVE + first + n * GAP - toDog[i] / PACE }); return out
})()
function along(path, s) {
  for (let n = 1; n < path.length; n++) { const [a, b] = path[n - 1], [x, y] = path[n], d = Math.hypot(x - a, y - b); if (s <= d) return [a + (x - a) * s / d, b + (y - b) * s / d, x - a, y - b]; s -= d }
  return [...path.at(-1), 0, 1]
}
const sets = lengths.map((_, i) => OUT + (COUNT - 1 - i) * HURRY), arrives = sets.map((m, i) => m + lengths[i] / PACE)
// How many have walked past the dog this evening, and the minute of the last one.
export const LAST = Math.max(...leaves.map((m, i) => m + toDog[i] / PACE))
// Who comes in last, and looks round at whoever walks along.
const TAIL = leaves.map((m, i) => m + lengths[i] / PACE).reduce((b, m, i, all) => m > all[b] ? i : b, 0)
export const passing = minutes => leaves.filter((m, i) => minutes >= m + toDog[i] / PACE).length
// How far sheep i is on its way home, in pixels: 0 on the pasture.
function way(i, m) {
  const out = sets[i]
  if (m < out) return lengths[i]
  if (m < leaves[i]) return clamp(lengths[i] - (m - out) * PACE, 0, lengths[i])
  return Math.min(lengths[i], (m - leaves[i]) * PACE)
}
// Between two bites a sheep wanders a few steps.
function browse(i, t, span = 34) {
  const q = t / (11 + i % 4) + i * .37, n = Math.floor(q), k = soft(clamp((q - n) * 4)), at = m => [(rnd(i, m) - .5) * span * 2, (rnd(i, m + 50) - .5) * span], a = at(n), b = at(n + 1)
  return { x: mix(a[0], b[0], k), y: mix(a[1], b[1], k), dx: b[0] - a[0], dy: b[1] - a[1], walk: k > 0 && k < 1 }
}
// The page gets whole minutes; in between the clock runs on here at its own even pace. It is put right
// only when it leaves the minute that it should be in, or every step of a minute would be a jerk.
export function clock(o, minutes, dt) {
  if (o.m === undefined || Math.abs(minutes + .5 - o.m) > .5 + 3 * SECOND) o.m = minutes
  else if (dt) {
    const slack = .25 * SECOND, off = Math.min(0, minutes + 1 + slack - o.m) + Math.max(0, minutes - slack - o.m)
    o.m += dt * SECOND + off * Math.min(1, dt * .5)
  }
  return o.m
}
// The minute at which the sheep are drawn, for the dog who counts them.
let shown = {}
export const sheepTime = minutes => Math.abs(shown.m - minutes) < 1 + 3 * SECOND ? shown.m : minutes
const near = (people, u, v) => people.reduce((b, p) => Math.hypot(p[0] - u, p[1] - v) < Math.hypot(b[0] - u, b[1] - v) ? p : b, [-9999, -9999])

export default {
  forms: ['mareep'],
  draw(E) {
    const { t, o, objects, people, view, art } = E, dt = o.t === undefined ? 0 : clamp(t - o.t, 0, .1)
    o.t = t
    const m = clock(o, E.minutes ?? 720, dt)
    shown = o
    if (view.x > 24 * T || view.y > 45 * T || view.y + view.h < 13 * T) return
    o.wet = clamp((o.wet ?? ((E.wet || 0) > .3 ? 1 : 0)) + ((E.wet || 0) > .3 ? dt : -dt) * .16)
    const call = E.row('ranch_bucket')?.ago ?? 99, caller = near(people, U(17), V(32))
    for (let i = 0; i < COUNT; i++) {
      const w = way(i, m), q = browse(i, t), home = w >= lengths[i], grazing = w <= 0
      let [u, v, dx, dy] = along(paths[i], w), walk = !home && !grazing, sleeps = home && (m > 1110 || m < 380)
      if (m < leaves[i] - SECOND / 3 && !grazing) { dx = -dx; dy = -dy }
      const free = clamp((Math.min(leaves[i] - m, m - arrives[i]) / (4 * SECOND))) * (grazing ? 1 : 0)
      if (grazing) { u += q.x * free; v += q.y * free; dx = q.dx; dy = q.dy; walk = q.walk && free > .5 }
      // In the rain they stand together under the oak.
      if (grazing && o.wet) { const a = i * 2.4, k = soft(o.wet), x = U(10.2 + i % 6 * .72), y = V(41.05 + (i / 6 | 0) * .85) + Math.sin(a) * 3; if (k < 1) { dx = x - u; dy = y - v; walk = true } else walk = false; u = mix(u, x, k); v = mix(v, y, k) }
      // The bucket rattles: all of them come running, and go back when it is empty.
      if (grazing && call < 34) {
        const a = 1 + i * .39, x = U(16.2) - Math.sin(a * .8) * (26 + i % 3 * 15) , y = V(33.2) + (i - 4) * 9 * .8 + (i % 3) * 8, far = Math.hypot(x - u, y - v), come = clamp((call - .25 - i * .06) * 135 / far), back = clamp((call - 16 - i * .5) * 38 / far), k = soft(come) * (1 - soft(back))
        const run = come < 1 && come > 0, off = back > 0 && back < 1
        if (k > 0) { if (run) { dx = x - u; dy = y - v } else if (off) { dx = u - x; dy = v - y } else { dx = (caller[0] > 0 ? caller[0] : U(17)) - x; dy = (caller[1] > 0 ? caller[1] : V(32)) - y } walk = run || off; u = mix(u, x, k); v = mix(v, y, k); if (run) v -= Math.abs(Math.sin(t * 11 + i)) * 4 }
      }
      // Whoever walks into them is given way.
      const p = near(people, u, v), d = Math.hypot(p[0] - u, p[1] - v) || 1, give = o[i] ||= [0, 0], push = !sleeps && d < 24 && call > 16 ? 24 - d : 0
      give[0] += ((u - p[0]) / d * push - give[0]) * Math.min(1, dt * 5); give[1] += ((v - p[1]) / d * push - give[1]) * Math.min(1, dt * 5)
      u += give[0]; v += give[1]
      ;[u, v] = keep(u, v)
      if (u < view.x - 40 || u > view.x + view.w + 40 || v < view.y - 10 || v > view.y + view.h + 60) continue
      const back = i === TAIL && walk && m > leaves[i] && d < 90 && (t + 1) % 4 < .7
      const face = push > 6 || back ? FACE(p[0] - u, p[1] - v) : FACE(dx, dy), size = .86 + rnd(i, 3) * .2
      objects.push([v, () => {
        E.wild('mareep', u, v, sleeps ? [1, 7, 2, 6][i % 4] : face, sleeps ? 'Sleep' : walk ? 'Walk' : 'Idle', size, t * (sleeps ? .5 : 1) + i * .7)
        // A blade of grass in the mouth of those who chew.
        if (grazing && !walk && !sleeps && i % 3 === 0 && face !== 4) art.rect(u - 1 + Math.round(Math.sin(t * 5 + i)), v - 9, 4, 1, '#6f9a4a')
        if (sleeps && i % 4 === 0) { const k = (t * .4 + i * .3) % 1; art.rect(u + 9 + k * 5, v - 20 - k * 11, 4, 1, '#ffffffbb'); art.rect(u + 11 + k * 5, v - 19 - k * 11, 1, 1, '#ffffffbb'); art.rect(u + 9 + k * 5, v - 18 - k * 11, 4, 1, '#ffffffbb') }
      }])
    }
  },
}

// ---- The lambs and the bottle ----
// Whoever feeds kneels beside the bottle rack and holds the bottle outwards, d: -1 to the left, 1 to
// the right. The hands are in ranch_motion.js; both use these places, measured from the feet.
export const TEAT = [19, -5]
const SWAP = 3.2, FED = 5.5, FULL = 1  // seconds: the next lamb, the last sip, the first one
// How much milk is left, 1 to 0.
export const milk = s => 1 - clamp((s - FULL) / (FED - FULL - .3))
const TILT = .13, RUN = 135, LOST = 1.2
// The body turned up about the hind feet: where its feet are when the mouth is on the teat, before
// the turn, for a lamb of this size.
const FEET = size => 7.6 * size + 0.5
function drinking({ E, c, art }, u, v, d, size, t, i) {
  const pull = Math.sin(t * 10 + i) * .035, wag = Math.sin(t * 24 + i) * .55, face = d < 0 ? 6 : 2, back = d * 9.5 * size
  const body = () => E.wild('mareep', u, v, face, 'Idle', size, i)
  art.oval(u, v, 7, 2.2, '#1b2a2c44')
  c.save(); c.translate(u + back, v); c.rotate(d * (TILT + pull)); c.translate(-u - back, -v)
  // The tail is drawn on its own, so that it can wag.
  const x = u + d * 8.2 * size, y = v - 8.5 * size, tail = () => c.rect(Math.min(x, x + d * 12), y - 22, 12, 22)
  c.save(); c.beginPath(); c.rect(u - 40, v - 50, 80, 60); tail(); c.clip('evenodd'); body(); c.restore()
  c.save(); c.translate(x, y); c.rotate(wag); c.translate(-x, -y); c.beginPath(); tail(); c.clip(); body(); c.restore()
  c.restore()
}
// Three lambs in the wattle pen. They race, they crowd round whoever takes the bottle, one after the
// other drinks, and at night they lie side by side in their shelter.
export const lambs = {
  forms: ['mareep'],
  draw(E) {
    const { t, o, objects, view, people, art, dark, c } = E, dt = o.t === undefined ? 0 : clamp(t - o.t, 0, .1), first = o.t === undefined || t - o.t > .5
    o.t = t
    if (view.x > 50 * T || view.x + view.w < 34 * T || view.y + view.h < 30 * T || view.y > 45 * T) return
    const row = E.row('ranch_bottle'), call = row?.ago ?? 99, rack = U(45), ground = 36 * T + 12
    // Who feeds, from when on, and which lamb came for it. The server counts in steps; in between the time runs on here.
    const feed = o.feed ||= new Map(), by = row?.by || [], lost = []
    if (by.length && !feed.size) o.turn = row.n || 0
    for (const [side, one] of feed) if (!by.some(q => q[5] === side) && (!by.length || t - one.from < FED)) {
      // Whoever walks away in the middle leaves a lamb that looks round for the bottle. Two bottles are
      // never empty in the same moment: whoever is done first keeps the place till then.
      if (t - one.from < FED) lost.push(side)
      feed.delete(side)
    }
    for (const [, age, , , , side] of by) {
      const one = feed.get(side)
      if (one && Math.abs(t - age - one.from) < .4) continue
      feed.set(side, { from: t - age, n: one?.n ?? +[...feed.values()].some(q => q.n === 0), two: false })
    }
    if (feed.size > 1) for (const one of feed.values()) one.two = true
    const bottles = [...feed].map(([side, one]) => ({ ...one, s: t - one.from, d: side ? 1 : -1, x: rack + (side ? 15 : -15) })).sort((a, b) => a.n - b.n)
    if (bottles.length) o.fed = bottles.map(b => b.d)
    // At night, the same hours as in ranch.py, they sleep; whoever still drinks finishes first.
    const night = dark > .6 && !bottles.length
    const lamb = n => ((o.turn || 0) + n) % 3, who = near(people, rack, ground)
    for (let i = 0; i < 3; i++) {
      const size = .62 + i * .04, me = (o.lambs ||= [])[i] ||= {}
      // A race round the hay, then a pause to get their breath back.
      const q = (t * .055 + i * .012) % 1, run = clamp(q / .55), a = soft(run) * Math.PI * 4 + i * .35 + 1, k = run < 1 && run > 0
      let u = U(41) + Math.cos(a) * (64 + i * 7), v = V(38.4) + Math.sin(a) * (38 + i * 4), dx = -Math.sin(a), dy = Math.cos(a), walk = k, hop = k ? Math.abs(Math.sin(t * 9 + i * 1.3)) * 5 : 0, sips = null, called = true
      if (night) { u = U(45.3) + [0, 15, 32][i]; v = V(40) + [3, 6, 4][i]; walk = false; hop = 0 }
      else if (bottles.length) {
        const n = [0, 1, 2].find(n => lamb(n) === i), alone = bottles.length < 2 && bottles[0]
        // One bottle is shared by two lambs, one after the other; of two bottles each has its own.
        const at = alone ? n === (alone.s > SWAP && !alone.two ? 1 - alone.n : alone.n) && alone : bottles[n], b = at || bottles[0]
        walk = false
        if (at) { u = b.x + b.d * (TEAT[0] + FEET(size)); v = ground + 1; dx = -b.d; dy = 0; if (b.s < FED) sips = b }
        // The third one cannot wait: between two bottles it runs in circles, at one it hops.
        else if (bottles.length > 1) { const w = t * 5; u = rack + Math.cos(w) * 15; v = ground + 47 + Math.sin(w) * 9; dx = -Math.sin(w); dy = Math.cos(w); walk = true; hop = Math.abs(Math.sin(t * 11)) * 5 }
        else { u = b.x + b.d * (n === 2 ? 47 : 58); v = ground + (n === 2 ? 17 : -9); dx = b.x + b.d * TEAT[0] - u; dy = ground - v; hop = Math.max(0, Math.sin(t * 9 + i * 2)) * 6 }
      } else if (call < 11) {
        // Full, and still not leaving: they nudge the hand.
        // After two bottles each stays with its own trainer, on the outer side.
        const two = o.fed?.length > 1, third = i === lamb(2), d = two ? o.fed[i === lamb(1) ? 1 : 0] : i === lamb(1) ? 1 : -1
        const hand = two ? near(people, rack + (third ? 0 : d * 24), ground) : who, [x, y] = hand[0] > 0 ? hand : [rack, ground]
        u = two && third ? rack : x + (third ? 6 : d * 21); v = (two ? ground : y) + (third ? two ? 5 : 21 : 3); dx = x - u; dy = y - v; walk = false; hop = 0
        if (!third) u -= d * Math.max(0, Math.sin(t * 5 + i)) * 2.5
      } else called = false
      // They run to where they want to be; only the race itself is given by the clock.
      const gap = me.u === undefined || first ? 0 : Math.hypot(u - me.u, v - me.v), race = !called && !night, side = lost.find(side => me.drinks === side)
      if (side !== undefined) { me.lost = t; me.way = side ? 1 : -1 }
      const looks = t - me.lost < LOST && t >= me.lost
      if (!race) me.off = true
      if (looks) {
        // Where is it gone? Head up, one way, the other way, and off to the others.
        const k = t - me.lost
        u = me.u; v = me.v; walk = false; sips = null
        dx = k < .35 ? -me.way : k < .8 ? me.way : 0; dy = k < .8 ? 0 : 1; hop = k < .3 ? Math.sin(k / .3 * Math.PI) * 4 : 0
      } else if (!me.off || !gap || gap > 260) { me.off = !race; me.u = u; me.v = v }
      else if (gap > (sips || race ? .6 : 3)) {
        const go = Math.min(gap, RUN * dt), x = u - me.u, y = v - me.v
        me.u += x / gap * go; me.v += y / gap * go
        if (gap > 5) { dx = x; dy = y; walk = true; hop = Math.abs(Math.sin(t * 13 + i)) * 5; sips = null }
        else if (race) me.off = false
        u = me.u; v = me.v
      } else { if (race) me.off = false; me.u = u; me.v = v }
      const asleep = night && !walk
      const seen = near(people, u, v), close = !walk && !night && !called && !looks && Math.hypot(seen[0] - u, seen[1] - v) < 46
      if (close) { dx = seen[0] - u; dy = seen[1] - v; hop = Math.max(0, Math.sin(t * 6 + i * 2)) * 6 }
      const drinks = sips && sips.s > .7
      me.drinks = drinks ? +(sips.d > 0) : undefined
      objects.push([v, () => {
        if (drinks) return drinking({ E, c, art }, u, v, sips.d, size, t, i)
        if (hop) art.oval(u, v, 6, 2, '#1b2a2c33')
        E.wild('mareep', u, v - hop, asleep ? [2, 6, 0][i] : FACE(dx, dy), asleep ? 'Sleep' : walk ? 'Walk' : 'Idle', size, t * (asleep ? .5 : 1.6) + i)
      }])
    }
  },
}
