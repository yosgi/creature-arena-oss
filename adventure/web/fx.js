// Effects for the field: footstep dust, falling leaves, swaying grass, sprite bobbing, and the
// light of the hour (lighting.js). Plain canvas 2D with hard-edged pixels like art.js.
//
// - Coordinates are world pixels and the context is already translated by -view.x, -view.y.
// - Nothing is allocated per frame: particles live in fixed typed arrays.
// - Quality is 'low' or 'high', chosen from the device. Feed frame times to fx.frame(ms): above 20
//   ms for a while it drops to low.

import { HOUSES } from './maps/index.js'
import { createLighting } from './lighting.js'

const TAU = Math.PI * 2

// Reproducible random numbers (mulberry32), so equal seeds give equal screenshots.
function rng(seed) {
  let a = seed >>> 0 || 1
  return () => {
    a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

// Hash an id to a phase in 0..1, so sprites do not bob in step.
function phaseOf(id) {
  let h = (typeof id === 'number' ? id : String(id).split('').reduce((s, ch) => s * 31 + ch.charCodeAt(0), 7)) | 0
  h = Math.imul(h ^ (h >>> 16), 0x45d9f3b)
  h = Math.imul(h ^ (h >>> 16), 0x45d9f3b)
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296
}

// Default quality: low on small screens, few cores, data saver or reduced motion.
export function detectQuality(win = typeof window !== 'undefined' ? window : null) {
  if (!win) return 'high'
  const nav = win.navigator || {}
  const short = Math.min(win.innerWidth || 0, win.innerHeight || 0)
  const coarse = !!win.matchMedia?.('(pointer: coarse)').matches
  const reduced = !!win.matchMedia?.('(prefers-reduced-motion: reduce)').matches
  const cores = nav.hardwareConcurrency || 8
  const memory = nav.deviceMemory || 8
  const saveData = !!nav.connection?.saveData
  if (reduced || saveData || cores <= 4 || memory <= 4) return 'low'
  if (short && short < 600 && coarse) return 'low'
  return 'high'
}

// Lights for map.buildings (windows, lighthouse, street lamps) in world coordinates. Cacheable per
// region, since buildings do not move.
export function buildingLights(buildings, tile = 24) {
  const out = []
  for (const [i, j, kind] of buildings || []) {
    const u = i * tile + 12, v = j * tile + 21
    if (kind === 'light') out.push({ x: u, y: v - 72, r: 54, color: '#fff27d' })
    else if (kind === 'red' || kind === 'blue') {
      out.push({ x: u - 27, y: v - 20, r: 30, color: '#ffbd52' }, { x: u + 27, y: v - 20, r: 30, color: '#ffbd52' })
      out.push({ x: u - 54, y: v - 23, r: 40, color: '#ffc768', flicker: true }) // street lamp by the door
    } else if (kind === 'clocktower') out.push({ x: u, y: v - 78, r: 26, color: '#f2ead8' }) // the stopped clock face glows in the fog
    else if (kind === 'mill' || kind === 'cave' || kind === 'wreck' || kind === 'elder_tree' || kind === 'bay_hut' || HOUSES[kind]) continue // hut lights follow the fire, see bay.js; the others are in their map file
    else out.push({ x: u, y: v - 18, r: 34, color: '#ffb24b' })
  }
  return out
}

// particle kinds
const DUST = 0, LEAF = 1, SPARK = 2
const LEAF_COLORS = ['#7fb24a', '#a9cf5c', '#e0a43c', '#d8693b']
const DUST_COLOR = '#efe2bd', SPARK_COLOR = '#fff2a4'

export function createFx({ seed = 1, quality = null, maxParticles = 300, onQuality = null } = {}) {
  const random = rng(seed)
  let level = quality === 'low' || quality === 'high' ? quality : detectQuality()
  let auto = quality == null || quality === 'auto'

  // ---- Particle pool: a struct of arrays with fixed capacity, no garbage ----
  const N = Math.max(32, Math.min(600, maxParticles | 0))
  const px = new Float32Array(N), py = new Float32Array(N), vx = new Float32Array(N), vy = new Float32Array(N)
  const life = new Float32Array(N), span = new Float32Array(N), size = new Float32Array(N)
  const kind = new Uint8Array(N), tint = new Uint8Array(N)
  // The region each particle was born in (set by tag), so cameras on different regions draw only
  // their own.
  const zone = new Int32Array(N)
  let alive = 0 // live particles fill [0, alive); a dead one swaps with the last
  let mark = 0

  function spawn(k, x, y, sx, sy, ttl, sz, c = 0) {
    // Low quality uses half the capacity. When full, a random slot is overwritten.
    const cap = level === 'low' ? N >> 1 : N
    let i = alive
    if (alive >= cap) i = (random() * cap) | 0
    else alive++
    px[i] = x; py[i] = y; vx[i] = sx; vy[i] = sy
    life[i] = 0; span[i] = ttl; size[i] = sz; kind[i] = k; tint[i] = c; zone[i] = mark
  }
  function kill(i) {
    const j = --alive
    if (i === j) return
    px[i] = px[j]; py[i] = py[j]; vx[i] = vx[j]; vy[i] = vy[j]
    life[i] = life[j]; span[i] = span[j]; size[i] = size[j]; kind[i] = kind[j]; tint[i] = tint[j]; zone[i] = zone[j]
  }

  // Frame-time monitor: a moving average above 20 ms for about half a second lowers the quality; 5
  // s below 9 ms raises it again. Automatic mode only.
  let avg = 0, slow = 0, fast = 0
  function setQuality(q, fromAuto = false) {
    if (q !== 'low' && q !== 'high') return level
    if (!fromAuto) auto = false
    if (q === level) return level
    level = q
    if (level === 'low' && alive > N >> 1) alive = N >> 1
    onQuality?.(level)
    return level
  }

  const api = {
    get quality() { return level },
    get auto() { return auto },
    setQuality(q) {
      if (q === 'auto') { auto = true; return level }
      return setQuality(q)
    },
    // Report this frame's total cost in ms, game drawing included; returns the current quality.
    frame(ms) {
      if (!(ms >= 0) || ms > 250) return level // ignore the long frame after returning from the background
      avg = avg ? avg * 0.9 + ms * 0.1 : ms
      if (!auto) return level
      if (level === 'high') {
        slow = avg > 20 ? slow + 1 : 0
        if (slow > 30) { slow = 0; setQuality('low', true) }
      } else {
        fast = avg < 9 ? fast + 1 : 0
        if (fast > 300) { fast = 0; setQuality('high', true) }
      }
      return level
    },

    // Light of the hour over the finished picture, see lighting.js.
    lighting: createLighting(() => level === 'low'),

    // Footstep dust at (x, y).
    dust(x, y, { dir = 0, strength = 1 } = {}) {
      const n = level === 'low' ? 2 : 4
      for (let k = 0; k < n; k++) {
        const a = Math.PI + (random() - 0.5) * 1.6 + dir
        spawn(DUST, x + (random() - 0.5) * 6, y - 1, Math.cos(a) * 14 * strength, -6 - random() * 8, 0.35 + random() * 0.2, 1 + random() * 1.5)
      }
    },

    // A burst of n leaves, for shaken trees and tall grass.
    leaves(x, y, n = 6) {
      n = level === 'low' ? Math.min(3, n) : n
      for (let k = 0; k < n; k++)
        spawn(LEAF, x + (random() - 0.5) * 24, y - random() * 20, (random() - 0.5) * 18, 4 + random() * 10, 1.2 + random() * 0.8, 2, (random() * LEAF_COLORS.length) | 0)
    },
    // Ambient leaves, called every frame; rate per second, high quality only.
    ambientLeaves(view, dt, rate = 1.5) {
      if (level !== 'high' || random() > rate * Math.min(0.05, dt || 0)) return
      spawn(LEAF, view.x + random() * view.w, view.y - 4, 6 + random() * 8, 10 + random() * 8, 4 + random() * 2, 2, (random() * LEAF_COLORS.length) | 0)
    },
    // Sparks for hits and catches.
    sparks(x, y, n = 8) {
      n = level === 'low' ? n >> 1 : n
      for (let k = 0; k < n; k++) {
        const a = (k / n) * TAU
        spawn(SPARK, x, y, Math.cos(a) * 40, Math.sin(a) * 40 - 10, 0.45, 1)
      }
    },

    // Grass sway: horizontal offset of the tip at a world position in whole pixels. The wind moves
    // left to right.
    sway(t, x, y, strength = 1) {
      if (level === 'low') return 0
      return Math.round((Math.sin(t * 1.7 + x * 0.045 + y * 0.02) + Math.sin(t * 0.6 + x * 0.013) * 0.5) * strength)
    },
    // A tuft of three 1 px blades for nearby grass.
    grass(ctx, x, y, t, color = '#3f7a3c', strength = 1.5) {
      const off = api.sway(t, x, y, strength)
      ctx.fillStyle = color
      const bx0 = Math.round(x), by = Math.round(y)
      for (let k = -1; k <= 1; k++) {
        const bx = bx0 + k * 3, h = 7 - Math.abs(k) * 2
        ctx.fillRect(bx, by - h + 2, 1, h - 2) // the stem stays still
        ctx.fillRect(bx + off, by - h, 1, 2) // the tip follows the wind
      }
    },

    // Sprite bobbing: hops with a squash on landing while walking, light breathing while standing.
    // Returns { dx, dy, sx, sy } with dy in whole pixels (negative is up).
    bob(t, id, walking) {
      const p = phaseOf(id)
      if (walking) {
        const k = (t * 3.4 + p) % 1 // about 3.4 hops per second
        const hop = Math.sin(k * Math.PI)
        const land = k < 0.12 ? 1 - k / 0.12 : 0
        return { dx: 0, dy: -Math.round(hop * 2.5), sx: 1 + land * 0.1, sy: 1 - land * 0.1 }
      }
      const b = Math.sin((t * 1.6 + p) * TAU) // breathing
      return { dx: 0, dy: 0, sx: 1 - b * (level === 'low' ? 0 : 0.025), sy: 1 + b * (level === 'low' ? 0 : 0.035) }
    },

    // Advance particles: gravity, drag, lifetime. dt in seconds.
    update(dt) {
      dt = Math.min(0.05, Math.max(0, dt || 0))
      for (let i = alive - 1; i >= 0; i--) {
        life[i] += dt
        if (life[i] >= span[i]) { kill(i); continue }
        const k = kind[i]
        if (k === DUST) { vx[i] *= 1 - dt * 4; vy[i] *= 1 - dt * 3 }
        else if (k === LEAF) { vx[i] = Math.sin((life[i] + i) * 3) * 14 + vx[i] * 0.2; vy[i] = Math.min(vy[i] + 10 * dt, 18) }
        else if (k === SPARK) { vx[i] *= 1 - dt * 5; vy[i] = vy[i] * (1 - dt * 5) + 30 * dt }
        px[i] += vx[i] * dt
        py[i] += vy[i] * dt
      }
    },

    // Particles born from now on belong to region z (see only in draw).
    tag(z) { mark = z },
    // Draw particles, skipping those outside camera and batching by kind to save state changes.
    // only limits them to one region when there are several cameras.
    draw(ctx, camera, only) {
      if (!alive) return
      const x0 = camera ? camera.x - 8 : -1e9, y0 = camera ? camera.y - 8 : -1e9
      const x1 = camera ? camera.x + camera.w + 8 : 1e9, y1 = camera ? camera.y + camera.h + 8 : 1e9
      ctx.save()
      for (let k = 0; k <= SPARK; k++) {
        if (k === DUST) ctx.fillStyle = DUST_COLOR
        else if (k === SPARK) ctx.fillStyle = SPARK_COLOR
        for (let i = 0; i < alive; i++) {
          if (kind[i] !== k || (only != null && zone[i] !== only)) continue
          const x = px[i], y = py[i]
          if (x < x0 || x > x1 || y < y0 || y > y1) continue
          const f = life[i] / span[i]
          if (k === DUST) {
            // Dust grows, then fades in four alpha steps that keep pixel edges clean.
            ctx.globalAlpha = Math.ceil((1 - f) * 4) / 5
            const s = Math.round(size[i] + f * 3)
            ctx.fillRect(Math.round(x - s / 2), Math.round(y - s / 2), s, s)
          } else if (k === LEAF) {
            ctx.globalAlpha = f > 0.8 ? (1 - f) * 5 : 1
            ctx.fillStyle = LEAF_COLORS[tint[i]]
            // Leaves flip between 2x1 and 1x2.
            if (((life[i] * 6 + i) | 0) & 1) ctx.fillRect(Math.round(x), Math.round(y), 2, 1)
            else ctx.fillRect(Math.round(x), Math.round(y), 1, 2)
          } else {
            ctx.globalAlpha = 1 - f
            ctx.fillRect(Math.round(x) - 1, Math.round(y), 3, 1)
            ctx.fillRect(Math.round(x), Math.round(y) - 1, 1, 3)
          }
        }
      }
      ctx.restore()
    },

    // for debugging and checks
    stats() {
      return { particles: alive, capacity: level === 'low' ? N >> 1 : N, quality: level, auto, frameAvgMs: +avg.toFixed(2) }
    },
    clear() { alive = 0 },
  }
  return api
}
