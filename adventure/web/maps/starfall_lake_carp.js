// Easter egg 5 of Starfall Lake: a partner of the trainers jumps from the water, higher each time, and the
// little ones jump over a Gyarados (server/stories/lake_carp.py, which gives all times). It is their
// usual picture, moved on an arc, with its shadow on the water and a splash.
const T = 24, px = v => v * T + 12
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const HIGH = [0, 24, 46, 74, 74] // how high each jump goes: the planks, the rail, over everything
const BOARDS = 24 * T // the south edge of the planks
const LITTLE = 'wild_magikarp'
const LITTLE_WAY = [[34, 2], [-34, 2]] // over the back, from one side to the other
const mix = (a, b, k) => a + (b - a) * k

export const forms = trip => (trip?.lakeFolk ? ['magikarp'] : [])

// Where the jumper is after so many seconds: { x, y, up, under: under water, turn, k } (null at the end).
export function jumper(leap, age) {
  const [into, out, land, up, there] = leap.times, [at, south, north] = leap.way.map(p => p.map(px))
  const over = leap.n >= 3, end = over ? north : [south[0] + 34, south[1]]
  if (age < into) { const k = clamp(age / into); return { x: at[0], y: mix(at[1], south[1], k), up: Math.sin(k * Math.PI) * 16, k, turn: 0, face: 0 } }
  if (age < out) return { x: south[0] - Math.sin((age - into) / (out - into) * Math.PI) * 30, y: south[1], up: 0, under: true, k: 0 }
  if (age < land) {
    const k = (age - out) / (land - out)
    return { x: over ? south[0] : mix(south[0], end[0], k), y: mix(south[1], end[1], k), up: Math.sin(k * Math.PI) * HIGH[leap.n], k, turn: over ? 0 : mix(-.7, .7, k), face: over ? 4 : 6 }
  }
  if (age < up) { const k = (age - land) / (up - land); return { x: mix(end[0], at[0], k), y: end[1], up: 0, under: true, k } }
  const k = clamp((age - up) / (there - up))
  return { x: at[0], y: mix(end[1], at[1], k), up: Math.sin(k * Math.PI) * 18, k, turn: 0, face: over ? 0 : 4 }
}

export function splash(art, c, x, y, s, big) {
  if (s < 0 || s > 1.1) return
  c.save(); c.globalAlpha = 1 - s / 1.1; c.strokeStyle = '#e9f7ff'; c.lineWidth = 1.5
  for (const k of [1, .6]) { c.beginPath(); c.ellipse(x, y, (8 + s * 34 * big) * k, (3 + s * 14 * big) * k, 0, 0, 7); c.stroke() }
  for (let n = 0; n < 9; n++) { const a = (n / 8 - .5) * 2.4; art.oval(x + Math.sin(a) * s * 34 * big, y - Math.cos(a) * 34 * big * s + 46 * s * s, 1.8, 2.2, n % 2 ? '#ffffff' : '#a9dcf2') }
  c.restore()
}
const sizeOf = (art, id, most) => { const b = art.imgs[id + 'Idle']?.bounds; return b ? Math.min(1.2, most / Math.max(b.width, b.height)) : 1 }
// The creature in the air, turned round its middle.
function flies(art, c, id, x, y, up, face, turn, scale, shiny, phase) {
  c.save(); c.translate(x, y - up - 9); c.rotate(turn || 0)
  art.sprite(id, 0, 9, face, 'Walk', scale, phase, shiny, true)
  c.restore()
}
const shadow = (art, c, x, y, up) => { c.save(); c.globalAlpha = .32 - Math.min(.16, up / 600); art.oval(x, y, 11 - up / 22, 4 - up / 60, '#16233f'); c.restore() }

function carp(E, leap, age) {
  const { art, c, objects } = E, [into, out, land, up] = leap.times, o = jumper(leap, age), id = 'wild_' + leap.form
  const [, south, north] = leap.way.map(p => p.map(px)), end = leap.n >= 3 ? north : [south[0] + 34, south[1]]
  objects.push([-2, () => {
    if (o.under) { c.save(); c.globalAlpha = .4; art.oval(o.x, o.y, 12, 5, '#c4512f'); art.oval(o.x, o.y - 1, 8, 3, '#e88a4a'); c.restore() }
  }])
  // Over the planks it is in front of everything that stands there.
  const over = leap.n >= 3 && age >= out && age < land
  objects.push([over ? BOARDS + 60 : o.y + 6, () => {
    if (!o.under) { shadow(art, c, o.x, o.y, o.up); flies(art, c, id, o.x, o.y, o.up, o.face, o.turn, sizeOf(art, id, 34), leap.shiny, age * 3) }
    splash(art, c, ...south, age - into, .5)
    splash(art, c, ...south, age - out, .6 + leap.n * .13)
    splash(art, c, ...end, age - land, .8 + leap.n * .2)
    splash(art, c, ...end, age - up, .5)
  }])
  // What the third jump leaves behind: drops rain on whoever stands on the planks.
  if (over) objects.push([BOARDS + 61, () => {
    for (let n = 0; n < 12; n++) {
      const q = clamp((o.k - .3 - n * .03) / .45)
      if (q > 0 && q < 1) art.oval(south[0] - 52 + n * 9.5, BOARDS - 90 + q * 74 - n % 3 * 7, 1.7, 2.6, n % 2 ? '#ffffff' : '#a9dcf2')
    }
  }])
}

function river(E, leap, age) {
  const { art, c, objects } = E, [into, rises, there] = leap.times, [at, rest] = leap.way.map(p => p.map(px)), id = 'wild_' + leap.form
  const back = age > rises, k = back ? 1 - clamp((age - rises) / (there - rises)) : clamp(age / into)
  const x = mix(at[0], rest[0], k), y = mix(at[1], rest[1], k), up = k < 1 ? Math.sin(k * Math.PI) * 14 : 0, low = k < 1 ? 0 : clamp((age - into) / .5) * 9
  objects.push([y, () => {
    c.save()
    // It lies low: what is under the water line is not to be seen.
    if (k === 1) { c.beginPath(); c.rect(x - 70, y - 120, 140, 122); c.clip() }
    // On the planks it is as large as behind its trainer; in the water it unrolls.
    art.sprite(id, x, y - up + low, k < 1 ? (back ? 4 : 0) : 2, k < 1 ? 'Walk' : 'Idle', sizeOf(art, id, mix(38, 56, k)), undefined, leap.shiny)
    c.restore()
    if (k === 1) { c.save(); c.strokeStyle = '#e2f5ff'; c.lineWidth = 1.3; const q = age * .5 % 1; c.globalAlpha = .6 * (1 - q); c.beginPath(); c.ellipse(x, y + 1, 26 + q * 16, 6 + q * 6, 0, 0, 7); c.stroke(); c.restore() }
    splash(art, c, ...rest, age - into, 1)
    splash(art, c, ...rest, age - rises, .8)
  }])
  // The little ones, one after another.
  leap.little.forEach((from, n) => {
    const q = (age - from) / leap.air, [a, b] = LITTLE_WAY
    objects.push([y + 8, () => {
      const u = rest[0] + mix(a[0], b[0], clamp(q)), v = rest[1] + 5
      if (q > -.8 && q < 0) { c.save(); c.globalAlpha = .4 * (q + .8) / .8; art.oval(rest[0] + a[0], v, 7, 3, '#c4512f'); c.restore() }
      if (q >= 0 && q < 1) { const high = Math.sin(q * Math.PI) * 50; shadow(art, c, u, v, high); flies(art, c, LITTLE, u, v, high, 2, mix(.6, -.6, q), sizeOf(art, LITTLE, 21), false, age * 3) }
      splash(art, c, rest[0] + a[0], v, age - from, .4)
      splash(art, c, rest[0] + b[0], v, age - from - leap.air, .5)
    }])
  })
}

export function draw(E, now) {
  const leap = E.trip.lakeFolk.leap
  if (!leap) return
  const age = now - leap.at
  leap.little ? river(E, leap, age) : carp(E, leap, age)
}

// What is to be heard: [what, since when, sound, pitch, cell].
export function cues(leap) {
  const at = leap.at, way = leap.way
  if (leap.little) return [['into', at + leap.times[0], 'splash', -6, way[1]],
    ...leap.little.flatMap((from, n) => [['up' + n, at + from, 'jump', 5 + n, way[1]], ['in' + n, at + from + leap.air, 'splash', 4 + n, way[1]]])]
  const [into, out, land] = leap.times
  return [['into', at + into, 'splash', 2, way[1]], ['out', at + out, 'jump', 1, way[1]], ['land', at + land, 'splash', -3, way[leap.n >= 3 ? 2 : 1]]]
}


// The journal pictures: over the boardwalk, and the little ones over the back of a Gyarados.
function lakeside(r, w, h, boards) {
  for (let y = 0; y < h; y += 2) r(0, y, w, 2, y < 26 ? '#cfeae0' : y < 60 ? '#7cc3cc' : '#5fb0bd')
  for (let k = 0; k < 16; k++) r(k * 37 % w, 30 + k * 23 % (h - 34), 9 + k % 4 * 3, 1, '#a8dfe2')
  for (let x = 0; x < w; x += 3) r(x, 22 - Math.sin(x * .07) * 3, 3, 5 + Math.sin(x * .07) * 3, '#7fae78')
  if (!boards) return
  r(0, 62, w, 14, '#a9825a'); r(0, 62, w, 2, '#c9a274'); r(0, 75, w, 2, '#6b4c34')
  for (let x = 0; x < w; x += 12) r(x, 62, 1, 14, '#7d5c3f')
  for (let x = 6; x < w; x += 30) r(x, 77, 4, 9, '#5a4030')
}
const high = ({ art, c }, w, h) => {
  lakeside(art.rect, w, h, true)
  splash(art, c, 46, 90, .35, .7); splash(art, c, 116, 52, .3, .5)
}
const back = ({ art, c }, w, h) => {
  lakeside(art.rect, w, h, false)
  const id = LITTLE
  if (!art.imgs[id + 'Idle']?.bounds) { art.loadWild?.(['magikarp'], ['Idle']).catch(() => {}); return false }
  splash(art, c, 34, 84, .35, .5); splash(art, c, 126, 84, .35, .5)
  for (const [x, y, turn] of [[44, 52, .5], [80, 34, 0], [116, 52, -.5]]) flies(art, c, id, x, y, 0, 2, turn, sizeOf(art, id, 19), false, 0)
}
export const eggPictures = { 'leaping_carp.small': high, 'leaping_carp.big': back }
