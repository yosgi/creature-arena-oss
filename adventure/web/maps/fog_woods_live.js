// What moves in the Misty Woods: bells, dripping nets, lamps, and the wisps along the ground. It also
// gathers for the fog (fog_woods_fog.js) where it has to open.
import { fog } from './fog_woods_fog.js'
import { aside } from './fog_woods_aside.js'
import { tracks } from './fog_woods_prints.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const alpha = k => Math.round(clamp(k) * 255).toString(16).padStart(2, '0')
const note = (art, x, y, hue) => { art.oval(x, y, 2.4, 1.9, hue); art.rect(x + 1.5, y - 9, 1, 9, hue); art.rect(x + 2, y - 9, 4, 2, hue) }
// The bell posts along the road and the thing in PLAY that rings each of them.
export const BELLS = [['fw_bell0', 15, 22], ['fw_bell1', 23, 24], ['fw_bell2', 35, 22], ['fw_bell3', 49, 22]]
const RING = 7
const ago = (E, id) => E.row(id)?.ago ?? 99
const lamp = (E, x, y, r) => { if (E.dark > .05) { E.art.rect(x - 3, y - 4, 7, 8, '#fff0bd'); E.art.glow(x, y, r + Math.sin(E.t * 2 + x) * 1.4, '#ffd99266') } }

// Smoke from the stove, and the lamp behind the glass, which always burns.
export function cabinLive(E, u, v) {
  const { art, t } = E
  for (let i = 0; i < 4; i++) { const k = (t * .16 + i / 4) % 1; art.oval(u + 21 + Math.sin(t * .5 + i * 2) * 4 * k + k * 12, v - 108 - k * 34, 3 + k * 7, 2 + k * 5, '#dfe6e6' + alpha(.34 * (1 - k))) }
  art.glow(u + 23, v - 37, 11, '#ffd99255'); if (E.dark > .05) for (const x of [23, -24]) { art.rect(u + x - 5, v - 43, 11, 12, '#ffdf9a' + alpha(E.dark * .55)); art.glow(u + x, v - 36, 16, '#ffd99266') }
}
export const live = {
  // Whoever lives in the hollow trunk: two eyes that open when the bell rings, and are gone again.
  fw_hollowlog(E, u, v) {
    const { art, t } = E, s = ago(E, 'fw_den'), a = s < 3 ? Math.sin(s * 11) * .7 * (1 - s / 3) : Math.sin(t * 1.1) * .06, x = u - 30 + Math.sin(a) * 6, y = v - 35 + Math.cos(a) * 6
    art.line(u - 30, v - 35, x, y, '#5b4a3c', 1); art.oval(x, y + 2, 3.6, 3.4, '#7a5523'); art.oval(x, y + 1.6, 2.7, 2.6, '#e8c05a'); art.rect(x - 3, y + 4, 7, 1, '#7a5523')
    if (s > .5 && s < 3.4) {
      const wide = clamp((s - .5) * 5) * clamp((3.4 - s) * 5) * (s > 1.7 && s < 1.86 ? .1 : 1), back = s > 2.6 ? (s - 2.6) * 3 : 0
      for (const d of [-3, 3]) { art.oval(u - 29 + d + back, v - 18, 1.9, 2.2 * wide, '#fff3b8'); if (wide > .5) art.rect(u - 29.5 + d + back, v - 19, 1, 3, '#33292c') }
    }
  },
  fw_bellpost(E, u, v) {
    const { art, t } = E, mine = BELLS.find(([, x, y]) => U(x) === u && V(y) === v), s = mine ? ago(E, mine[0]) : 99
    const a = s < RING ? Math.sin(s * 7) * .6 * (1 - s / RING) : Math.sin(t * .9 + u) * .05, x = u + 18 + Math.sin(a) * 9, y = v - 54 + Math.cos(a) * 9
    lamp(E, u - 10, v - 36, 11)  // by night the bell can be found by its little lantern
    art.line(u + 18, v - 54, x, y, '#5b4a3c', 1)
    art.oval(x, y + 3, 6, 6, '#7a5523'); art.oval(x, y + 2.4, 5, 5, '#d9a84a'); art.oval(x - 1.6, y + 1, 1.6, 2.4, '#ffe6a0'); art.rect(x - 6, y + 6, 13, 2, '#7a5523'); art.oval(x + Math.sin(a) * 4, y + 9, 1.6, 1.6, '#5b4a3c')
    if (s < 2.4) for (let i = 0; i < 3; i++) { const k = clamp(s / 2.4 - i * .14); if (k > 0) note(art, x + 8 + i * 8 + k * 10, y - 6 - k * 26, '#fff1c4' + alpha(1 - k)) }
  },
  // Drops run down the mesh, along the gutter and into the jar.
  fw_net({ art, t }, u, v) {
    for (let i = 0; i < 7; i++) { const k = (t * .16 + i * .37) % 1, x = u + 8 + (i * 29) % 60; if (k < .8) art.rect(x, v - 68 + k * 60, 1, 3, '#e9fbff'); else art.rect(x + (k - .8) * 5 * (78 - x + u), v - 17, 3, 1, '#d6f4fa') }
    const d = (t * .7) % 1; if (d < .5) art.rect(u + 80, v - 15 + d * 8, 1, 2, '#e9fbff')
  },
  fw_jars({ art, t }, u, v) { const k = (t * .4) % 1; art.oval(u, v - 20, 1 + k * 3.5, .5 + k, '#dff6f8' + alpha(.7 * (1 - k))) },
  fw_lamp(E, u, v) { lamp(E, u, v - 45, 22) },
  fw_halt(E, u, v) { lamp(E, u + 92, v - 48, 18) },
  // It breathes a little by night, and shines when somebody touches it.
  fw_glow(E, u, v, o, k) {
    const s = k ? 99 : ago(E, 'fw_mushroom'), near = E.people.some(([a, b]) => Math.hypot(a - u, b - v) < 50) ? .35 : 0
    const shine = Math.max(E.dark * .5, near * .6, s < 5 ? 1 - s / 5 : 0) * (.8 + Math.sin(E.t * 1.4 + u) * .2)
    if (shine > .03) E.art.glow(u + 1, v - 9, 26, '#8ff0d6' + alpha(shine * .6))
  },
  // The glowing caps on the trunk above the nest: the only light of the hollow.
  fw_nestlog(E, u, v) { if (E.dark > .05) for (const [x, y] of [[11, -26], [49, -28]]) E.art.glow(u + x, v + y, 22 + Math.sin(E.t * 1.3 + x) * 1.5, '#8ff0d6' + alpha(E.dark * .4)) },
  // Five saplings; each one planted today stands beside its stake.
  fw_nursery(E, u, v) {
    const n = E.row('fw_plant')?.n || 0, last = ago(E, 'fw_plant')
    for (let i = 0; i < n; i++) {
      const k = i === n - 1 ? clamp(last * 1.6, .2, 1) : 1, x = u + i * 21, sway = Math.sin(E.t * 1.2 + i) * .8
      E.art.line(x, v - 1, x + sway * .5, v - 1 - 13 * k, '#6d5340', 2)
      for (const [a, b, r] of [[-4, -9, 4], [4, -11, 4], [0, -16, 5]]) { E.art.oval(x + a * k + sway, v + b * k, r * k + 1, r * k * .8 + 1, '#2f5b45'); E.art.oval(x + a * k + sway - .6, v + b * k - .6, r * k, r * k * .75, '#8cc77a') }
    }
  },
}
export const lamps = { fw_nestlog: [[11, -26, 44, '#8ff0d6', .7], [49, -28, 44, '#8ff0d6', .7], [48, 78, 92, '#cfeee2', .55]], fw_bellpost: [-10, -36, 62, '#ffd99a', .5], fw_bridgelight: [[-12, -26, 78, '#ffd99a'], [-12, 46, 78, '#ffd99a']], fw_lamp: [0, -45, 74, '#ffd99a'], fw_halt: [92, -48, 60, '#ffd99a'], fw_glow: [1, -9, 34, '#8ff0d6'], fw_echo: [-132, 8, 88, '#a9dcf0', .6] }

// ---- What the fog has to know. `scene` runs before the fog of the same picture is drawn. ----
const opens = [], lit = []
let minutes = 720
export function scene(E) {
  const { look, people, t, art, objects, view } = E
  opens.length = lit.length = 0; minutes = E.minutes
  for (const [x, y] of people) opens.push([x, y - 10, 0, 1])
  for (const [kind, i, j] of look.things) {
    if (kind === 'fw_lamp') lit.push([U(i), V(j) - 30, 62 + E.dark * 26, .7])
    else if (kind === 'fw_halt') lit.push([U(i) + 54, V(j) - 30, 96, .75])
    else if (kind === 'fw_bellpost') lit.push([U(i), V(j) - 30, 40 + E.dark * 26, .5 + E.dark * .3])
  }
  // The four fog lamps of the bridge (bridgeRails in fog_art.js).
  for (const y of [22.6, 26]) lit.push([6 * T, y * T - 20, 74, .75])
  // The tone runs outwards and the fog follows it, then it closes again.
  for (const [id, x, y] of BELLS) {
    const s = ago(E, id)
    if (s < RING) { const k = clamp(s / .9), r = 40 + 190 * k * (2 - k); opens.push([U(x) + 18, V(y) - 40, r, clamp((RING - s) / 3)]); if (s < 1.6) objects.push([-1, () => art.oval(U(x) + 6, V(y), 14 + s * 60, 5 + s * 22, '#fff1c4' + alpha(.22 * (1 - s / 1.6)))]) }
  }
  const den = ago(E, 'fw_den')
  if (den < 6) opens.push([U(28) - 10, V(38) - 16, 70 + 50 * clamp(den), clamp((6 - den) / 2)])
  const s = ago(E, 'fw_echo')
  if (s < 5) opens.push([U(14), V(35), 60 + s * 26, clamp((5 - s) / 2.5)])
  low(E)
  tracks(E)
  // Wisps close to the ground, soft and few, in front of the roots and behind people.
  for (let i = 0; i < 6; i++) {
    const span = view.w + 260, x = view.x - 130 + ((i * 191 + t * (5 + i)) % span + span) % span, y = view.y + ((i * 97 + 40) % view.h)
    objects.push([y, () => { art.glow(x, y, 46, '#eef6f61c'); art.glow(x + 38, y + 5, 34, '#eef6f618') }])
  }
}
// The last fog lies in the hollow, breathed out by three holes in the moss, and the ditch draws it away: it slides over
// the northern edge, runs along the floor like water and out over the stream.
const HOLES = [[26.4, 17.9], [31.7, 19.4], [33.6, 16.9]], DITCH = [48, 39, 43]
const LEVEL = [[27.6, 18.6], [29, 15.9], [31.4, 16.4], [32.4, 18.8], [30, 19.6]]
function low({ art, t, view, objects, trip, people }) {
  const near = (x, y, far) => x > view.x - far && x < view.x + view.w + far && y > view.y - far && y < view.y + view.h + far
  if (near(U(30), V(17), 220)) {
    const much = trip?.fog ? 1 : .55
    LEVEL.forEach(([x, y], n) => {
      const a = U(x) + Math.sin(t * .16 + n * 2) * 22, b = V(y) + Math.cos(t * .13 + n) * 5
      objects.push([b - 14, () => { for (const s of [-24, 0, 24]) art.oval(a + s, b + Math.sin(n + s) * 2, 21, 5, '#eef6f6' + alpha(.13 * much)); art.glow(a, b, 40, '#eef6f6' + alpha(.2 * much)) }])
    })
    HOLES.forEach(([x, y], n) => objects.push([V(y) - 16, () => {
      const a = U(x), b = V(y) - 9
      art.oval(a, b, 5, 2.6, '#86ab84'); art.oval(a, b, 3.6, 1.7, '#33403a')
      for (let i = 0; i < 3; i++) { const k = (t * .22 + i / 3 + n * .21) % 1; art.oval(a + Math.sin(k * 5 + n) * 4, b - k * 22, 2 + k * 7, 1.4 + k * 3.4, '#f2f8f8' + alpha(.5 * much * Math.sin(k * Math.PI))) }
    }]))
  }
  // Over the floor of the ditch and under everybody who stands there.
  // Its near wall stands before whoever is down there: the fox is in it, not on it.
  if (near(U(43), V(43), 260)) objects.push([V(43) + 3, () => {
    const y = DITCH[2] * T + 18
    for (let x = Math.round(39.7 * T); x < 48.45 * T; x += 6) { art.rect(x, y, 3, 6, '#8f7050'); art.rect(x + 3, y, 3, 6, '#9c7c59'); art.rect(x, y, 6, 1, '#c2a077') }
  }])
  // Whoever climbs down stands up to the knees in it: the wall and the fog close in front of their legs.
  for (const [x, y] of people) if (y > DITCH[2] * T + 1 && y < V(DITCH[2]) + 3 && x > DITCH[1] * T + 20 && x < 48.3 * T) objects.push([y + .5, () => {
    for (let s = 0; s < 3; s++) art.oval(x + Math.sin(t * .7) * 2, y - 2, 21 - s * 5, 7 - s * 1.6, '#e3eeee' + alpha(.5))
    for (let n = -3; n < 4; n++) { const a = Math.round(x / 6) * 6 + n * 6; art.rect(a, DITCH[2] * T + 18, 3, 6, '#8f7050'); art.rect(a + 3, DITCH[2] * T + 18, 3, 6, '#9c7c59'); art.rect(a, DITCH[2] * T + 18, 6, 1, '#c2a077') }
  }])
  if (near(U(43), V(43), 260)) objects.push([-1, () => {
    const y = DITCH[2] * T + 12
    for (let n = 0; n < 16; n++) {
      const k = (t * .075 + n / 16) % 1, x = U(DITCH[0]) - k * (U(DITCH[0]) - U(DITCH[1]) + 60), out = clamp((U(DITCH[1]) - 6 - x) / 50), much = .5 * clamp(k * 6) * clamp((1 - k) * 5)
      // Long, thin and overlapping, so that it reads as one stream; three layers make its edge soft.
      for (let s = 0; s < 3; s++) art.oval(x, y + 3 + Math.sin(n * 2.4 + t * .4) * 1.5 + out * 14, 40 - s * 9 + out * 10, 6.5 - s * 1.8 + out * 5, '#eef6f6' + alpha(much * .34 * (1 - out * .3)))
    }
    for (let n = 0; n < 6; n++) { const k = (t * .3 + n * .37) % 1, x = U(41 + n * 1.25); art.oval(x + Math.sin(n + k * 2) * 3, y - 34 + k * 34, 9 - k * 3, 3 + k * 2, '#eef6f6' + alpha(.42 * Math.sin(k * Math.PI))) }
  }])
}
// Called for this map in place of the plain mist (life.js `weather`), after lamps and night.
// While the two are apart a lamp is only a pale spot far away: nothing beside it can be made out.
export const veil = (c, trip, view, t, slot) => {
  const other = aside.spot(slot)
  if (other) opens.push([other[0], other[1] - 10, 0, 1]) // the story shows somebody there (fog_art.js)
  const thick = trip.fog ?? 0, k = thick === 2 ? .2 : 1
  for (const [x, y, r, s] of lit) opens.push([x, y, r * (k < 1 ? .5 : 1), s * k])
  lit.length = 0
  fog(c, view, { t, thick, minutes, opens, slot })
}
