// Fixed palette: a ramp of six steps per material, 0 darkest to 5 lightest. Steps shift in hue as
// usual in pixel art: shadows towards cold (about 225 degrees) and slightly more saturated,
// highlights towards warm (about 55 degrees) and slightly less. Pure functions, tested in node by
// test_terrain_art.py. land, water, rock, boulder and crystal in a region's look (regions.py) set
// the base colours, so regions keep their own character.

export const STEPS = 6

export function parseHex(hex) {
  const h = hex.replace('#', '')
  return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16))
}
export function toHex([r, g, b]) {
  return '#' + [r, g, b].map(v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('')
}
export function rgbToHsl([r, g, b]) {
  r /= 255; g /= 255; b /= 255
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2
  if (max === min) return [0, 0, l]
  const d = max - min, s = l > .5 ? d / (2 - max - min) : d / (max + min)
  let h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4
  return [h * 60, s, l]
}
export function hslToRgb([h, s, l]) {
  h = ((h % 360) + 360) % 360 / 360
  if (s === 0) return [l * 255, l * 255, l * 255].map(Math.round)
  const q = l < .5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
  const f = t => {
    t = (t + 1) % 1
    return t < 1 / 6 ? p + (q - p) * 6 * t : t < .5 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
  }
  return [f(h + 1 / 3), f(h), f(h - 1 / 3)].map(v => Math.round(v * 255))
}
// Perceived luminance (Rec. 709); tests use it to check that ramps rise steadily.
export function luma([r, g, b]) { return .2126 * r + .7152 * g + .0722 * b }

// Turn a hue towards target the short way, by at most amount degrees, without overshooting.
export function hueToward(h, target, amount) {
  let d = ((target - h + 540) % 360) - 180
  return h + Math.sign(d) * Math.min(Math.abs(d), amount)
}

export const COOL = 228, WARM = 52
// Build a ramp with base at step at. Each darker step loses dark in lightness and shifts shift
// degrees to cold; each lighter step gains light and shifts to warm.
export function ramp(hex, { at = 3, dark = .085, light = .07, shift = 9, sat = .06, n = STEPS } = {}) {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  const out = []
  for (let i = 0; i < n; i++) {
    const k = i - at
    let hh = h, ss = s, ll = l
    if (k < 0) {
      hh = hueToward(h, COOL, shift * -k)
      // Shadows of warm colours pass through red on their way to cold; more saturation would look
      // garish, so add none.
      const warm = h < 70 || h > 300
      ss = Math.min(1, s + sat * -k * (s > .08 ? 1 : .3) * (warm ? 0 : 1))
      ll = l - dark * -k
    } else if (k > 0) {
      hh = hueToward(h, WARM, shift * k)
      ss = Math.max(0, s - sat * .6 * k)
      ll = l + light * k
    }
    out.push(hslToRgb([hh, ss, Math.max(.04, Math.min(.97, ll))]))
  }
  return out
}

// Mix two colours; a gets 1-k.
export function mix(a, b, k) {
  const A = parseHex(a), B = parseHex(b)
  return toHex(A.map((v, i) => v + (B[i] - v) * k))
}
// Adjust in HSL: add dh to hue, scale saturation by ks, add dl to lightness.
export function adjust(hex, dh = 0, ks = 1, dl = 0) {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  return toHex(hslToRgb([h + dh, Math.max(0, Math.min(1, s * ks)), Math.max(0, Math.min(1, l + dl))]))
}

// Base colours of materials shared by all regions, slightly mixed with the region's own.
export const BASE = {
  dirt: '#d6ae76', cobble: '#c3bdb1', sand: '#e6cd92', snow: '#e4eef1', lava: '#ee6a24', crust: '#4b3434',
  wood: '#a86c40', foliage: '#3b7a3c', pine: '#2f5f55', maple: '#d2672f', bark: '#6b4634',
  roofRed: '#c4553c', roofBlue: '#4d6f9c', roofGreen: '#4f8a5a', mud: '#8a7050',
}
// Accents for flowers, fruit and shells: used directly, without a ramp.
export const ACCENTS = ['#fffbe8', '#ff8a6b', '#f8cd47', '#cca1ee', '#9fd6ff', '#ffd2e4']

const sandy = hex => {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  return h > 22 && h < 58 && l > .58 && s > .3
}

// All ramps and material choices of a region. look comes from regions.zone_look.
export function zonePalette(look = {}) {
  const land = look.land || '#9cc76e'
  const water = look.water || '#3c99a6'
  const rock = look.rock || '#806857'
  const boulder = look.boulder || '#8e7356'
  const lava = !!look.lava
  // Ground: snow, sand, gravel or grass. Only sandy ground in coastal or rocky regions counts as
  // sand; yellowish ground in towns and meadows is dry grass.
  const ground = look.frost ? 'snow' : sandy(land) && (look.soil || look.coast) ? 'sand' : look.soil ? 'soil' : 'grass'
  const town = ['tide', 'station', 'lane', 'canals', 'belfry'].includes(look.decor)
  const p = {
    ground,
    // Cobbles in towns, dirt paths elsewhere.
    path: ground === 'sand' ? 'packed' : town ? 'cobble' : 'dirt',
    // Coasts without lava get two tiles of beach, lake shores one.
    beach: !lava && ground !== 'sand' && ground !== 'snow' && (look.coast ? 2 : look.pond === 'lily' ? 1 : 0),
    lava,
    ramps: {},
  }
  const r = p.ramps
  r.ground = ground === 'snow' ? ramp(mix(BASE.snow, land, .25), { at: 4, dark: .07, light: .035, shift: 6 })
    // Greyish grass (such as Maple Bridge) gets a little more saturation, or it would look washed
    // out.
    : ramp(rgbToHsl(parseHex(land))[1] < .35 && ground === 'grass' ? adjust(land, 0, 1.18) : land, { at: 3, light: .058 })
  // Lush and dry grass: lush for tall grass, dry where paths wear it down. Lush is only slightly
  // darker than the ground. In snow it is withered grass under snow, still close to white.
  r.lush = ground === 'snow' ? ramp(mix(BASE.snow, '#a9bfb6', .3), { at: 4, dark: .085, light: .03, shift: 6 })
    : ramp(adjust(r.ground ? toHex(r.ground[3]) : land, 2, 1, -.02), { at: 3, light: .055 })
  r.dry = ramp(mix(land, '#d8c17a', .35), { at: 3 })
  r.forest = ramp(adjust(land, 4, 1.05, -.13), { at: 3, shift: 11 })
  // Base colours and ramp parameters of the three path types; the one used is then corrected for
  // contrast below.
  const pathSpec = {
    dirt: [ground === 'snow' ? mix(BASE.dirt, BASE.snow, .42) : look.dirt || mix(BASE.dirt, land, .12), { at: 3, dark: .075, sat: look.dirt ? 0 : .04 }],
    // Path on sand: packed, darker and less yellow than the sand.
    packed: [adjust(land, -2, .9, -.045), { at: 3, light: .05, dark: .06, shift: 6 }],
    cobble: [mix(BASE.cobble, land, .06), { at: 3, dark: .11, light: .055, shift: 8, sat: .03 }],
  }
  for (const k in pathSpec) r[k] = ramp(...pathSpec[k])
  // Paths are the main guide to exits and must stand out from the ground: the middle steps keep an
  // RGB distance of 36 to 90 and at least nine tenths of the reference path (#e6be79). If too
  // close, move the whole ramp in lightness away from the ground, reversing when the end of the
  // range is reached.
  {
    const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2])
    const g = r.ground[3], target = Math.max(36, Math.min(90, .9 * dist(parseHex('#e6be79'), parseHex(land))))
    const [base, opts] = pathSpec[p.path]
    let flipped = false, dir = luma(r[p.path][3]) >= luma(g) && p.path !== 'packed' ? 1 : -1
    for (let n = 1; n <= 30 && dist(r[p.path][3], g) < target; n++) {
      const next = ramp(adjust(base, 0, 1, dir * .01 * n), opts)
      if (dist(next[3], g) <= dist(r[p.path][3], g) && n > 3 && !flipped) { dir = -dir; n = 0; flipped = true; continue }
      r[p.path] = next
    }
  }
  r.sand = ramp(ground === 'sand' ? land : mix(BASE.sand, land, .12), { at: 3, light: .05, dark: .07, sat: .02, shift: 7 })
  r.mud = ramp(mix(BASE.mud, land, .3), { at: 3 })
  r.shore = p.beach || ground === 'sand' ? r.sand : lava ? ramp(BASE.crust, { at: 3, light: .09 }) : r.mud
  // Wet sand: darker and cooler than dry sand, never orange.
  r.wet = ramp(adjust(mix(toHex(r.sand[3]), '#8a7a5c', .42), 0, .92, 0), { at: 3, light: .05, dark: .07, shift: 5 })
  r.shallow = lava ? ramp(BASE.lava, { at: 3, light: .09, shift: 14 }) : ramp(adjust(water, 0, 1, .05), { at: 3, light: .08, shift: 6 })
  r.deep = lava ? ramp(adjust(water, -4, 1.05, -.04), { at: 3, shift: 10 }) : ramp(adjust(water, 6, 1.06, -.065), { at: 3, shift: 6 })
  r.cliff = ramp(rock, { at: 3, light: .08 })
  r.boulder = ramp(boulder, { at: 3, light: .08 })
  r.snow = ramp(BASE.snow, { at: 4, dark: .07, light: .035, shift: 6 })
  r.lava = ramp(BASE.lava, { at: 3, light: .09, shift: 14 })
  r.wood = ramp(BASE.wood, { at: 3 })
  r.bark = ramp(mix(BASE.bark, rock, .15), { at: 3, light: .08 })
  // Foliage: base at step 2, highlights towards yellow-green, shadows towards teal.
  r.foliage = ramp(mix(BASE.foliage, land, .1), { at: 2, dark: .085, light: .09, shift: 15, sat: .05 })
  r.pine = ramp(mix(BASE.pine, land, .12), { at: 2, dark: .065, light: .075, shift: 12 })
  r.maple = ramp(BASE.maple, { at: 2, dark: .085, light: .075, shift: 10 })
  r.crystal = ramp(look.crystal || '#bacad7', { at: 3, light: .08, shift: 6 })
  r.roofRed = ramp(BASE.roofRed, { at: 3 })
  r.roofBlue = ramp(BASE.roofBlue, { at: 3 })
  r.roofGreen = ramp(BASE.roofGreen, { at: 3 })
  // Minimap colour of a material (its middle step).
  p.swatch = k => toHex(r[k][3])
  return p
}
