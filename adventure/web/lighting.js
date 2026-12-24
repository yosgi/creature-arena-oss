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
import { moodAt, plain, lampAt, blank, moonlight } from './daylight.js'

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

// The film of light on the water, as one colour with alpha. The colour of the hour is laid over it later
// like over everything else, so it is worked out backwards: this film over water of a usual blue, times
// the colour of the land, gives the water the mood asks for. near: 0-1 in the path of the sun.
const USUAL = [56, 128, 168]
export function waterFilm(mood, near) {
  const s = mood.shine, b = mood.band, a = Math.min(1, s[3] + b[3] * near), n = a ? b[3] * near / a : 0, want = []
  let alpha = 0
  for (let i = 0; i < 3; i++) {
    const light = Math.min(255, mix(s[i], b[i], n) * a), base = USUAL[i]
    want[i] = clamp((255 - (255 - base * mood.water[i]) * (1 - light / 255)) / mood.land[i] / 255) * 255
    // The least alpha that can reach it leaves the most of the waves.
    alpha = Math.max(alpha, want[i] > base ? (want[i] - base) / (255 - base) : (base - want[i]) / base)
  }
  alpha = Math.min(.95, alpha * 1.04)
  if (alpha < .004) return 'rgba(0,0,0,0)'
  const [red, green, blue] = want.map((v, i) => Math.round(clamp((v - USUAL[i] * (1 - alpha)) / alpha / 255) * 255))
  return `rgba(${red},${green},${blue},${alpha.toFixed(3)})`
}

// ---- Painting ----
const NONE = []
const EDGE = 24   // world pixels painted around the view
export function createLighting(low = () => false) {
  const mood = blank()
  let part = null, p = null
  // Where, when and how large a map was last painted.
  const painted = () => ({ x: 0, y: 0, w: 0, h: 0, scale: 0, at: 0, age: 9, minutes: 0 })
  // Whether it no longer fits this view: too old, moved out of what it covers, or the view has grown.
  const stale = (q, view, scale, minutes, now) => ++q.age > (q.at === now ? 5 : 2) || q.scale !== scale || Math.abs(q.minutes - minutes) > 3 ||
    view.x < q.x || view.y < q.y || view.x + view.w > q.x + q.w || view.y + view.h > q.y + q.h
  function mark(q, view, scale, minutes, now, lw, lh) {
    // On the world's grid, so that nothing shimmers while the camera moves.
    q.x = Math.floor((view.x - EDGE) / scale) * scale; q.y = Math.floor((view.y - EDGE) / scale) * scale
    q.w = (lw - 1) * scale; q.h = (lh - 1) * scale
    q.scale = scale; q.minutes = minutes; q.at = now; q.age = 0
  }
  // One set of small maps for each camera. They are a little larger than the view and are painted
  // anew only every sixth frame, every third while the camera or a lantern moves, or when it leaves them: light
  // changes slowly, and on most devices these canvases cost more than the large pictures made from them.
  const cameras = new Map()
  function mapsFor(slot, w, h) {
    let k = cameras.get(slot)
    // Some room to spare, so that a slow zoom does not make new ones every frame.
    if (!k || k.w < w || k.h < h || k.w > w * 1.6) {
      w = Math.ceil(w * 1.1); h = Math.ceil(h * 1.1)
      const map = makeCanvas(w, h), shine = makeCanvas(w, h), wet = makeCanvas(w, h)
      cameras.set(slot, k = { w, h, map, m: map.getContext('2d'), shine, g: shine.getContext('2d'), wet, u: wet.getContext('2d'), land: painted(), water: painted(), of: null, shines: false })
    }
    if (!part || part.width < w || part.height < h) { part = makeCanvas(Math.max(w, part?.width || 0), Math.max(h, part?.height || 0)); p = part.getContext('2d') }
    return k
  }
  // The water in view as a shape in this colour (or gradient), in part.
  function shape(mask, ox, oy, w, h, scale, fill) {
    p.globalCompositeOperation = 'copy'
    p.drawImage(mask.image, -ox / scale, -oy / scale, mask.w / scale, mask.h / scale)
    p.globalCompositeOperation = 'source-in'
    p.fillStyle = fill
    p.fillRect(0, 0, w, h)
  }
  const seen = (view, L, r) => L.x + r > view.x - EDGE && L.x - r < view.x + view.w + EDGE && L.y + r > view.y - EDGE && L.y - r < view.y + view.h + EDGE

  const size = (view, scale) => [Math.ceil(view.w / scale) + 2 * EDGE / scale + 2, Math.ceil(view.h / scale) + 2 * EDGE / scale + 2]
  // How much each lamp shines now: draw(lamp, 0-1, whether it stays in its place).
  function each(draw, { fixed, lights, indoor, look, sky, minutes }) {
    for (const list of [fixed, lights]) for (const L of list) {
      let on = L.strength ?? 1
      if (list === fixed || L.post) on *= indoor || look?.roof ? 1 : Math.max(lampAt(L.x, L.y, minutes), sky ? sky.k : 0)
      if (on > .02) draw(L, on, list === fixed || L.post)
    }
  }
  // By day lamps hardly show; the darker the land, the more they do.
  const darkness = () => clamp((1 - (mood.land[0] * .3 + mood.land[1] * .5 + mood.land[2] * .2)) * 2.1)
  const usual = ({ own = false, minutes = 720, rain = 0, clear = 1, indoor = false, fixed = NONE, lights = NONE, t = 0, sky = null, look = null, layers = null, slot = 0 } = {}) =>
    ({ own, minutes, rain, clear, indoor, fixed, lights, t, sky, look, layers, slot })

  /* Light in two steps, both with the same options.
     lights: [{ x, y, r, color, flicker, strength, post, hand }]. fixed lights and those with post are
     lit and put out one by one (daylight.js); hand is a lantern somebody carries, which lights the
     ground without a glow of its own; glow is how much of one, for flames that are painted already
     and would be bleached by it. layers (world/light_layers.js): the water, the mirrored
     lamps and the reach of the moon in a region. slot: which camera. own: the room lights itself (R.room), so nothing at all is
     painted here.

     First the sky and the lamps on the water, before anything that swims, sails or crosses a bridge
     is drawn: only the water shines, never what is in front of it. */
  function water(ctx, view, options) {
    const o = usual(options), { minutes, look, layers, slot, t } = o, mask = layers?.water
    if (o.own || o.indoor || !mask || look?.lava) return
    moodAt(minutes, mood, o)
    if (plain(mood)) return
    const thrifty = low(), scale = thrifty ? 4 : 2, [lw, lh] = size(view, scale), k = mapsFor(slot, lw, lh), q = k.water
    const vw = view.w / scale, at = mood.morning ? .68 : .32
    if (stale(q, view, scale, minutes, view.x + view.y * 7) || q.mask !== mask) {
      mark(q, view, scale, minutes, view.x + view.y * 7, lw, lh)
      q.mask = mask
      const ex = (view.x - q.x) / scale, fill = p.createLinearGradient(ex, 0, ex + vw, 0)
      for (let i = 0; i <= 16; i++) fill.addColorStop(i / 16, waterFilm(mood, thrifty ? 0 : path(i / 16 - at)))
      shape(mask, q.x, q.y, lw, lh, scale, fill)
      k.u.globalCompositeOperation = 'copy'
      k.u.drawImage(part, 0, 0, lw, lh, 0, 0, lw, lh)
    }
    ctx.save()
    ctx.imageSmoothingEnabled = true
    ctx.drawImage(k.wet, (view.x - q.x) / scale, (view.y - q.y) / scale, vw, view.h / scale, view.x, view.y, view.w, view.h)
    if (!thrifty) {
      if (mood.shine[3] + mood.band[3] > .01) glitter(ctx, view, layers.glints, view.x + view.w * at, mood, t)
      const dark = darkness()
      if (dark > .03 && layers.mirror) {
        ctx.globalCompositeOperation = 'screen'
        each((L, on, still) => {
          const lie = still && layers.mirror(L)
          if (!lie || lie.x + MW < view.x || lie.x - MW > view.x + view.w || lie.y > view.y + view.h || lie.y + lie.h < view.y) return
          ctx.globalAlpha = Math.min(1, on * dark * lie.k)
          ctx.drawImage(mirror(L.color || '#ffb947'), Math.floor(t * 3.2 + L.x) % WAVES * MW, 0, MW, MH * lie.h / 96, lie.x - MW / 2, lie.y, MW, lie.h)
        }, o)
      }
    }
    ctx.restore()
  }

  /* Then, over the finished picture, the colour of the hour, the low sun and the lamps. */
  function paint(ctx, view, options) {
    const o = usual(options), { minutes, indoor, look, layers, slot, t } = o
    if (o.own) return
    moodAt(minutes, mood, o)
    if (plain(mood)) return
    const thrifty = low(), scale = thrifty ? 4 : 2, [lw, lh] = size(view, scale), k = mapsFor(slot, lw, lh), q = k.land
    const vw = view.w / scale, vh = view.h / scale, dark = darkness()
    // In rooms and caves the lamps are part of the picture and only breathe a little.
    const glow = indoor || look?.roof ? .16 * mood.night : dark * .9
    // Lamps that move (lanterns, riders, cars of the little train) count like a moving camera.
    let now = view.x + view.y * 7
    for (const L of o.lights) now += L.x * 3 + L.y * 5 + (L.strength ?? 1)
    if (stale(q, view, scale, minutes, now) || k.of !== o.fixed) {
      mark(q, view, scale, minutes, now, lw, lh)
      k.of = o.fixed
      const { x: ox, y: oy } = q, ex = (view.x - ox) / scale, ey = (view.y - oy) / scale, { m, g } = k
      m.globalAlpha = 1
      m.globalCompositeOperation = 'copy'
      m.fillStyle = rgb(mood.land)
      m.fillRect(0, 0, lw, lh)
      m.globalCompositeOperation = 'source-over'
      // Molten rock shines by itself and keeps its own colour.
      if (look?.lava && layers?.water) { shape(layers.water, ox, oy, lw, lh, scale, rgb(mood.water)); m.drawImage(part, 0, 0, lw, lh, 0, 0, lw, lh) }
      // Tops in the moonlight and deep shade under trees. Clouds take both away.
      const moon = layers?.moon, reach = moon ? moonlight(mood) * o.clear * (1 - o.rain) : 0
      if (reach > .02) { m.globalAlpha = reach; m.drawImage(moon.image, -ox / scale, -oy / scale, moon.w / scale, moon.h / scale) }
      each((L, on, still) => {
        let r = (L.r || 32) * 1.25
        if (L.flicker && !thrifty) r *= 1 + .03 * Math.sin(t * 9 + L.x * .7) + .02 * Math.sin(t * 15.7 + L.y)
        const lie = !thrifty && still && dark > .03 && layers?.mirror?.(L), color = L.color || '#ffb947'
        // Its image in the water stays warm in the blue of the night.
        if (lie && lie.x + MW > view.x - EDGE && lie.x - MW < view.x + view.w + EDGE && lie.y < view.y + view.h + EDGE && lie.y + lie.h > view.y - EDGE) {
          m.globalAlpha = Math.min(1, on * dark * lie.k * .8)
          m.drawImage(pool(color), (lie.x - ox - MW * .6) / scale, (lie.y - oy - lie.h * .2) / scale, MW * 1.2 / scale, lie.h * 1.2 / scale)
        }
        if (!seen(view, L, r)) return
        m.globalAlpha = Math.min(1, on * (L.hand ? .62 : .8) * (.35 + .65 * dark))
        // A little flat, since the light lies on the ground.
        m.drawImage(pool(color), (L.x - ox - r) / scale, (L.y - oy - r * .84) / scale, r * 2 / scale, r * 1.68 / scale)
      }, o)
      // Everything that shines goes into a second small map, black where nothing is added but moonlight.
      const [mr, mg, mb] = mood.moon
      g.globalAlpha = 1
      g.globalCompositeOperation = 'copy'
      g.fillStyle = `rgb(${mr | 0},${mg | 0},${mb | 0})`
      g.fillRect(0, 0, lw, lh)
      g.globalCompositeOperation = 'lighter'
      k.shines = mb >= 1
      if (mood.sun[3] > .004) {
        const [from, to] = mood.morning ? [ex + vw, ex + vw * .1] : [ex, ex + vw * .9], [red, green, blue, a] = mood.sun, c = `rgba(${red | 0},${green | 0},${blue | 0},`
        const fill = g.createLinearGradient(from, ey, to, ey + vh * .55)
        fill.addColorStop(0, c + a.toFixed(3) + ')'); fill.addColorStop(.45, c + (a * .42).toFixed(3) + ')'); fill.addColorStop(1, c + '0)')
        g.fillStyle = fill
        g.fillRect(0, 0, lw, lh)
        k.shines = true
      }
      if (glow > .02) each((L, on) => {
        if (L.hand) return
        const r = Math.min(46, (L.r || 32) * .8)
        if (!seen(view, L, r)) return
        g.globalAlpha = Math.min(1, on * glow * (L.glow ?? 1))
        g.drawImage(halo(L.color || '#ffb947'), (L.x - ox - r) / scale, (L.y - oy - r) / scale, r * 2 / scale, r * 2 / scale)
        k.shines = true
      }, o)
    }
    ctx.save()
    ctx.imageSmoothingEnabled = true
    // Only what is in view.
    const sx = (view.x - q.x) / scale, sy = (view.y - q.y) / scale
    ctx.globalCompositeOperation = 'multiply'
    ctx.drawImage(k.map, sx, sy, vw, vh, view.x, view.y, view.w, view.h)
    ctx.globalCompositeOperation = 'screen'
    if (k.shines) ctx.drawImage(k.shine, sx, sy, vw, vh, view.x, view.y, view.w, view.h)
    ctx.restore()
  }
  // Sparks on the waves in the path of the sun or the moon.
  function glitter(ctx, view, glints, middle, mood, t) {
    const strength = Math.min(1, mood.band[3] * 2.4), reach = view.w * (mood.night > .7 ? .2 : .26)
    if (!glints || strength < .05) return
    ctx.fillStyle = mood.night > .7 ? '#ffffff' : mood.morning ? '#ffe9e2' : '#ffe9b0'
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
  return Object.assign(paint, { water })
}
