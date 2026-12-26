// What moves in the Misty Woods: bells, dripping nets, lamps, and the wisps along the ground. It also
// gathers for the fog (fog_woods_fog.js) where it has to open.
import { fog } from './fog_woods_fog.js'

const T = 24, U = x => x * T + 12, V = y => y * T + 21
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const alpha = k => Math.round(clamp(k) * 255).toString(16).padStart(2, '0')
const note = (art, x, y, hue) => { art.oval(x, y, 2.4, 1.9, hue); art.rect(x + 1.5, y - 9, 1, 9, hue); art.rect(x + 2, y - 9, 4, 2, hue) }
// The bell posts along the road and the thing in PLAY that rings each of them.
export const BELLS = [['fw_bell0', 15, 22], ['fw_bell1', 23, 24], ['fw_bell2', 35, 22], ['fw_bell3', 49, 22]]
const RING = 7
const ago = (E, id) => E.row(id)?.ago ?? 99
const lamp = (E, x, y, r) => { if (E.dark > .05) { E.art.rect(x - 3, y - 4, 7, 8, '#fff0bd'); E.art.glow(x, y, r + Math.sin(E.t * 2 + x) * 1.4, '#ffd99266') } }

export const live = {
  fw_bellpost(E, u, v) {
    const { art, t } = E, mine = BELLS.find(([, x, y]) => U(x) === u && V(y) === v), s = mine ? ago(E, mine[0]) : 99
    const a = s < RING ? Math.sin(s * 7) * .6 * (1 - s / RING) : Math.sin(t * .9 + u) * .05, x = u + 18 + Math.sin(a) * 9, y = v - 54 + Math.cos(a) * 9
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
export const lamps = { fw_bridgelight: [[-12, -26, 78, '#ffd99a'], [-12, 46, 78, '#ffd99a']], fw_lamp: [0, -45, 74, '#ffd99a'], fw_halt: [92, -48, 60, '#ffd99a'], fw_glow: [1, -9, 26, '#8ff0d6'] }

// ---- What the fog has to know. `scene` runs before the fog of the same picture is drawn. ----
const opens = []
let minutes = 720
export function scene(E) {
  const { look, people, t, art, objects, view } = E
  opens.length = 0; minutes = E.minutes
  for (const [x, y] of people) opens.push([x, y - 10, 0, 1])
  for (const [kind, i, j] of look.things) {
    if (kind === 'fw_lamp') opens.push([U(i), V(j) - 30, 62 + E.dark * 26, .7])
    else if (kind === 'fw_halt') opens.push([U(i) + 54, V(j) - 30, 96, .75])
  }
  // The four fog lamps of the bridge (bridgeRails in fog_art.js).
  for (const y of [22.6, 26]) opens.push([6 * T, y * T - 20, 74, .75])
  // The tone runs outwards and the fog follows it, then it closes again.
  for (const [id, x, y] of BELLS) {
    const s = ago(E, id)
    if (s < RING) { const k = clamp(s / .9), r = 40 + 190 * k * (2 - k); opens.push([U(x) + 18, V(y) - 40, r, clamp((RING - s) / 3)]); if (s < 1.6) objects.push([-1, () => art.oval(U(x) + 6, V(y), 14 + s * 60, 5 + s * 22, '#fff1c4' + alpha(.22 * (1 - s / 1.6)))]) }
  }
  const s = ago(E, 'fw_echo')
  if (s < 5) opens.push([U(14), V(35), 60 + s * 26, clamp((5 - s) / 2.5)])
  // Wisps close to the ground, soft and few, in front of the roots and behind people.
  for (let i = 0; i < 6; i++) {
    const span = view.w + 260, x = view.x - 130 + ((i * 191 + t * (5 + i)) % span + span) % span, y = view.y + ((i * 97 + 40) % view.h)
    objects.push([y, () => { art.glow(x, y, 46, '#eef6f61c'); art.glow(x + 38, y + 5, 34, '#eef6f618') }])
  }
}
// Called for this map in place of the plain mist (life.js `weather`), after lamps and night.
export const veil = (c, trip, view, t, slot) => fog(c, view, { t, thick: trip.fog ?? 0, minutes, opens, slot })
