// The ground of Tide Town, painted cell by cell from the drawing in server/world/maps/tide_town.py
// (sent along as the variant of one decal). Letters: c harbour cobbles, d earth, q quay slabs,
// t headland terrace, p boardwalk, s sand, S stairs, W retaining wall, K cliff, v channel,
// h steep turf, V waterfall, B bridge, + deck on piles, ~ sea. Everything else keeps the ground of terrain.js, but paving frays
// into it: soft materials are looked up at a wobbling position, so no cell border shows.
import { noise, baseTile, VARIANTS } from '../terrain.js'
import { zonePalette, parseHex, ACCENTS } from '../palette.js'
import { hash3, bayer, K } from './pix.js'

const T = 24, PAVED = 'cdqtps'
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
// i is the islet: sand here, water on the server's drawing, which seas.py carves later.
const at = (map, x, y) => { const k = map[y]?.[x] ?? 'T'; return k === 'i' ? 's' : k }

const STONES = ['#b9ae9e', '#a9a49c', '#c6b699', '#9ba09f', '#b3a08c', '#c9c1b1'].map(h => K(h))
const SLABS = ['#bdb3a2', '#b2ada3', '#c5baa3', '#a9a8a2'].map(h => K(h)), TERRACE = ['#cdbb98', '#c2b296', '#d6c6a4', '#b9ad97'].map(h => K(h))
const STEPS = K('#d9cfbc'), SETTS = ['#d9c29c', '#cdb08a', '#e0cba8', '#c7a488', '#d3b993'].map(h => K(h))
const FOAM = [222, 244, 240]
const JOINT = K('#857b70'), MOSS = K('#7f9a58'), EARTH = K('#cdab78', { dark: .055, light: .045, shift: 5 }), SAND = K('#eed9a6', { dark: .045, light: .035, shift: 5 }), WET = K('#d3bd8f', { dark: .04, light: .03, shift: 3 }), PLANK = K('#b98a5a'), ROCK = K('#9a8f84'), SPRING = K('#4fb3c4'), WALL = ['#a79c8c', '#988f86', '#b5a58d', '#8b8a86'].map(h => K(h))

// Stones laid in courses: [ramp index, light step or -1 for the joint].
// One object serves every call: read it before the next one.
const stone = { x: 0, y: 0, len: 0, tone: 0, id: 0, n: 0, row: 0 }
const joint = (k, row, w, seed) => k * w + (k % 2 ? Math.floor((hash3(k, row, seed + 1) - .5) * w * .5) : 0)
function courses(X, Y, h, w, seed) {
  const row = Math.floor(Y / h), y = Y - row * h, shift = Math.floor(hash3(row, 1, seed) * w)
  let u = X + shift + 4096, n = Math.floor(u / w)
  // Every second joint moves, so that stones differ in length.
  let a = joint(n, row, w, seed), b = joint(n + 1, row, w, seed)
  if (u < a) { n--; b = a; a = joint(n, row, w, seed) } else if (u >= b) { n++; a = b; b = joint(n + 1, row, w, seed) }
  stone.x = u - a; stone.y = y; stone.len = b - a; stone.tone = hash3(n, row, seed + 2); stone.id = hash3(n, row, seed + 3); stone.n = n; stone.row = row
  return stone
}
function cobble(X, Y) {
  const s = courses(X + Math.round(Math.sin(Y / 31) * 2), Y + Math.round(Math.sin(X / 37) * 2.4), 7, 10, 11), R = STONES[Math.floor(s.id * STONES.length)]
  const corner = (s.x < 1 || s.x >= s.len - 2) && (s.y < 1 || s.y >= 5)
  if (s.y >= 6 || s.x >= s.len - 1 || corner) return noise(21, X / 17, Y / 17) > .66 && hash3(X, Y, 3) < .6 ? MOSS[2] : JOINT[hash3(X >> 1, Y, 4) < .3 ? 1 : 2]
  let v = s.tone < .22 ? 2 : s.tone > .8 ? 4 : 3
  if (s.y === 0 || s.x === 0) v++
  else if (s.y === 5 || s.x === s.len - 2) v--
  if (hash3(X, Y, 6) < .05) v--
  return R[clamp(v, 1, 5)]
}
function slab(X, Y, set, h, w, seed, grass) {
  const s = courses(X, Y, h, w, seed), R = set[Math.floor(s.id * set.length)]
  if (s.y >= h - 1 || s.x >= s.len - 1) return grass && noise(seed, X / 13, Y / 13) > .5 ? MOSS[hash3(X, Y, 2) < .4 ? 3 : 2] : JOINT[1]
  let v = s.tone < .25 ? 2 : 3
  if (s.y === 0 || s.x === 0) v++
  if (s.y === h - 2) v--
  // Chips and a thin crack here and there.
  if (s.tone > .86 && Math.abs(s.x - s.len / 2 - (s.y - h / 2) * .5) < .6) v = 1
  if (hash3(X, Y, 8) < .045) v += hash3(X, Y, 9) < .5 ? -1 : 1
  return R[clamp(v, 1, 5)]
}
function earth(X, Y) {
  const k = noise(31, X / 23, Y / 15) * .7 + noise(32, X / 6, Y / 5) * .3, b = bayer(X & 1023, Y & 1023) * .06
  let v = k > .63 + b ? 4 : k < .3 + b ? 2 : 3
  if (hash3(X >> 1, Y >> 1, 33) < .022) v = 5
  else if (hash3(X >> 1, (Y - 1) >> 1, 33) < .022) v = 1
  return EARTH[v]
}
function sand(X, Y, wet) {
  const wave = Math.sin(Y * .5 + Math.sin(X * .05) * 2.2 + noise(41, X / 23, Y / 17) * 6), k = noise(42, X / 31, Y / 23)
  let v = wave > .86 && k > .45 ? 4 : wave < -.93 && k > .5 ? 2 : 3
  if (hash3(X, Y, 43) < .012) v = 5
  else if (hash3(X, Y, 44) < .014) v = 1
  if (wet < .78) return WET[wet < .6 ? 1 : wet < .7 ? 2 : clamp(v, 2, 4)]
  return SAND[v]
}
// The same grass as terrain.js paints for this map, pixel for pixel, so that it can grow into the paving.
const SEED = 9, GREEN = zonePalette({ land: '#9cc76e', coast: true, decor: 'tide' }).ramps.ground, LAWN = [], BLOOM = ACCENTS.map(parseHex)
const tone = (x, y) => noise(SEED + 301, x / 52, y / 52) * .7 + noise(SEED + 302, x / 13, y / 13) * .3
function grass(X, Y) {
  const cx = Math.floor(X / T), cy = Math.floor(Y / T), v = Math.floor(hash3(cx, cy, SEED + 3) * VARIANTS)
  const tile = LAWN[v] ||= baseTile('grass', v, SEED, { tufts: true, flowers: true, bloom: v >= 2 }), k = tile[(Y - cy * T) * T + X - cx * T]
  if (k >= 16) return BLOOM[k - 16]
  const s = (tone(X, Y) - .5) * 2.4, e = (bayer(X & 1023, Y & 1023) - .5) * .16, c = GREEN[k], d = s > .56 + e ? GREEN[Math.min(5, k + 1)] : s < -.44 + e ? GREEN[Math.max(0, k - 1)] : c
  return c.map((q, n) => (q + d[n]) >> 1)
}
// A deck of long planks with nails and joints. Laid on sand, so its ends are ragged, and its front
// edge shows the beam below.
function boards(X, Y, cx, cy, map) {
  const k = Math.floor(Y / 6), y = Y - k * 6, long = Math.floor(hash3(k, 7, 51) * 5), x = X - cx * T, down = (cy + 1) * T - Y
  if (at(map, cx - 1, cy) !== 'p' && x < long || at(map, cx + 1, cy) !== 'p' && x > 23 - long) return null
  if (at(map, cx, cy + 1) !== 'p' && down < 5) return down === 4 ? PLANK[0] : down === 1 ? null : PLANK[X % 24 < 3 ? 0 : 1]
  const joint = (X + Math.floor(hash3(k, 9, 54) * 40)) % 41, n = Math.floor((X + Math.floor(hash3(k, 9, 54) * 40)) / 41), tone = hash3(n, k, 52)
  if (y === 5 || joint === 0) return PLANK[y === 5 ? 1 : 0]
  if (y === 2 && (joint === 3 || joint === 38)) return PLANK[1]
  let v = tone < .3 ? 2 : tone > .75 ? 4 : 3
  if (y === 0) v++
  if (hash3(X >> 3, k * 3 + (y >> 1), 53) < .16) v--
  return PLANK[clamp(v, 1, 5)]
}
function stairs(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T, step = y % 6
  const left = at(map, cx - 1, cy) !== 'S' && x < 4, right = at(map, cx + 1, cy) !== 'S' && x > 19
  if (left || right) {   // cheek walls
    const e = left ? x : 23 - x
    return WALL[0][e === 3 ? 1 : e === 0 ? 2 : y % 8 === 7 ? 2 : left ? 5 : 4]
  }
  const s = courses(X, Math.floor(Y / 6) * 9, 9, 15, 61)
  if (step >= 4) return SLABS[0][step === 5 ? 0 : 1]
  if (s.x === 0) return STEPS[2]
  const worn = Math.abs(x - 12) < 7 && hash3(X >> 1, Y, 5) < .3
  return STEPS[step === 0 || worn ? 5 : 4]
}
// A retaining wall: coping on top, squared stone below, ivy hanging over the edge.
function wall(X, Y, cx, cy, map) {
  const y = Y - cy * T, below = at(map, cx, cy + 1)
  if (below === 'W') {   // the wall turns: only its coping is seen from above
    const x = X - cx * T, from = at(map, cx - 1, cy) === 'W' ? 0 : 6
    if (x < from || x > 17 && at(map, cx + 1, cy) !== 'W') return grass(X, Y)
    if (x >= from && x <= 17) return SLABS[1][Y % 13 === 0 ? 1 : x === from ? 5 : x === 17 ? 1 : 4]
  }
  const ivy = noise(71, X / 15, 3), hang = ivy > .56 ? (ivy - .56) * 60 + hash3(X >> 1, 4, 7) * 5 : 0
  if (y < 6 + hang && hang && y > 1 && hash3(X >> 1, Y >> 1, 72) < .82) return MOSS[hash3(X >> 1, Y >> 1, 73) < .3 ? 5 : hash3(X >> 1, Y >> 1, 74) < .5 ? 3 : 2]
  if (y < 6) {
    const s = courses(X, 0, 9, 17, 75)
    return SLABS[Math.floor(s.id * 4)][s.x === 0 ? 1 : y === 0 ? 5 : y === 5 ? 2 : 4]
  }
  if (y === 6) return JOINT[0]
  const s = courses(X, Y - 7, 6, 12, 76), R = WALL[Math.floor(s.id * 4)]
  const wet = '~vq'.includes(below) && below !== 'q' && y > 17
  if (s.y === 5 || s.x === s.len - 1) return JOINT[1]
  let v = (s.y === 0 ? 4 : s.y === 4 ? 2 : 3) - (y > 19 ? 1 : 0) - (y < 9 ? 1 : 0)
  if (wet) return hash3(X >> 1, Y >> 1, 77) < .4 ? MOSS[1] : R[Math.max(0, v - 1)]
  return R[clamp(v, 1, 5)]
}
// Rock of the headland. The southern rows are a face of broken strata that stands in the water.
const wetAt = (map, x, y) => '~v'.includes(at(map, x, y))
function cliff(X, Y, cx, cy, map, own) {
  let drop = 99
  const cut = Math.round((noise(81, X / 9, 5) - .5) * 9)
  for (let k = 1; k <= 2 && drop === 99; k++) if (wetAt(map, cx, cy + k) || at(map, cx, cy + k) === 's') drop = (cy + k) * T - Y
  const low = x => '~vs'.includes(at(map, x, cy))
  const wob = noise(82, X / 6, Y / 6), side = low(cx + 1) ? (cx + 1) * T - X : 99, west = low(cx - 1) ? X - cx * T : 99
  if (Y - cy * T < 6 && at(map, cx, cy - 1) === 'c') return Y - cy * T === 5 ? JOINT[0] : slab(X, Y, SLABS, 6, 17, 135)
  if (drop < 30 + cut) {
    const seam = Math.sin((Y + noise(83, X / 21, 1) * 16) * .62), col = noise(84, X / 5, Y / 14)
    let v = 2.4 + seam * .8 + (col - .5) * 3.2 - (drop < 5 ? 1.4 : 0) + (drop > 26 + cut ? 1.6 : 0) - (side < 7 ? 1 : 0) + (west < 5 ? .8 : 0)
    if (drop < 8 && hash3(X >> 1, Y >> 1, 85) < .35) return MOSS[1]
    return ROCK[clamp(Math.round(v), 0, 5)]
  }
  // Turf on top with a rim of bare rock.
  const south = drop < 99 ? drop - 30 - cut : 99, rim = Math.min(side - 4, west - 2, south) + (wob - .5) * 9
  if (rim > 9 && material(X, Y, map, own) === 't') return slab(X, Y, TERRACE, 14, 22, 131, true)
  if (rim > 9) return noise(86, X / 9, Y / 7) > .74 ? ROCK[hash3(X >> 1, Y >> 1, 87) < .3 ? 3 : 4] : grass(X, Y)
  if (rim > 7) return MOSS[1]
  // The sides fall off in ledges: light on the edge above, dark towards the water.
  const facet = noise(89, (X + Y * .5) / 9, (Y - X * .3) / 7), fall = Math.min(side, west), ledge = Math.round(fall + (wob - .5) * 5) % 5 === 0
  return ROCK[clamp(Math.round((side < west ? 3 : 3.8) + (facet > .6 ? 1 : facet < .38 ? -1.1 : 0) - (fall < 4 ? 2 : fall < 8 ? .9 : 0) + (rim > 4 ? 1 : 0) - (ledge ? 1.2 : 0)), 0, 5)]
}
const dim = (c, k) => c.map(v => Math.round(v * k))
// Steep turf between the street and the terrace, in the shade of the wall above, with ledges of rock
// and a kerb of rough stone where it ends.
function slope(X, Y, cx, cy, map) {
  let up = 0, low = 99
  while (at(map, cx, cy - up - 1) === 'h') up++
  for (let k = 1; k <= 3 && low === 99; k++) if (at(map, cx, cy + k) !== 'h') low = (cy + k) * T - Y
  const y = Y - (cy - up) * T, out = Math.min(at(map, cx - 1, cy) === 'K' ? X - cx * T : 99, at(map, cx + 1, cy) === 'K' ? (cx + 1) * T - X : 99) + noise(155, X / 6, Y / 6) * 9 - 5
  const k = 1 - (.34 - Math.min(1, y / 40) * .2) * clamp(out / 17, 0, 1), bend = noise(151, X / 19, 2) * 9
  if ('tS'.includes(at(map, cx, Math.floor((Y + low) / T))) && low <= 10) {
    const s = courses(X, 0, 9, 11, 152)
    return low > 7 ? SLABS[1][s.x === 0 ? 2 : 5] : WALL[Math.floor(s.id * 4)][s.x === 0 || low === 7 ? 0 : low > 4 ? 3 : low > 2 ? 2 : 1]
  }
  const ledge = (y + bend) % 17, bare = noise(153, X / 14, Math.floor((y + bend) / 17) * 5) > .42
  if (bare && ledge < 5) return ROCK[ledge < 1 ? 5 : ledge < 2 ? 4 : hash3(X >> 1, Y >> 1, 154) < .4 ? 1 : 2]
  return dim(grass(X, Y), bare && ledge < 8 ? k * .82 : k)
}
// The foot of the rock where only its corner touches this cell.
const CORNERS = [[-1, -1], [1, -1], [-1, 1], [1, 1]]
const corner = (x, y, map, cx, cy) => {
  if (x > 6 && x < 17 || y > 6 && y < 17) return null
  for (const [i, j] of CORNERS) if (Math.hypot(i < 0 ? x : 23 - x, j < 0 ? y : 23 - y) < 7 && 'KW'.includes(at(map, cx + i, cy + j))) return ROCK[1]
  return null
}
// Dressed stone in the water where a quay or a wall meets it, and a strip of dark rock at the cliff.
function brink(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T
  const lip = (k, dist, from) => {
    if (!'qWK'.includes(k) || dist >= 4 + (k === 'K' ? noise(91, (X + Y) / 5, 2) * 3 : 0)) return null
    if (k === 'K') return ROCK[dist > 3 ? 0 : hash3(X >> 1, Y >> 1, 92) < .4 ? 1 : 2]
    return WALL[1][dist === 3 ? 0 : (from ? Y : X) % 9 === 0 ? 1 : from && dist < 2 ? 3 : 2]
  }
  return lip(at(map, cx, cy - 1), y, 0) || lip(at(map, cx - 1, cy), x, 1) || lip(at(map, cx + 1, cy), 23 - x, 1) || corner(x, y, map, cx, cy)
}
// Wet sand reaches a little into the sea, which rounds every corner of the beach.
function beach(X, Y, map) {
  const u = X / T - .5, v = Y / T - .5, i = Math.floor(u), j = Math.floor(v), fx = u - i, fy = v - j
  const s = (a, b) => '~+'.includes(at(map, a, b)) ? 0 : 1
  return (s(i, j) * (1 - fx) + s(i + 1, j) * fx) * (1 - fy) + (s(i, j + 1) * (1 - fx) + s(i + 1, j + 1) * fx) * fy + (noise(47, X / 9, Y / 9) - .5) * .12
}
function shore(X, Y, cx, cy, map) {
  let sandy = false
  for (let j = -1; j <= 1; j++) for (let i = -1; i <= 1; i++) if (at(map, cx + i, cy + j) === 's') sandy = true
  if (!sandy) return null
  const near = beach(X, Y, map)
  return near > .33 ? WET[1] : near > .3 ? WET[0] : near > .26 && bayer(X & 1023, Y & 1023) < .7 ? FOAM : null
}
// A deck on piles: long planks, a kerb all round. What stands in the water below is painted by under().
const DECK = K('#bd8d5c'), PILE = K('#8a6242')
const decked = k => k === '+' || k === 'g'
function deck(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T, open = (i, j) => !decked(at(map, cx + i, cy + j)) && at(map, cx + i, cy + j) !== 'q'
  const rim = Math.min(open(-1, 0) ? x : 99, open(1, 0) ? 23 - x : 99, open(0, 1) ? 23 - y : 99, open(0, -1) ? y : 99)
  if (rim < 4) return DECK[rim === 0 ? 5 : rim === 3 ? 0 : (open(-1, 0) && x < 4 || open(1, 0) && x > 19 ? Y : X) % 31 === 0 ? 1 : 4]
  const k = Math.floor(Y / 6), row = Y - k * 6, shift = Math.floor(hash3(k, 7, 51) * 47), n = Math.floor((X + shift) / 47), u = X + shift - n * 47, tone = hash3(n, k, 57)
  if (row === 5) return DECK[0]
  if (u === 0) return DECK[1]
  if (row === 2 && (u === 3 || u === 44)) return DECK[0]
  let v = tone < .22 ? 2 : tone > .78 ? 4 : 3
  if (row === 0) v++
  if (hash3(X >> 3, k * 3 + (row >> 1), 53) < .13) v--
  return DECK[clamp(v, 1, 5)]
}
// Below a deck: its front beam, the piles and the dark water between them. Sets `shade` where the sea shows.
let shade = 1
function under(X, Y, cx, cy, map) {
  const x = X - cx * T, y = Y - cy * T, k = (i, j) => at(map, cx + i, cy + j)
  if (decked(k(0, -1))) {
    if (y < 8) return y === 0 ? DECK[5] : y < 3 ? DECK[3] : y === 3 ? DECK[0] : PILE[X % 23 === 0 ? 0 : y === 7 ? 0 : hash3(X >> 3, Y, 58) < .3 ? 1 : 2]
    const p = (X + 6) % 36, foot = 21 + (hash3(Math.floor((X + 6) / 36), 2, 59) * 2 | 0)
    if (p < 7 && y < foot) return y > foot - 3 ? MOSS[p < 2 ? 2 : 1] : PILE[y < 11 ? 0 : p === 0 ? 4 : p < 3 ? 3 : p < 5 ? 2 : 0]
    if (p >= 6 && p < 10 && y >= foot - 3 && y < foot) return FOAM
    if (p < 9 && y === foot) return FOAM
    shade = y < 15 ? .52 : y < 20 + noise(60, X / 6, 1) * 4 ? .7 : 1
  }
  if (decked(k(-1, 0)) && x < 7) shade = Math.min(shade, .72)
  // Rock and quay throw their shade on the water too, to the right and below.
  const edge = noise(61, X / 7, Y / 7) * 6
  const lean = Math.round((noise(62, Y / 7, 1) - .5) * 14), above = at(map, Math.floor((X + lean) / T), cy - 1)
  if (above === 'K') shade = Math.min(shade, y < 7 + edge ? .62 : y < 13 + edge ? .8 : 1)
  if (k(-1, 0) === 'K') shade = Math.min(shade, x < 5 + edge ? .66 : x < 10 + edge ? .82 : 1)
  if (k(1, 0) === 'K' && x > 20 - edge / 2) shade = Math.min(shade, .82)
  if ('qW'.includes(k(0, -1)) && y < 9) shade = Math.min(shade, .74)
  return null
}
// The spring and its channel: clear shallow water between curbstones. V falls over a wall.
function stream(X, Y, cx, cy, map, own) {
  const x = X - cx * T, y = Y - cy * T, dry = (i, j) => !'vVB~'.includes(at(map, cx + i, cy + j))
  const d = Math.min(dry(-1, 0) ? x : 99, dry(1, 0) ? 23 - x : 99, dry(0, -1) ? y : 99, dry(0, 1) ? 23 - y : 99), along = x < 6 || x > 17 ? Y : X
  if (own === 'V' && y > 5) {
    if (d < 4) return wall(X, Y, cx, cy, map)
    return SPRING[y < 8 ? 5 : hash3(X >> 1, Y >> 4, 93) < .45 ? 5 : hash3(X, Y >> 3, 94) < .5 ? 4 : 3]
  }
  if (d < 5) { const cut = (along + (d < 5 && x > 12 ? 5 : 0)) % 10; return WALL[(along / 10 | 0) % 2 ? 2 : 0][d === 4 ? 1 : cut === 0 ? 1 : d === 0 ? 2 : cut === 1 ? 5 : 4] }
  if (d < 7) return SPRING[1]
  const pebble = hash3(X >> 1, Y >> 1, 95)
  return SPRING[pebble < .06 ? 2 : pebble > .95 ? 4 : noise(96, X / 7, Y / 5) > .66 ? 4 : 3]
}
// The footbridges over the channel: boards with a stone kerb where the stream goes under.
function bridge(X, Y, cx, cy, map) {
  const y = Y - cy * T, x = X - cx * T, top = at(map, cx, cy - 1) !== 'B', low = at(map, cx, cy + 1) !== 'B'
  if (top && y < 4) return WALL[2][y === 0 ? 5 : y === 3 ? 1 : 4]
  if (low && y > 18) return y > 22 ? JOINT[0] : WALL[2][y === 19 ? 5 : y === 22 ? 1 : 3]
  const k = x % 6, tone3 = hash3(Math.floor(x / 6), 3, 97)
  if (k === 5) return PLANK[0]
  return PLANK[clamp((tone3 < .4 ? 3 : 4) + (k === 0 ? 1 : 0) - (hash3(X >> 1, Y >> 3, 98) < .2 ? 1 : 0) - (top && y < 6 ? 1 : 0), 1, 5)]
}
// What lies at a point: every material reaches half a cell past its last cell, rounded and frayed.
// Walls, water and stairs count as whatever is beside them.
// What is true for the whole cell is looked up once: nothing but its own material around it, and how much
// sand lies near.
const cell = { alone: false, plain: false, sand: 0, square: false }
function look(map, cx, cy, own) {
  cell.alone = PAVED.includes(own)
  cell.sand = 0
  cell.plain = '.,~'.includes(own)   // open grass and open sea keep the terrain of terrain.js
  for (let j = -2; j <= 2; j++) for (let i = -2; i <= 2; i++) {
    const k = at(map, cx + i, cy + j)
    if (k === 's') cell.sand++
    if (Math.abs(i) < 2 && Math.abs(j) < 2 && !'.,~TR'.includes(k)) cell.plain = false
    if (Math.abs(i) < 2 && Math.abs(j) < 2 && k !== own && ('.,TR'.includes(k) || PAVED.includes(k) || k === 'K')) cell.alone = false
  }
}
const kinds = ['', '', '', ''], weight = [0, 0, 0, 0]
function material(X, Y, map, own) {
  if (cell.alone) return own
  const u = X / T - .5, v = Y / T - .5, i = Math.floor(u), j = Math.floor(v)
  for (let n = 0; n < 4; n++) {
    const k = at(map, i + (n & 1), j + (n >> 1))
    kinds[n] = PAVED.includes(k) ? k : '.,TR'.includes(k) || k === 'K' && 'tK'.includes(own) ? '.' : own
  }
  if (kinds[0] === kinds[1] && kinds[0] === kinds[2] && kinds[0] === kinds[3]) return kinds[0]
  const fx = (u - i) * (u - i) * (3 - 2 * (u - i)), fy = (v - j) * (v - j) * (3 - 2 * (v - j))
  weight[0] = (1 - fx) * (1 - fy); weight[1] = fx * (1 - fy); weight[2] = (1 - fx) * fy; weight[3] = fx * fy
  // The noise shifts each share by a quarter at most, so three quarters always win.
  for (let n = 0; n < 4; n++) { let w = 0; for (let m = 0; m < 4; m++) if (kinds[m] === kinds[n]) w += weight[m]; if (w > .751) return kinds[n] }
  let best = own, most = -1
  for (let n = 0; n < 4; n++) {
    const k = kinds[n], first = kinds.indexOf(k)
    if (first < n) continue
    let w = (noise(100 + k.charCodeAt(0), X / 7, Y / 7) - .5) * .5
    for (let m = n; m < 4; m++) if (kinds[m] === k) w += weight[m]
    if (w > most) { most = w; best = k }
  }
  return best
}
function pixel(X, Y, cx, cy, map, own) {
  // On the headland the cells interlock: rock, turf and paving meet in a ragged line, not on the grid.
  if (own === 'K' || own === 't') {
    const c = Math.floor((X + (noise(91, Y / 8, cx >> 2) - .5) * 20 + (noise(92, X / 5, Y / 5) - .5) * 6) / T), k = at(map, c, cy)
    if (k === 'K' || k === 't') { cx = c; own = k }
  }
  if (own === 'S') return stairs(X, Y, cx, cy, map)
  if (own === 'W') return wall(X, Y, cx, cy, map)
  if (own === 'K') return cliff(X, Y, cx, cy, map, own)
  if (own === 'h') return slope(X, Y, cx, cy, map)
  if (decked(own)) return deck(X, Y, cx, cy, map)
  if (own === '~') return under(X, Y, cx, cy, map) || brink(X, Y, cx, cy, map) || shore(X, Y, cx, cy, map)
  if (own === 'v' || own === 'V') return stream(X, Y, cx, cy, map, own)
  if (own === 'B') return bridge(X, Y, cx, cy, map)
  let k = material(X, Y, map, own)
  if (own === 'p') k = 'p'
  else if (k === 'p') k = own
  if (k === '.' || k === ',') return PAVED.includes(own) ? grass(X, Y) : null
  const y = Y - cy * T
  let c
  // The edge of the quay is a wall towards the water.
  if (own === 'q' && wetAt(map, cx, cy + 1)) {
    if (y >= 15) { const s = courses(X, Y, 6, 13, 111); return y === 15 || s.x === s.len - 1 || s.y === 5 ? JOINT[0] : WALL[Math.floor(s.id * 4)][y > 20 ? 1 : 2] }
    if (y >= 10) return SLABS[2][courses(X, 0, 9, 21, 112).x === 0 ? 1 : y === 10 ? 5 : y === 14 ? 3 : 4]
  }
  if (k === 'c') c = cell.square && ring(X, Y) || cobble(X, Y)
  else if (k === 'd') c = earth(X, Y)
  else if (k === 'q') c = slab(X, Y, SLABS, 12, 19, 121)
  else if (k === 't') {
    c = slab(X, Y, TERRACE, 14, 22, 131, true)
    // Where Ampharos sits the stone has been worn smooth.
    const d = Math.hypot((X - 540) / 25, (Y - 902) / 13)
    if (d < 1) c = TERRACE[2][d > .84 ? 2 : (X + Y * 2 + 9000) % 19 < 2 && d > .4 ? 5 : 4]
  }
  else if (k === 's') c = sand(X, Y, beach(X, Y, map))
  else c = boards(X, Y, cx, cy, map) || ([[-1, 0], [1, 0], [0, -1], [0, 1]].some(([i, j]) => at(map, cx + i, cy + j) === 's') ? sand(X, Y, 99) : grass(X, Y))
  // Sand blown over the stones near the beaches.
  if ('cqt'.includes(k)) {
    const near = cell.sand
    if (near && bayer(X & 1023, Y & 1023) < (noise(141, X / 27, Y / 9) - .6 + near * .015) * 4) c = sand(X, Y, 99)
  }
  // Shade at the foot of walls.
  if ('WK'.includes(at(map, cx, cy - 1)) && y < 5 && k !== 'p') c = c.map(v => Math.round(v * (.74 + y * .05)))
  return c
}
// Worn lines of white chalk and coloured stones in the middle of the square.
function rose(X, Y) {
  const u = X - 780, v = Y - 588, d = Math.hypot(u, v * 1.18)
  if (d > 66) return null
  const a = Math.atan2(v * 1.18, u), q = ((a / Math.PI * 4 + 16.5) % 1) - .5, n = Math.round(a / Math.PI * 4 + 8) % 2
  const w = (n ? 40 : 58) - d, inside = w > 0 && Math.abs(q) * d * .8 < w * (n ? .2 : .26)
  if (d < 7) return [BRASS, 3]
  if (inside) return [q < 0 ? BLUE : CHALK, 3]
  if (d > 60) return [BLUE, 2]
  return null
}
// Round it lie rings of warm setts, closed by a kerb of dark stones.
function ring(X, Y) {
  const u = X - 780, v = (Y - 588) * 1.18, d = Math.hypot(u, v) + (noise(161, X / 11, Y / 11) - .5) * 1.4
  if (d < 66 || d > 125) return null
  const a = Math.atan2(v, u) / Math.PI / 2 + .5, r = d > 117 ? 6 : Math.floor((d - 66) / 8.5), f = d > 117 ? d - 117 : (d - 66) % 8.5, count = r === 6 ? 72 : 36 + r * 4
  const n = a * count + (r % 2) * .5, e = (n % 1) * d * 6.28 / count, id = Math.floor(n)
  if (f < 1.1 || e < 1.1) return noise(162, X / 15, Y / 15) > .68 ? MOSS[2] : JOINT[2]
  const R = r === 6 ? WALL[id % 4] : SETTS[Math.floor(hash3(id, r, 163) * 5)]
  return R[clamp((r === 6 ? 2 : 3) + (f > 6.4 ? 1 : f < 2.4 ? -1 : 0) + (hash3(id, r, 164) < .2 ? 1 : 0) - (hash3(X, Y, 165) < .05 ? 1 : 0), 1, 5)]
}
const BLUE = K('#4f8fa8'), CHALK = K('#e9dfc8'), BRASS = K('#e2b04c')
// Paints over a baked piece of terrain (ground.js), from cell x0, y0 on.
export function tideGround({ data, w, h }, x0, y0, map) {
  for (let cy = y0; cy < y0 + h / T; cy++) for (let cx = x0; cx < x0 + w / T; cx++) {
    const own = at(map, cx, cy)
    if ('TR'.includes(own)) continue
    look(map, cx, cy, own)
    if (cell.plain) continue
    const square = cell.square = own === 'c' && Math.abs(cx * T + 12 - 780) < 140 && Math.abs(cy * T + 12 - 588) < 120
    for (let j = 0; j < T; j++) for (let i = 0; i < T; i++) {
      shade = 1
      const X = cx * T + i, Y = cy * T + j, p = pixel(X, Y, cx, cy, map, own), o = ((Y - y0 * T) * w + X - x0 * T) * 4
      if (!p) { if (shade < 1) for (let n = 0; n < 3; n++) data[o + n] *= shade; continue }
      let c = p
      const s = square && rose(X, Y)
      if (s) { const l = (p[0] + p[1] + p[2]) / 3; c = s[0][clamp(l > 190 ? s[1] + 1 : l > 150 ? s[1] : s[1] - 1, 0, 5)] }
      data[o] = c[0]; data[o + 1] = c[1]; data[o + 2] = c[2]; data[o + 3] = 255
    }
  }
}
