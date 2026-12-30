// The light of a day as numbers: how the hour colours land and water, how strong the low sun is and
// which lamps burn. Pure functions without the DOM or a clock of their own, so equal minutes give an
// equal picture for both cameras and in tests. lighting.js paints with it.
//
// A day has four moods: dawn (cool and rosy), day (untouched colours), evening (golden, then rose)
// and night (moon blue). Between the keys below everything is interpolated, so nothing jumps.

const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x))
const mix = (a, b, k) => a + (b - a) * k

// The old two numbers for "how much dusk" and "how much night". Stories, weather and sleeping
// creatures follow them.
export function skyAt(minutes) {
  const hour = (minutes ?? 720) / 60
  const twilight = Math.max(0, 1 - Math.min(Math.abs(hour - 6), Math.abs(hour - 18)) / 2)
  const night = clamp((Math.abs(hour - 12) - 5) / 2)
  return { twilight, night }
}

// land and water: the picture is multiplied by this colour. shine and band: sky colour added on
// water, all over and in the path of the sun. sun: glow from the side of the low sun. shade: strength
// of the long shadows. Strengths are the fourth number. moon: blue haze added to everything, since
// yellow sand and brown roads multiplied by blue would be grey.
export const NIGHT = { land: [.48, .585, .885], water: [.325, .405, .535], shine: [160, 180, 208, .08], band: [212, 222, 236, .155], sun: [90, 110, 200, 0], shade: 0, moon: [6, 11, 34] }
const SNOW_NIGHT = [.715, .72, .715]
const LAVA_NIGHT = [.66, .43, .6]
const DARK = [0, 0, 0]
const DAY = { land: [1, 1, 1], water: [1, 1, 1], shine: [255, 220, 170, 0], band: [255, 236, 190, 0], sun: [255, 214, 140, 0], shade: 0 }
export const ROSE = { land: [.95, .7, .73], water: [.78, .52, .7], shine: [255, 106, 128, .36], band: [255, 158, 104, .5], sun: [255, 120, 112, .24], shade: .3 }
const KEYS = [
  [0, NIGHT], [4.7, NIGHT],
  [5.5, { land: [.66, .68, .93], water: [.6, .66, .92], shine: [226, 160, 200, .26], band: [255, 196, 206, .22], sun: [255, 168, 196, .1], shade: .06 }],
  [6.3, { land: [.94, .85, .95], water: [.84, .78, .94], shine: [255, 182, 200, .34], band: [255, 226, 214, .34], sun: [255, 184, 196, .24], shade: .24 }],
  [7.3, { land: [1, .97, .95], water: [.97, .95, .98], shine: [255, 214, 196, .12], band: [255, 238, 214, .16], sun: [255, 224, 176, .16], shade: .2 }],
  [8.6, DAY], [15.2, DAY],
  [16.1, { land: [1, .93, .78], water: [.98, .87, .8], shine: [255, 176, 110, .2], band: [255, 206, 110, .44], sun: [255, 198, 96, .26], shade: .26 }],
  // Gold deepens to orange and stays for a while: an hour of the game is only a minute.
  [16.9, { land: [1, .87, .68], water: [.9, .76, .76], shine: [255, 136, 98, .24], band: [255, 182, 70, .56], sun: [255, 166, 80, .3], shade: .32 }],
  [17.8, { land: [1, .81, .65], water: [.86, .69, .74], shine: [255, 124, 100, .27], band: [255, 174, 66, .58], sun: [255, 150, 78, .31], shade: .34 }],
  [18.2, ROSE],
  [18.75, { land: [.9, .67, .75], water: [.72, .5, .71], shine: [240, 108, 140, .35], band: [255, 160, 118, .42], sun: [244, 116, 124, .19], shade: .2 }],
  [19.25, { land: [.66, .58, .86], water: [.54, .44, .72], shine: [206, 112, 172, .3], band: [255, 170, 160, .22], sun: [214, 110, 160, .08], shade: .06 }],
  [20, NIGHT], [24, NIGHT],
]
const FIELDS = ['land', 'water', 'shine', 'band', 'sun']
export const blank = () => ({ land: [1, 1, 1], water: [1, 1, 1], shine: [0, 0, 0, 0], band: [0, 0, 0, 0], sun: [0, 0, 0, 0], shade: 0, moon: [0, 0, 0], morning: false, night: 0 })
function blend(out, a, b, k) {
  for (const f of FIELDS) for (let i = 0; i < out[f].length; i++) out[f][i] = mix(a[f][i], b[f][i], k)
  for (let i = 0; i < 3; i++) out.moon[i] = mix((a.moon || DARK)[i], (b.moon || DARK)[i], k)
  out.shade = mix(a.shade, b.shade, k)
  return out
}

// Rooms and caves have no sky: they only get a little darker at night, caves more than rooms.
const ROOM = [.77, .765, .815], CAVE = [.48, .48, .59], CAVE_DUSK = [.99, .9, .86]
function inside(minutes, out, indoor) {
  const { twilight, night } = skyAt(minutes)
  blend(out, DAY, DAY, 0)
  for (let i = 0; i < 3; i++) out.water[i] = out.land[i] = indoor ? mix(1, ROOM[i], night) : mix(1, CAVE_DUSK[i], twilight) * mix(1, CAVE[i], night)
  out.night = night; out.morning = false
  return out
}
const forced = [blank(), blank()]
/* The mood at this minute, written into out (nothing is allocated per frame).
   sky: a story's own evening, { k, twilight, night }: k how much of it, 0 none.
   clear: 1 clear sky, 0 overcast (no gold, no long shadows, only a dimmer light); rain 0-1.
   look: the region's look; lava, snow and fog keep their character, and caves (roof) are like rooms. */
export function moodAt(minutes, out = blank(), { sky = null, clear = 1, rain = 0, look = null, indoor = false } = {}) {
  const hour = clamp((minutes ?? 720) / 60, 0, 24)
  if (indoor || look?.roof) return inside(minutes, out, indoor)
  let n = 1
  while (KEYS[n][0] < hour) n++
  const [from, a] = KEYS[n - 1], [to, b] = KEYS[n]
  blend(out, a, b, (hour - from) / (to - from))
  out.morning = hour < 12
  out.night = skyAt(minutes).night
  if (sky?.k > 0) {
    blend(forced[0], DAY, ROSE, sky.twilight)
    blend(forced[1], forced[0], NIGHT, sky.night)
    // The two share no arrays, so out may be both source and target.
    blend(out, out, forced[1], sky.k)
    out.night = mix(out.night, sky.night, sky.k)
    if (sky.k > .5 && sky.twilight > 0) out.morning = false // its low sun stands in the west, whatever the hour
  }
  // Clouds, fog and rain take the colour out of the low sun but leave the time of day.
  const fair = clamp(clear) * (look?.fog ? .55 : 1)
  if (fair < 1) for (const f of ['land', 'water']) {
    const q = out[f], grey = q[0] * .3 + q[1] * .45 + q[2] * .25, k = (1 - fair) * .55 * (1 - out.night)
    q[0] = mix(q[0], grey * .97, k); q[1] = mix(q[1], grey, k); q[2] = mix(q[2], Math.min(1, grey * 1.05), k)
  }
  out.sun[3] *= fair; out.shade *= fair
  if (look?.veil) {
    // Under fog the low sun never gets through: the gold turns to a damp grey violet.
    const k = clamp((out.land[0] - out.land[2]) * 4.5) * .94
    for (const f of ['land', 'water']) for (let i = 0; i < 3; i++) out[f][i] = mix(out[f][i], [.745, .755, .87][i] * (f === 'land' ? 1 : .94), k)
    for (const f of ['sun', 'shine', 'band']) { for (let i = 0; i < 3; i++) out[f][i] = mix(out[f][i], [186, 168, 206][i], k); out[f][3] *= 1 - .55 * k }
  }
  out.shine[3] *= .35 + .65 * fair; out.band[3] *= fair
  if (rain > 0) for (const f of ['land', 'water']) { out[f][0] *= 1 - .11 * rain; out[f][1] *= 1 - .08 * rain; out[f][2] *= 1 - .05 * rain }
  if (look?.lava) {
    // Molten rock shines by itself, and by night its red lies on the land. A map with its own `night` in its look
    // (server/world/looks.py) has moonlight on the land instead, once the red of the evening has gone.
    const k = out.night, land = look.night || LAVA_NIGHT, share = look.night ? moonlight(out) : k
    for (let i = 0; i < 3; i++) out.land[i] = mix(out.land[i], land[i], share)
    for (let i = 0; i < 3; i++) out.water[i] = mix(1, [1, .86, .8][i], k)
    out.shine[3] = out.band[3] = 0
    if (!look.night) out.moon.fill(0)
  } else if (look?.particles === 'snow') {
    // Snow throws the moonlight back: a pale blue grey, about #a9b7ce, and never as dark as grass.
    // A map with its own snow may set `night` in its look (server/world/looks.py).
    for (let i = 0; i < 3; i++) out.land[i] = mix(out.land[i], (look.night || SNOW_NIGHT)[i], out.night)
  }
  return out
}
// How much moon there is: 0 by day, in caves and beside lava (unless its look has a `night`), 1 at night.
export const moonlight = m => clamp(m.moon[2] / NIGHT.moon[2])
/* Nothing to paint: plain daylight. */
export const plain = m => m.shade < .004 && m.shine[3] < .004 && m.sun[3] < .004 && m.land[0] + m.land[1] + m.land[2] > 2.99

/* The colour laid over the small map at this minute: a light touch of the hour, null by day. Caves
   only get darker at night. The weather does not matter here. */
const hour = blank()
export function mapLight(minutes, look = null) {
  const { land } = moodAt(minutes, hour, { look }), [r, g, b] = land.map(v => Math.round(255 * (1 - (1 - v) * .62)))
  return r + g + b > 760 ? null : `rgb(${r},${g},${b})`
}

// ---- Lamps and windows ----
// Everybody lights the lamp when they notice the dusk: each has its own minute between 17:00 and
// 18:36 and goes out between 5:18 and 6:42. The place decides, so it is the same every day.
const LIT = 7   // minutes until a lamp burns fully
export const lampTimes = (x, y) => {
  const a = Math.sin(Math.round(x) * 12.9898 + Math.round(y) * 78.233) * 43758.5453, b = a * 1.618
  return [17 * 60 + (a - Math.floor(a)) * 96, 5.3 * 60 + (b - Math.floor(b)) * 84]
}
export function lampAt(x, y, minutes) {
  const at = minutes ?? 720
  // Most of the day needs no hash.
  if (at >= 1123 || at <= 318) return 1
  if (at <= 1020 && at >= 409) return 0
  const [on, off] = lampTimes(x, y)
  return at > 720 ? clamp((at - on) / LIT) : clamp(1 - (at - off) / LIT)
}
