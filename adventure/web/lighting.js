// Paints the light of the hour over the finished picture (numbers in daylight.js).
//
// A small light map holds the colour of the light at every place: the hour's colour, a colour of its
// own on water, and a soft warm pool around every lamp. The picture is multiplied by it once, so a
// lamp gives grass, sand and walls back their own colours, warmed, instead of painting over them.
// Light that is seen itself (glow of a lamp, the low sun, the sky on water) is gathered in a second
// small map and added with 'screen', so an hour never costs more than these two large pictures.
//
// All soft shapes are baked on first use and nothing is allocated per frame. What belongs to the sky
// (sun, its path on the water) is placed on the screen, so that it continues across the line of a
// split screen; everything else is placed in the world.
import { moodAt, plain, lampAt, blank } from './daylight.js'

const TAU = Math.PI * 2
const mix = (a, b, k) => a + (b - a) * k
const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const byte = v => Math.round(clamp(v) * 255)
const rgb = c => `rgb(${byte(c[0])},${byte(c[1])},${byte(c[2])})`
const hexOf = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16))
const pale = (c, k) => hexOf(c).map(v => Math.round(mix(v, 255, k))).join(',')

export function makeCanvas(w, h) {
  if (typeof OffscreenCanvas !== 'undefined') return new OffscreenCanvas(w, h)
  const c = document.createElement('canvas')
  c.width = w; c.height = h
  return c
}
const baked = new Map()
function bake(key, w, h, paint) {
  let s = baked.get(key)
  if (!s) {
    if (baked.size >= 96) baked.clear()
    s = makeCanvas(w, h)
    paint(s.getContext('2d'))
    baked.set(key, s)
  }
  return s
}

// ---- Soft shapes ----
const R = 48
// Falls off smoothly to nothing: many stops of (1 - q²)², without a visible ring or edge.
function round(g, r, color, strength, power = 2) {
  const q = g.createRadialGradient(r, r, 0, r, r, r)
  for (let i = 0; i <= 10; i++) q.addColorStop(i / 10, `rgba(${color},${(strength * (1 - (i / 10) ** 2) ** power).toFixed(3)})`)
  g.fillStyle = q
  g.fillRect(0, 0, r * 2, r * 2)
}
const pool = color => bake('pool' + color, R * 2, R * 2, g => round(g, R, pale(color, .42), 1))
// The lamp itself: a small bright heart in a wide faint glow.
const halo = color => bake('halo' + color, R * 2, R * 2, g => {
  round(g, R, pale(color, .1), .34, 3)
  g.translate(R * .68, R * .68); g.scale(.32, .32)
  round(g, R, pale(color, .55), .8, 2.4)
})
// A lamp mirrored in moving water: short lines below each other, wider and fainter with distance.
const MW = 28, MH = 72, WAVES = 4
const mirror = color => bake('mirror' + color, MW * WAVES, MH, g => {
  const c = pale(color, .25)
  for (let f = 0; f < WAVES; f++) for (let y = 0; y < MH; y += 2) {
    const k = y / MH, wave = Math.sin(y * .62 - f / WAVES * TAU), wide = 3 + 7 * Math.sin(Math.min(1, k * 1.5 + .1) * Math.PI) * (.55 + .45 * Math.sin(y * 1.9 + f * 1.7))
    const x = f * MW + MW / 2 + wave * (1 + k * 3.4), a = (1 - k) ** 1.4 * Math.min(1, y / 5)
    for (const [w, s] of [[wide * 1.7, .3], [wide, .5]]) { g.fillStyle = `rgba(${c},${(a * s).toFixed(3)})`; g.fillRect(x - w / 2, y, w, wave > .75 ? 1 : 2) }
  }
})
const BW = 128, BH = 64
const ray = color => bake('ray' + color, BW, BH, g => {
  const c = pale(color, .3)
  for (let x = 0; x < BW; x++) {
    const k = x / BW, half = 2.5 + k * (BH / 2 - 3), a = .62 * (1 - k) ** 1.5
    const q = g.createLinearGradient(0, BH / 2 - half, 0, BH / 2 + half)
    for (let i = 0; i <= 8; i++) { const d = i / 4 - 1; q.addColorStop(i / 8, `rgba(${c},${(a * (1 - d * d) ** 2).toFixed(3)})`) }
    g.fillStyle = q
    g.fillRect(x, BH / 2 - half, 1, half * 2)
  }
})
/* A small light that floats by itself, such as a firefly. */
export const gleam = (c, x, y, r, color) => c.drawImage(halo(color), x - r, y - r, r * 2, r * 2)
/* A beam of light from (x, y): soft at both sides and fading to nothing at its end. */
export function beam(c, x, y, angle, length, wide, strength, color = '#ffee95') {
  if (strength < .01) return
  c.save()
  c.globalCompositeOperation = 'screen'
  c.globalAlpha = Math.min(1, strength)
  c.imageSmoothingEnabled = true
  c.translate(x, y); c.rotate(angle)
  c.drawImage(ray(color), 0, -wide / 2, length, wide)
  c.restore()
}
/* The turning light of a lighthouse. It turns around the tower, so towards and away from the viewer
   it looks shorter, and it is brightest when it comes past. */
export function lighthouse(c, x, y, t, strength) {
  const a = t * .42, u = Math.cos(a), v = Math.sin(a) * .46, near = .72 + .28 * Math.sin(a)
  beam(c, x, y, Math.atan2(v, u), 90 + 230 * Math.hypot(u, v), 92, strength * near)
  c.save()
  c.globalCompositeOperation = 'screen'; c.globalAlpha = strength
  const r = 46 + 16 * Math.max(0, Math.sin(a)) ** 6
  c.drawImage(halo('#fff0a8'), x - r, y - r, r * 2, r * 2)
  c.restore()
}

// How bright the path of the sun is at this distance from its middle: a narrow core in a wide glow.
const path = d => .62 * Math.exp(-((d / .075) ** 2)) + .38 * Math.exp(-((d / .22) ** 2))

// ---- Painting ----
const EDGE = 24   // world pixels painted around the view
export function createLighting(low = () => false) {
  const mood = blank()
  let part = null, p = null
  // One pair of small maps for each camera. They are a little larger than the view and are painted
  // anew only every sixth frame, every third while the camera or a lantern moves, or when it leaves them: light
  // changes slowly, and on most devices these canvases cost more than the two large pictures.
  const cameras = new Map()
  function mapsFor(slot, w, h) {
    let k = cameras.get(slot)
    // Some room to spare, so that a slow zoom does not make new ones every frame.
    if (!k || k.w < w || k.h < h || k.w > w * 1.6) {
      w = Math.ceil(w * 1.1); h = Math.ceil(h * 1.1)
      const map = makeCanvas(w, h), shine = makeCanvas(w, h)
      cameras.set(slot, k = { w, h, map, m: map.getContext('2d'), shine, g: shine.getContext('2d'), x: 0, y: 0, at: 0, age: 9, of: null, minutes: 0, shines: false })
    }
    if (!part || part.width < w || part.height < h) { part = makeCanvas(Math.max(w, part?.width || 0), Math.max(h, part?.height || 0)); p = part.getContext('2d') }
    return k
  }
  // The water in view as a shape in this colour (or gradient), in part.
  function water(mask, ox, oy, w, h, scale, fill) {
    p.globalCompositeOperation = 'copy'
    p.drawImage(mask.image, -ox / scale, -oy / scale, mask.w / scale, mask.h / scale)
    p.globalCompositeOperation = 'source-in'
    p.fillStyle = fill
    p.fillRect(0, 0, w, h)
  }
  const seen = (view, L, r) => L.x + r > view.x - EDGE && L.x - r < view.x + view.w + EDGE && L.y + r > view.y - EDGE && L.y - r < view.y + view.h + EDGE

  /* lights: [{ x, y, r, color, flicker, strength, post, hand }]. fixed lights and those with post are
     lit and put out one by one (daylight.js); hand is a lantern somebody carries, which lights the
     ground without a glow of its own. layers (world/light_layers.js): the water and the mirrored
     lamps of a region. slot: which camera. own: the room lights itself
     (R.room), so nothing at all is painted here. */
  return function paint(ctx, view, { own = false, minutes = 720, rain = 0, clear = 1, indoor = false, fixed = [], lights = [], t = 0, sky = null, look = null, layers = null, slot = 0 } = {}) {
    if (own) return
    moodAt(minutes, mood, { sky, clear, rain, look, indoor })
    if (plain(mood)) return
    const thrifty = low(), scale = thrifty ? 4 : 2
    const lw = Math.ceil(view.w / scale) + 2 * EDGE / scale + 2, lh = Math.ceil(view.h / scale) + 2 * EDGE / scale + 2
    const k = mapsFor(slot, lw, lh), mask = layers?.water
    const vw = view.w / scale, vh = view.h / scale
    const at = mood.morning ? .68 : .32, mirrored = mask && mood.shine[3] + mood.band[3] > .01
    // By day lamps hardly show; the darker the land, the more they do.
    const dark = clamp((1 - (mood.land[0] * .3 + mood.land[1] * .5 + mood.land[2] * .2)) * 2.1)
    const each = draw => {
      for (const list of [fixed, lights]) for (const L of list) {
        let on = L.strength ?? 1
        if (list === fixed || L.post) on *= indoor || look?.roof ? 1 : Math.max(lampAt(L.x, L.y, minutes), sky ? sky.k : 0)
        if (on > .02) draw(L, on, list === fixed || L.post)
      }
    }
    // In rooms and caves the lamps are part of the picture and only breathe a little.
    const glow = indoor || look?.roof ? .16 * mood.night : dark * .9
    // Lanterns that walk along count like a moving camera, also at the edge of a map where it stands.
    let now = view.x + view.y * 7
    for (const L of lights) if (L.hand) now += L.x * 3 + L.y * 5
    const stale = ++k.age > (k.at === now ? 5 : 2) || k.of !== fixed || Math.abs(k.minutes - minutes) > 3 ||
      view.x < k.x || view.y < k.y || view.x + view.w > k.x + (lw - 1) * scale || view.y + view.h > k.y + (lh - 1) * scale
    if (stale) {
      // On the world's grid, so that nothing shimmers while the camera moves.
      const ox = k.x = Math.floor((view.x - EDGE) / scale) * scale, oy = k.y = Math.floor((view.y - EDGE) / scale) * scale
      const ex = (view.x - ox) / scale, ey = (view.y - oy) / scale, { m, g } = k
      k.age = 0; k.of = fixed; k.minutes = minutes; k.at = now
      m.globalAlpha = 1
      m.globalCompositeOperation = 'copy'
      m.fillStyle = rgb(mood.land)
      m.fillRect(0, 0, lw, lh)
      m.globalCompositeOperation = 'source-over'
      if (mask) { water(mask, ox, oy, lw, lh, scale, rgb(mood.water)); m.drawImage(part, 0, 0, lw, lh, 0, 0, lw, lh) }
      each((L, on) => {
        let r = (L.r || 32) * 1.25
        if (L.flicker && !thrifty) r *= 1 + .03 * Math.sin(t * 9 + L.x * .7) + .02 * Math.sin(t * 15.7 + L.y)
        if (!seen(view, L, r)) return
        m.globalAlpha = Math.min(1, on * (L.hand ? .62 : .8) * (.35 + .65 * dark))
        // A little flat, since the light lies on the ground.
        m.drawImage(pool(L.color || '#ffb947'), (L.x - ox - r) / scale, (L.y - oy - r * .84) / scale, r * 2 / scale, r * 1.68 / scale)
      })
      // Everything that shines goes into a second small map, black where nothing is added but moonlight.
      g.globalAlpha = 1
      g.globalCompositeOperation = 'copy'
      const [mr, mg, mb] = mood.moon
      g.fillStyle = `rgb(${mr | 0},${mg | 0},${mb | 0})`
      g.fillRect(0, 0, lw, lh)
      g.globalCompositeOperation = 'lighter'
      k.shines = mb >= 1
      if (mood.sun[3] > .004) {
        const [from, to] = mood.morning ? [ex + vw, ex + vw * .1] : [ex, ex + vw * .9], [red, green, blue, a] = mood.sun, c = `rgba(${red | 0},${green | 0},${blue | 0},`
        const q = g.createLinearGradient(from, ey, to, ey + vh * .55)
        q.addColorStop(0, c + a.toFixed(3) + ')'); q.addColorStop(.45, c + (a * .42).toFixed(3) + ')'); q.addColorStop(1, c + '0)')
        g.fillStyle = q
        g.fillRect(0, 0, lw, lh)
        k.shines = true
      }
      // Sky on the water, brightest in the path below the sun.
      if (mirrored) {
        const q = p.createLinearGradient(ex, 0, ex + vw, 0), s = mood.shine, b = mood.band
        for (let i = 0; i <= 16; i++) {
          const near = thrifty ? 0 : path(i / 16 - at), a = s[3] + b[3] * near, n = a ? b[3] * near / a : 0
          q.addColorStop(i / 16, `rgba(${mix(s[0], b[0], n) | 0},${mix(s[1], b[1], n) | 0},${mix(s[2], b[2], n) | 0},${Math.min(1, a).toFixed(3)})`)
        }
        water(mask, ox, oy, lw, lh, scale, q)
        g.drawImage(part, 0, 0, lw, lh, 0, 0, lw, lh)
        k.shines = true
      }
      if (glow > .02) each((L, on) => {
        if (L.hand) return
        const r = Math.min(46, (L.r || 32) * .8)
        if (!seen(view, L, r)) return
        g.globalAlpha = Math.min(1, on * glow)
        g.drawImage(halo(L.color || '#ffb947'), (L.x - ox - r) / scale, (L.y - oy - r) / scale, r * 2 / scale, r * 2 / scale)
        k.shines = true
      })
    }
    ctx.save()
    ctx.imageSmoothingEnabled = true
    // Only what is in view.
    const sx = (view.x - k.x) / scale, sy = (view.y - k.y) / scale
    ctx.globalCompositeOperation = 'multiply'
    ctx.drawImage(k.map, sx, sy, vw, vh, view.x, view.y, view.w, view.h)
    ctx.globalCompositeOperation = 'screen'
    if (k.shines) ctx.drawImage(k.shine, sx, sy, vw, vh, view.x, view.y, view.w, view.h)
    if (!thrifty && layers) {
      if (mirrored) glitter(ctx, view, layers.glints, view.x + view.w * at, mood, t)
      if (glow > .02 && layers.mirror) each((L, on, still) => {
        const lie = still && layers.mirror(L)
        if (!lie || lie.x + MW < view.x || lie.x - MW > view.x + view.w || lie.y > view.y + view.h || lie.y + lie.h < view.y) return
        ctx.globalAlpha = Math.min(1, on * dark * lie.k)
        ctx.drawImage(mirror(L.color || '#ffb947'), Math.floor(t * 3.2 + L.x) % WAVES * MW, 0, MW, MH * lie.h / 96, lie.x - MW / 2, lie.y, MW, lie.h)
      })
    }
    ctx.restore()
  }
  // Sparks on the waves in the path of the sun or the moon.
  function glitter(ctx, view, glints, middle, mood, t) {
    const strength = Math.min(1, mood.band[3] * 2.4), reach = view.w * (mood.night > .7 ? .2 : .26)
    if (!glints || strength < .05) return
    ctx.fillStyle = mood.night > .7 ? '#dde3ea' : mood.morning ? '#ffe9e2' : '#ffe9b0'
    ctx.globalAlpha = strength * .85
    ctx.beginPath()
    for (let i = 0; i < glints.length; i += 3) {
      const x = glints[i], y = glints[i + 1], d = Math.abs(x - middle) / reach
      if (d > 1 || y < view.y || y > view.y + view.h) continue
      const k = Math.sin(t * 1.7 + glints[i + 2]) + .35 - d * 1.5
      if (k > .1) { const w = 2 + Math.round(k * 6); ctx.rect(Math.round(x) - (w >> 1), Math.round(y), w, 1) }
    }
    ctx.fill()
  }
}
