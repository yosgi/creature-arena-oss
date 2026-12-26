// Field skills: saplings to cut, cracked rocks to smash, boulders to push, and the partner that
// does it. skills.py checks who may and from where; this module only draws scene.obstacles and
// scene.skillEvents.
import { tr } from './i18n.js'
import { all } from './maps/index.js'
import { Pix } from './maps/pix.js'
import { watcher } from './world/watcher.js'
const started = new Map()   // event key -> local start time in seconds
const LENGTH = 1.1
let ctx = null              // current canvas, set by draw()

const now = () => performance.now() / 1000

// Only remaining obstacles get a prompt.
export function offers(scene) {
  return (scene.obstacles || []).filter(o => !o.open)
}
// "Let Charmander use Cut", or what happens when nobody in the team can; the key then tells who could.
const TOO_HARD = { cut: tr('砍不断'), smash: tr('敲不碎'), strength: tr('推不动') }
export function label(o) {
  return o.who ? tr('让{who}用{move}', { who: o.who, move: o.move }) : TOO_HARD[o.kind] || tr('查看')
}
// The obstacle under a tap, including the taller part of boulders and saplings.
export function at(scene, i, j) {
  return offers(scene).find(o => o.x === i && (o.y === j || o.y === j + 1))
}

function eventKey(e) { return e[0] + '-' + e[1] }
function active(scene, id) {
  for (const e of scene.skillEvents || []) {
    if (!e || e[1] !== id) continue
    const s = started.get(eventKey(e))
    if (s !== undefined && now() - s < LENGTH) return [e, now() - s]
  }
  return null
}

export function update(scene, beep) {
  for (const e of scene.skillEvents || []) {
    if (!e || started.has(eventKey(e))) continue
    started.set(eventKey(e), now())
    const kind = e[2]
    if (kind === 'cut') { beep('rustle'); beep('hit', 0, .3) }
    else if (kind === 'smash') { beep('hit', 0, .18); beep('knockDown', 0, .36) }
    else { beep('step', 0, .1); beep('step', 0, .35); beep('knockDown', 0, .6) }
  }
  if (started.size > 24) for (const [k, s] of started) if (now() - s > 5) started.delete(k)
}

// Scale by k around the feet (u, v), so that objects match the trees and rocks beside them.
function big(u, v, k, draw) {
  ctx.save()
  ctx.translate(Math.floor(u), Math.floor(v))
  ctx.scale(k, k)
  draw()
  ctx.restore()
}
const ease = k => k < 0 ? 0 : k > 1 ? 1 : k * k * (3 - 2 * k)

function sapling(art, u, v, t, tilt = 0, alpha = 1) {
  const { rect, oval } = art, c = ctx
  c.save()
  c.globalAlpha *= alpha
  c.translate(Math.floor(u), Math.floor(v))
  c.rotate(tilt)
  oval(2, -1, 11, 4, '#15342e45')
  rect(-3, -16, 6, 16, '#4a2f2a')
  rect(-2, -16, 4, 15, '#7b4f35')
  rect(-1, -12, 1, 10, '#a9744a')
  // A thin sapling with a yellow-green scanline crown like art.tree, much lower and brighter than
  // real trees.
  for (const [dx, dy, w] of [[0, -20, 9], [-6, -24, 6], [6, -25, 6], [0, -31, 7]]) {
    for (let i = -w; i <= w; i++) {
      const r = Math.sqrt(w * w - i * i) * .88
      rect(dx + i, dy - r, 1, 2 * r + 2, '#2c5a35')
      rect(dx + i, dy - r, 1, r * 1.6 + 1, '#4f9a45')
      rect(dx + i, dy - r, 1, r * 1.1, '#7fc25a')
      if (i < w * .4) rect(dx + i, dy - r, 1, r * .45, '#c4e88a')
    }
  }
  // White slanted notches on the trunk: it can be cut.
  for (let k = 0; k < 5; k++) rect(-3 + k, -9 + k, 1, 1, '#fff6d6')
  c.restore()
  // A glint now and then shows that something can be done here.
  if (alpha === 1 && !tilt && (t * .8 + u * .01) % 2.6 < .25) {
    rect(u + 9, v - 40, 1, 5, '#fffbe0')
    rect(u + 7, v - 38, 5, 1, '#fffbe0')
  }
}
function stumpShape(art, u, v) {
  const { rect, oval } = art
  oval(u, v, 8, 3, '#15342e30')
  oval(u, v - 2, 6, 3, '#6b4630')
  oval(u, v - 3, 5, 2, '#c99a64')
  oval(u, v - 3, 2, 1, '#8a5a3c')
  rect(u + 5, v - 3, 3, 1, '#6aa957')
  rect(u + 6, v - 5, 1, 2, '#6aa957')
}
function crackedRockShape(art, u, v, t, shake = 0) {
  const { rect, oval, line } = art
  const a = u + shake
  oval(u, v, 12, 4, '#15342e40')
  oval(a, v - 9, 12, 10, '#4a4550')
  oval(a, v - 10, 11, 9, '#a39a90')
  oval(a - 3, v - 14, 6, 3, '#d8d0c2')
  // Zigzag cracks: it can be smashed.
  line(a - 2, v - 18, a + 1, v - 12, '#2b2530', 2)
  line(a + 1, v - 12, a - 3, v - 7, '#2b2530', 2)
  line(a - 3, v - 7, a + 2, v - 1, '#2b2530', 2)
  line(a + 1, v - 12, a + 7, v - 10, '#2b2530', 1)
  if ((t * .8 + u * .01) % 2.6 < .25) rect(a + 5, v - 17, 2, 2, '#fffbe0')
}
function rubbleShape(art, u, v) {
  const { oval } = art
  for (const [dx, dy, r] of [[-6, 0, 3], [3, -1, 4], [7, 2, 2], [-1, 3, 2]]) {
    oval(u + dx, v + dy, r, r * .7, '#6c6570')
    oval(u + dx - .5, v + dy - .5, r - 1, r * .5, '#b3aa9e')
  }
}
// Rows of a weathered stone, wider at the bottom right and flat where it stands: left and right rim.
const STONE_ROWS = [[-3, 4], [-6, 7], [-8, 9], [-10, 10], [-11, 11], [-12, 12], [-12, 12], [-13, 13], [-13, 13], [-13, 14], [-14, 14], [-14, 14], [-14, 14], [-14, 14], [-14, 14], [-13, 14], [-13, 14], [-13, 13], [-12, 13], [-11, 12], [-9, 10]]
function boulderShape(art, u, v) {
  const { rect, oval } = art, top = v - 20
  oval(u + 2, v + 1, 16, 5, '#15342e50')
  STONE_ROWS.forEach(([a, b], j) => {
    rect(u + a - 1, top + j, b - a + 2, 1, '#3f3a3c')
    if (j === 0 || j === 20) return
    // Three planes: the lit top, the front, and the side away from the light.
    const lit = Math.max(a, Math.min(b, 7 - j * .5)), dark = Math.max(a, Math.min(b, 9 - Math.abs(j - 13) * .35))
    rect(u + a, top + j, b - a, 1, j < 8 ? '#b9b0a2' : '#978d82')
    if (j < 8) rect(u + a + 1, top + j, Math.max(1, lit - a - 2), 1, '#d2cabb')
    rect(u + dark, top + j, b - dark, 1, j < 8 ? '#978d82' : '#766c66')
  })
  // Chips, a crack and lichen instead of a shine.
  for (const [x, y, w, c] of [[-9, 10, 4, '#aca294'], [-4, 13, 5, '#aca294'], [-11, 15, 3, '#7f756d'], [1, 9, 4, '#857b72'], [-6, 17, 5, '#7f756d'], [10, 11, 2, '#8d837a'], [-7, 4, 4, '#e3dccd'], [0, 2, 3, '#e3dccd']]) rect(u + x, top + y, w, 1, c)
  for (const [x, y] of [[-3, 7], [-2, 8], [-2, 9], [-1, 10], [-1, 11], [-2, 12]]) rect(u + x, top + y, 1, 1, '#5d5450')
  for (const [x, y, w] of [[-8, 6, 3], [-9, 7, 2], [4, 3, 3], [5, 4, 2]]) rect(u + x, top + y, w, 1, '#c9b45f')
  // Moss around the base: nobody has pushed it for a long time.
  for (let k = -12; k <= 11; k += 3) rect(u + k, v - 2 + Math.abs(k) * .1, 3, 2, k & 1 ? '#5d8f4c' : '#76a856')
  // Two dents like handprints: it can be pushed.
  for (const x of [1, 6]) { rect(u + x, v - 9, 3, 3, '#5f5650'); rect(u + x, v - 11 + (x & 1), 1, 2, '#5f5650'); rect(u + x + 2, v - 11 + (x & 1), 1, 2, '#5f5650'); rect(u + x, v - 6, 3, 1, '#b3a99b') }
}
function stump(art, u, v) { big(u, v, 1.5, () => stumpShape(art, 0, 0)) }
function crackedRock(art, u, v, t, shake = 0) { big(u, v, 1.5, () => crackedRockShape(art, 0, 0, t + u * .0125, shake)) }
function rubble(art, u, v) { big(u, v, 1.5, () => rubbleShape(art, 0, 0)) }
// Some maps have something of their own to push (`boulders` in maps/index.js). It rolls: the angle
// follows from the column, so it neither jumps when the push begins nor when it ends.
const BOULDERS = all('boulders'), rolled = new Map(), STEPS = 24
function boulder(art, u, v, id) {
  const own = BOULDERS[id]
  if (!own) return big(u, v, 1.5, () => boulderShape(art, 0, 0))
  const [w, h, ax, ay] = own.size, step = Math.round(u / own.around * STEPS) % STEPS, key = id + '-' + step
  if (!rolled.has(key)) {
    const p = new Pix(w, h, ax, ay), canvas = document.createElement('canvas')
    own.paint(p, step / STEPS)
    canvas.width = w; canvas.height = h
    canvas.getContext('2d').putImageData(new ImageData(p.data, w, h), 0, 0)
    rolled.set(key, canvas)
  }
  ctx.drawImage(rolled.get(key), Math.round(u) - ax, Math.round(v) - ay)
}
// Floats above the trees like a ball, visible even behind them.
function pouch(art, u, ground, t) {
  const { rect, oval, glow } = art
  const v = ground - 19 + Math.sin(t * 2.4) * 2
  oval(u, ground - 1, 6, 2.5, '#1b2a3a44')
  glow(u, v - 5, 9 + Math.sin(t * 3) * 2, '#fff0a055')
  oval(u, v - 3, 5, 4, '#9b6a3c')
  rect(u - 2, v - 8, 4, 2, '#7a4f2c')
  rect(u - 1, v - 9, 2, 1, '#ffe48a')
  if ((t * 1.3) % 1.8 < .3) { rect(u + 5, v - 11, 1, 4, '#fffbe0'); rect(u + 4, v - 10, 3, 1, '#fffbe0') }
}

// The prize in the corner is a floating ball in the colour of its kind.
function prize(art, u, v, t, kind) {
  const { rect, oval, glow } = art
  const y = v - 24 + Math.sin(t * 2.4) * 2, crown = kind === 'ball_crown'
  oval(u, v - 1, 6, 2.5, '#1b2a3a44')
  glow(u, y, 17 + Math.sin(t * 3) * 2, '#ffe89a77')
  oval(u, y, 8, 8, '#2a2438'); oval(u, y, 7, 7, '#fbf6ea')
  for (let k = 0; k < 7; k++) { const w = Math.sqrt(49 - (k + .5) ** 2); rect(u - w, y - 1 - k, w * 2, 1, ({ ball_crown: '#f0b429', ball_night: '#33509c' })[kind] || '#e2504a') }
  rect(u - 7, y - 1, 14, 2, '#2a2438'); oval(u, y, 2.6, 2.6, '#2a2438'); oval(u, y, 1.6, 1.6, '#ffffff')
  if (crown) for (const x of [-4, 0, 4]) rect(u + x - 1, y - 10 - (x ? 0 : 1), 2, 3, '#ffe27a')
}

// The partner jumps in from the side of the move and fades out afterwards.
function partner(art, ids, form, u, v, k, face) {
  const pop = ease(k / .15) * (k > .85 ? Math.max(0, 1 - (k - .85) / .25) : 1)
  if (pop <= 0) return
  art.glow(u, v - 12, 14 * pop, '#fff3b066')
  const c = ctx
  c.save()
  c.globalAlpha *= pop
  art.sprite(ids[form], u, v - (1 - pop) * 10, face, 'Idle', .8 * (.6 + .4 * pop))
  c.restore()
}

export function draw(art, c, objects, scene, view, t, ids) {
  ctx = c
  const { x, y, w, h } = view
  for (const o of scene.obstacles || []) {
    const u = o.x * 24 + 12, v = o.y * 24 + 20
    if (o.cache) {
      const [cx, cy] = o.cache, pu = cx * 24 + 12, pv = cy * 24 + 18
      if (pu > x - 30 && pu < x + w + 30 && pv > y - 30 && pv < y + h + 30) {
        if (o.ball) objects.push([pv + 80, () => prize(art, pu, pv, t, o.ball)])
        else objects.push([pv + 80, () => pouch(art, pu, pv, t)])
      }
    }
    if (u < x - 60 || u > x + w + 60 || v < y - 40 || v > y + h + 60) continue
    const live = active(scene, o.id)
    if (!live) {
      if (o.kind === 'cut') objects.push([v, () => o.open ? stump(art, u, v) : sapling(art, u, v, t)])
      else if (o.kind === 'smash') objects.push([v, () => o.open ? rubble(art, u, v) : crackedRock(art, u, v, t)])
      else objects.push([v, () => boulder(art, u, v, o.id)])
      continue
    }
    const [e, age] = live, k = age / LENGTH
    const [, , kind, form, ox, oy, tx, ty] = e
    const bu = ox * 24 + 12, bv = oy * 24 + 20
    // It stands on the side near you, or near whoever is closer in a shared picture.
    const dx = Math.sign(watcher(bu, bv)[0] - bu) || 1
    const pu = bu + dx * 8, pv = bv + 15
    const face = dx > 0 ? 6 : 2
    // Obstacles sort by y; partner and effects are on top, never hidden by trees in front.
    const TOP = 1e9
    if (kind === 'cut') {
      objects.push([bv, () => {
        if (k < .35) sapling(art, bu, bv, t)
        else if (k < .8) { stump(art, bu, bv); sapling(art, bu, bv, t, -dx * ease((k - .35) / .45) * 1.4, 1 - ease((k - .55) / .25)) }
        else stump(art, bu, bv)
      }])
      objects.push([TOP, () => {
        // Two white slashes.
        if (k > .22 && k < .5) {
          const s = (k - .22) / .28
          for (const off of [-5, 5]) art.line(bu - 16 * dx, bv - 30 + off + s * 8, bu + 16 * dx, bv - 8 + off - s * 8, '#ffffffdd', 2)
        }
        if (k > .35 && k < .95) for (let n = 0; n < 8; n++) {
          const q = (k - .35) * 46
          art.rect(bu + Math.sin(n * 2.1) * q, bv - 26 + q * .7 + Math.cos(n * 1.7) * 5, 2, 2, n % 2 ? '#c4e88a' : '#4f9a45')
        }
      }])
    } else if (kind === 'smash') {
      objects.push([bv, () => {
        if (k < .36) crackedRock(art, bu, bv, t, Math.sin(age * 60) * 2 * (k / .36))
        else rubble(art, bu, bv)
      }])
      objects.push([TOP, () => {
        if (k < .36) return
        const q = (k - .36) / .64
        for (let n = 0; n < 10; n++) {
          const a = n * Math.PI / 5 + .3
          art.rect(bu + Math.cos(a) * q * 30, bv - 14 + Math.sin(a) * q * 16 + q * q * 24, 3, 3, n % 2 ? '#b8afa4' : '#4a4550')
        }
        if (q < .4) art.glow(bu, bv - 12, 24 * (1 - q), '#fff1c0aa')
      }])
    } else {
      const s = ease((k - .25) / .55)
      const cu = (ox + (tx - ox) * s) * 24 + 12, cv = (oy + (ty - oy) * s) * 24 + 20
      objects.push([cv, () => boulder(art, cu, cv, e[1])])
      objects.push([TOP, () => {
        if (k > .25 && k < .9) for (let n = 0; n < 4; n++)
          art.oval(cu - (tx - ox) * 18 - (ty - oy) * 0 + n * 5 - 7, cv + 3 - (ty - oy) * 14, 3 + n, 2, '#e6d6aa88')
      }])
    }
    objects.push([TOP + 1, () => partner(art, ids, form, pu, pv, k, face)])
  }
}

// The remaining obstacle, drawn still, for the outline of the current target.
export function still(art, g, o, t) {
  const u = o.x * 24 + 12, v = o.y * 24 + 20, previous = ctx
  ctx = g
  try {
    if (o.kind === 'cut') sapling(art, u, v, t)
    else if (o.kind === 'smash') crackedRock(art, u, v, t)
    else boulder(art, u, v, o.id)
  } finally { ctx = previous }
}
