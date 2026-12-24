// Granny Mian's blanket on its way to the sheep (server/stories/ranch_blanket.py): folded in the arms of
// one trainer, or between the two when they walk side by side, and then laid over the sheep.

const { abs, max, min, sin, PI } = Math
const INK = '#4c3a5c', DARK = '#7b5a86', WOOL = '#c59ad0', LIGHT = '#dcb9e2', STRIPE = '#fff1d0'
const clamp = (n, a = 0, b = 1) => max(a, min(b, n)), soft = k => k * k * (3 - 2 * k), mix = (a, b, k) => a + (b - a) * k
// Seconds into the act: they bend down with it, let go, and the sheep settles under it.
export const LAY = 1.9, LETGO = 2.4, SETTLED = 3.6, STAND = 4.4
const TAKE = .35, FIRST = .8 // on either side of the sheep, and the blanket up

// Between the two while they stand or walk side by side; a little wider on the way out, so that it
// does not jump from one to the other.
let shared = false
function sideBySide(at) {
  const [p, q] = at, dx = p && q ? abs(p[0] - q[0]) : 99, dy = p && q ? abs(p[1] - q[1]) : 99
  shared = dx > 26 && dx < (shared ? 50 : 42) && dy < (shared ? 13 : 9)
  return shared
}

// What the hands of trainer i do, or null: { hands, under, over }: the hands for
// art.hero, and what is drawn before and after the person.
// at: where each of the two stands, null for whoever is elsewhere, rides or sits. face as in art.hero:
// 0 down, 4 up, left below 4 and right above it.
export function carrying(trip, i, at, face, step) {
  const seat = trip?.ranch?.bearer
  if (seat == null || !at[i]) return null
  const both = at[1 - i] && at[seat] && sideBySide(at), side = face % 4 !== 0
  if (!both && seat !== i) return null
  const lift = step !== null && Math.floor(step) % 3 === 1 ? 1 : 0, y = -8 - lift
  if (both) {
    // Each has one end: the hand towards the friend, and the picture between them is drawn once.
    const [a, b] = at[i], [p, q] = at[1 - i], s = Math.sign(p - a), hand = [s * 9, y], last = b > q || b === q && i === 1
    return { hands: side || s < 0 ? [hand, null] : [null, hand], over: last ? art => between(art, [a + s * 9, b + y], [p - s * 9, q + y]) : null }
  }
  const s = face < 4 ? -1 : 1, [a, b] = at[i], own = art => folded(art, a + (side ? s * 8 : 0), b + y, side ? 7 : 11)
  return { hands: side ? [[s * 6, y], [s * 7, y - 1]] : [[-5, y], [4, y]], [face === 4 ? 'under' : 'over']: own }
}
// Folded in the arms. Seen from the back only its ends show: then it is drawn before the person.
function folded({ rect }, x, y, wide = 11) {
  const w = wide, u = Math.round(x - w / 2), v = Math.round(y)
  rect(u - 1, v - 5, w + 2, 8, INK); rect(u, v - 4, w, 6, DARK); rect(u, v - 4, w, 4, WOOL); rect(u, v - 4, w, 1, LIGHT)
  for (let n = 1; n < w - 1; n += 4) rect(u + n, v - 4, 1, 6, STRIPE)
}
// Held at both ends by two people: it sags a little in the middle.
function between({ rect }, [a, b], [p, q], sag = 3) {
  const [l, r] = a < p ? [[a, b], [p, q]] : [[p, q], [a, b]], n = max(1, Math.round(r[0] - l[0]))
  for (let k = 0; k <= n; k++) {
    const e = k / n, y = Math.round(mix(l[1], r[1], e) + sin(e * PI) * sag), x = Math.round(l[0]) + k
    rect(x, y - 2, 1, 8, INK); rect(x, y - 1, 1, 6, k % 5 === 2 ? STRIPE : k % 5 === 3 ? DARK : WOOL)
    if (k % 5 !== 2) rect(x, y - 1, 1, 1, LIGHT)
  }
}

// ---- The quiet moment ----
export const laying = (trip, now) => { const act = trip?.ranch?.acts?.blanket; return act && now - act.at < STAND ? act : null }
// Where a hand is beside the sheep, from the feet of its trainer: up with the edge of the blanket, down
// with it, and away. side: -1 left of the sheep, 1 right of it.
function edge(age, side) {
  const up = soft(clamp((age - TAKE) / (FIRST - TAKE))), down = soft(clamp((age - FIRST) / (LAY - FIRST))), away = soft(clamp((age - LETGO) / .7))
  return [-side * mix(mix(9, 12, up), 6, away), mix(mix(mix(-9, -22, up), -8, down), -5, away)]
}
export function layingHands(age, side) {
  return age > SETTLED ? null : [edge(age, side).map(Math.round), null]
}
// Standing while it goes up, on one knee as soon as it comes down on the sheep.
export const kneeling = age => age > (FIRST + LAY) / 2 && age < LETGO + .7
// The blanket until it lies there: its ends are in the hands, and it billows over the back of the sheep.
// u, v: the sheep; wide: how far beside it the trainers stand, DOWN: how much lower. Whoever is alone
// throws the other end across.
const DOWN = 7
export function lowering(art, u, v, age, seats, wide) {
  if (age < TAKE) return
  const [x, y] = edge(age, -1), k = soft(clamp(age / LAY)), [l, r] = [-wide + x, wide - x], h = v + DOWN + y - 4
  const alone = seats.filter(Boolean).length < 2, from = alone ? mix(l + 6, r, soft(clamp((age - TAKE) / .6))) : r
  between(art, [u + l, h], [u + from, h], mix(-6, -10, sin(k * PI)) - 3 * k)
}
// How the sheep moves: a slow breath in as it feels the wool, then it snuggles down. [dx, dy]
export function snuggle(age) {
  if (age < LAY || age > SETTLED + 1) return [0, 0]
  const k = clamp((age - LAY) / 1.8)
  return [sin(k * PI * 4) * 1.2 * (1 - k), -sin(clamp(k * 2) * PI) * 1.5]
}
