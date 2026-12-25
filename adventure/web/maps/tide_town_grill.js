// The skewer stall of Tide Town in its easter egg (server/stories/tide_grill.py): charcoal, flames,
// eight skewers, and the small apron. The stall itself is the prop tt_grill.
import { partner } from './tide_town_state.js'

const TRAY = [12, -24] // middle of the charcoal, from the ground point of the stall
const COLORS = { cold: '#e79a8e', raw: '#e79a8e', first: '#dd8757', second: '#c46c34', done: '#9b4a22', blaze: '#c46c34', roar: '#4a2a26', lit: '#9b4a22', ash: '#241f26' }
const since = { state: '', at: 0 }

function skewer(c, x, y, color, green, flip) {
  c.fillStyle = '#e8c68c'
  c.fillRect(x, y - 11 - flip, 1, 17)
  for (let n = 0; n < 3; n++) {
    c.fillStyle = '#2a1d1c'
    c.fillRect(x - 1, y - 6 + n * 4 - flip, 3, 1)
    c.fillStyle = n === 1 ? green : color
    c.fillRect(x - 1, y - 9 + n * 4 - flip, 3, 3)
  }
}

// Flames of `tall` pixels over a bed `wide` to each side, in steps of two pixels; from..to is the part
// that burns (0 to 1, from left to right).
const FIRE = [['#b8322a', 1], ['#f0642a', .82], ['#ffa63a', .6], ['#ffe07a', .36], ['#fffbe0', .14]]
function flames(c, u, v, t, wide, tall, from = 0, to = 1) {
  const heights = []
  for (let dx = -wide; dx <= wide; dx += 2) {
    const k = (dx + wide) / (2 * wide), edge = 1 - Math.abs(dx / wide) ** 3 * .75
    // Tongues: tall narrow peaks that wander, over a slower breath of the whole fire.
    const tongue = Math.abs(Math.sin(dx * .33 + t * 3.1)) ** 1.6 * .6 + Math.abs(Math.sin(dx * .21 - t * 5.3)) * .4
    const part = Math.max(0, Math.min(1, (k - from) * 8 + 1, (to - k) * 8 + 1))
    heights.push([dx, tall * edge * part * (.35 + .65 * tongue) * (.92 + .08 * Math.sin(t * 13))])
  }
  for (const [color, share] of FIRE) {
    c.fillStyle = color
    for (const [dx, high] of heights) {
      const h = Math.round(high * share / 2) * 2, foot = Math.round((dx / wide) ** 4 * Math.min(8, tall * .16))
      // The tips lean with the wind from the sea.
      for (let k = foot; k < h; k += 2) c.fillRect(Math.round(u + dx + Math.sin(t * 7 + k * .16) * k * .07), v - k, 2, 2)
    }
  }
}
function sparks(c, u, v, t, count, high) {
  for (let n = 0; n < count; n++) {
    const k = (t * (.55 + n % 3 * .13) + n * .37) % 1
    c.fillStyle = k < .4 ? '#ffe9a0' : k < .75 ? '#ff9a3a' : '#c8442c'
    c.fillRect(Math.round(u - 15 + n * 7.3 % 31 + Math.sin(t * 3 + n * 2 + k * 5) * 4), Math.round(v - 4 - k * high), k < .5 ? 2 : 1, k < .5 ? 2 : 1)
  }
}
// The breath from the mouth to the tray, growing on its way.
function breath(art, u, v, t, age, long, big) {
  const from = partner.at
  if (!from || age > long) return
  const [x, y] = [from[0], from[1] - (big ? 26 : 17)], reach = Math.min(1, age * 6), end = Math.max(0, (age - long + .25) * 4)
  for (const [color, size] of [['#f0642a', 1], ['#ffa63a', .7], ['#ffe98f', .4]]) {
    for (let k = end; k < reach; k += .08) {
      const r = Math.max(1, (2 + k * (big ? 9 : 5)) * size + Math.sin(t * 30 + k * 9))
      art.oval(x + (u - x) * k + Math.sin(t * 24 + k * 7) * 1.5, y + (v - y) * k, r, r * .8, color)
    }
  }
}

// Charizard close at the counter: three skewers with their sticks over the edge, each where its claw is when
// it stands before it (server/stories/tide_grill.py, reach). The arm is that of its own picture.
const NEAR = [751, 759, 767]
const TURNS = ['first', 'second', 'done']
function handful(c, v, state, age) {
  const turned = state === 'lit' ? 3 : TURNS.indexOf(state)
  NEAR.forEach((x, n) => {
    const busy = n === turned && age < 1.2, half = busy && Math.abs(Math.cos(age * 7.8)) < .5
    const done = n < turned || n === turned && age > .6, lift = busy ? Math.round(Math.max(0, Math.sin(age * 7))) : 0
    c.fillStyle = '#e8c68c'
    c.fillRect(x, v - 7 - lift, 1, 20)
    const meat = done ? ['#c8743a', '#9b4a22', '#6b2f18'] : ['#f6bdb0', '#e79a8e', '#b8665e'], leek = ['#a8cc6a', '#7fae4e', '#527a34']
    for (let k = 0; k < 3; k++) {
      // Light from the left, round corners; edge on while it turns.
      const y = v - 5 + k * 4 - lift, [light, body, dark] = k === 1 ? leek : meat, box = (color, a, b, w, h) => { c.fillStyle = color; c.fillRect(x + a, y + b, w, h) }
      if (half) { box(dark, -1, 0, 3, 3); box(body, 0, 0, 1, 3); continue }
      box(dark, -2, 0, 5, 3); box(body, -2, 0, 4, 2); box(light, -1, 0, 2, 1); box('#4a2a26', -1, 3, 3, 1)
    }
  })
}

// Height of the flames by what stands on the fire.
const LOW = { raw: 20, first: 19, second: 17, done: 15, lit: 11 }
function grill({ art, c, t }, x, y, state) {
  if (since.state !== state) Object.assign(since, { state, at: t })
  const age = t - since.at, u = x + TRAY[0], v = y + TRAY[1], cold = state === 'cold', burnt = state === 'ash'
  const roar = state === 'roar', blaze = state === 'blaze' || roar
  // Glowing charcoal
  for (let n = 0; n < 11; n++) {
    const beat = Math.sin(t * 3 + n * 1.9)
    c.fillStyle = cold ? n % 3 ? '#4a4450' : '#6a6470' : burnt ? n % 3 ? '#8d8790' : '#5d5862' : beat > .2 ? '#ffb04a' : '#d8482c'
    c.fillRect(u - 16 + n * 3, v - 1 + n % 2 * 2, 2, 2)
  }
  if (!burnt && !cold) art.glow(u, v - 4, roar ? 96 : blaze ? 64 : 30, blaze ? '#ffb04a' : '#ff8a3c66')
  if (!cold && !burnt && !blaze) {
    // It catches where the tail touched the charcoal and runs along the tray.
    const run = state === 'raw' ? age * 1.3 : 1
    flames(c, u, v + 1, t, 17, LOW[state] + (state === 'raw' ? 16 * Math.max(0, 1 - age * .8) : 0), .5 - run / 2, .5 + run / 2)
  }
  const count = state === 'lit' ? 3 : 8, near = partner.big && partner.at[1] < y + 6 && (state === 'raw' || state === 'lit' || TURNS.includes(state))
  if (near) handful(c, v, state, age)
  for (let n = 0; n < count && !near; n++) {
    // Turned one after the other, from left to right.
    const p = age * 9 - n, flip = TURNS.includes(state) && p > 0 && p < 1.6 ? Math.sin(p / 1.6 * Math.PI) * 6 : 0
    const before = { first: 'raw', second: 'first', done: 'second' }[state]
    skewer(c, u - 15 + n * (count === 3 ? 12 : 4) + (count === 3 ? 3 : 0), v, COLORS[p > .8 || !before ? state : before], burnt ? '#38313a' : '#7fae4e', flip)
  }
  if (blaze) {
    // Middle: one wave of fire from side to side, the skewers in it. Big: a wall higher than the roof.
    const up = Math.min(1, age * 7), high = roar ? 62 * up * Math.max(.45, 1.1 - age * .35) : 30 * up * Math.max(.3, 1.15 - age * .7)
    flames(c, u, v + 2, t, roar ? 25 : 18, high)
    sparks(c, u, v - high * .5, t, roar ? 16 : 8, roar ? 58 : 34)
    breath(art, u, v, t, age, roar ? .75 : .5, roar)
    return
  }
  if (!cold && !burnt) sparks(c, u, v, t, state === 'lit' ? 2 : 4, 20)
  const smoke = cold ? 0 : burnt ? 7 : 3
  for (let n = 0; n < smoke; n++) {
    const k = (t * (burnt ? .45 : .3) + n / smoke) % 1, a = (1 - k) * (burnt ? .75 : .4)
    art.oval(u - 10 + n * 20 / smoke + Math.sin(t * 1.5 + n * 2 + k * 4) * 4, v - 12 - k * (burnt ? 44 : 30), 2 + k * 4, 2 + k * 3.4, (burnt ? 'rgba(60,54,64,' : 'rgba(255,255,255,') + a + ')')
  }
}

// Eight by nine pixels of cloth with a flame on the pocket.
function cloth(c, x, y, k = 1) {
  const box = (color, a, b, w, h) => { c.fillStyle = color; c.fillRect(x + a * k, y + b * k, w * k, h * k) }
  box('#4a2f2a', -5, 0, 11, 10)
  box('#fff6e2', -4, 1, 9, 8)
  box('#d8503c', -4, 1, 9, 2)
  box('#f2913a', -1, 5, 3, 3)
  box('#ffe07a', 0, 6, 1, 2)
}
function apron({ c, t }, x, y, state) {
  if (state === 'hung') {
    // On a nail at the front of the stall, moving a little in the wind.
    const sway = Math.sin(t * 1.8) * .6
    c.fillStyle = '#4a2f2a'
    c.fillRect(x + 27, y - 39, 2, 3)
    cloth(c, x + 28 + sway, y - 36)
    return
  }
  const at = partner.at
  if (at) cloth(c, at[0], at[1] - 15 + Math.sin(t * 3) * .4)
}

export const eggs = { 'skewers.grill': grill, 'skewers.apron': apron }
