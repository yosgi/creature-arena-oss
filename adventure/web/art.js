// The field view only needs world.js, not the field.js interface, so render-only pages can use it.
import * as world from './world.js'
import { drawGear, LIGHT_HEADS } from './gear_art.js'
import { bakedTrainer, baker, measured } from './sprite_bakery.js'
import { measureSheet } from './sprite_measure.js'
import { CELL, LOW, SHEET, OUTFIT_LOOKS, PEOPLE, lookOf, paintSheet, paintReach } from './trainer_art.js'
import { litBy, rim } from './lit_by.js'
import { gap, inTurn } from './world/arrival.js'
import { addFire, formOf, nameForms } from './world/firelight.js'
const RESOLUTION = 2
// Native pixel coordinates. Faces use the project's eight-row animation layout.
const board = document.querySelector('#world'),
  ctx = board.getContext('2d')
let c = ctx,
  W,
  H,
  t,
  tiles,
  meta,
  zoom = 1,
  imgs = {}
const rnd = (n) => {
  const v = Math.sin(n * 258.32 + 15) * 732.44
  return v - Math.floor(v)
}
const floor = Math.floor,
  sin = Math.sin,
  mod = (v, n) => ((v % n) + n) % n
function rect(x, y, w, h, col) {
  c.fillStyle = col
  c.fillRect(floor(x), floor(y), Math.ceil(w), Math.ceil(h))
}
function oval(x, y, w, h, col) {
  c.fillStyle = col
  c.beginPath()
  c.ellipse(x, y, w, h, 0, 0, 7)
  c.fill()
}
function line(x, y, X, Y, col, w = 1) {
  c.lineWidth = w
  c.strokeStyle = col
  c.beginPath()
  c.moveTo(x, y)
  c.lineTo(X, Y)
  c.stroke()
}
function glow(x, y, r, color) {
  const g = c.createRadialGradient(x, y, 0, x, y, r)
  g.addColorStop(0, color)
  g.addColorStop(1, color.slice(0, 7) + '00')
  rect(x - r, y - r, r * 2, r * 2, g)
}
// The measuring of sprite_worker.js done here: the first frame only, or the whole sheet.
function measure(img, w, h, n, whole) {
  const canvas = document.createElement('canvas')
  canvas.width = whole ? img.width : w
  canvas.height = whole ? img.height : h
  const g = canvas.getContext('2d', { willReadFrequently: true })
  g.drawImage(img, 0, 0)
  return measureSheet(g.getImageData(0, 0, canvas.width, canvas.height), w, h, whole ? n : 1)
}
const anchorsOf = (im, cells) => im.anchors ||= measure(im, ...cells, true).anchors
// Shiny recolouring is baked once per sheet: c.filter costs 2-3 ms per frame.
const shinyCache = new Map()
function shinySheet(key) {
  let im = shinyCache.get(key)
  if (im) return im
  const src = imgs[key]
  if (!src?.bounds) return null
  im = document.createElement('canvas')
  im.width = src.width
  im.height = src.height
  const g = im.getContext('2d')
  g.filter = 'hue-rotate(110deg) saturate(1.45)'
  g.drawImage(src, 0, 0)
  im.bounds = src.bounds
  im.anchors = src.anchors
  shinyCache.set(key, im)
  return im
}
// Lamps that light the figures drawn from now on: { lamps, dark, gain }, or null. See lit_by.js.
let lamplight = null
export function lampsOnPeople(on) { lamplight = on }
const lampAt = (x, y) => lamplight && !silhouette ? litBy(lamplight.lamps, x, y, lamplight.dark) : null
function sprite(id, x, y, face = 0, anim = 'Idle', scale = 1, phase = t, shiny = false, stable = false) {
  const key = id + anim,
    im = shiny ? shinySheet(key) : imgs[key]
  if (!im?.bounds) return
  const [w, h, n] = meta.sprites[key],
    k = floor(phase * (anim === 'Sleep' ? 1.2 : anim === 'Idle' ? 6 : 10)) % n
  const row=Math.min(mod(8-face,8),Math.floor(im.height/h)-1)
  const {bottom,mid}=stable&&anchorsOf(im,meta.sprites[key])[row*n+k]||im.bounds
  const {width}=im.bounds
  if (!silhouette) {
    oval(x, y, Math.min(10, width * 0.42) * scale, 2.4 * scale, '#18273950')
    if (sunShade > .02) longShadow(x, y, Math.min(26, width) * scale, Math.min(44, im.bounds.height) * scale)
  }
  c.drawImage(
    im,
    k * w,
    row * h,
    w,
    h,
    Math.round(x - mid * scale),
    Math.round(y - bottom * scale),
    Math.round(w * scale),
    Math.round(h * scale),
  )
  const lamp = lampAt(x, y)
  if (lamp) rim(c, im, k * w, row * h, w, h, Math.round(x - mid * scale), Math.round(y - bottom * scale), Math.round(w * scale), Math.round(h * scale), lamp, lamplight.gain)
  if (!silhouette) addFire(c, formOf(id), x, y, row, scale)
}
// The long soft shadow of everyone while the sun is low (world.js sets it for each picture): k its
// strength, to 1 for a shadow to the right, -1 to the left.
let sunShade = 0, sunSide = 1, sunLong = 1
// long: how much longer the shadows of people and creatures are than on other evenings (`sky` in maps/index.js).
const sunlight = (k, to = 1, long = 1) => { sunShade = k; sunSide = to; sunLong = long }
const streaks = {}
function longShadow(x, y, wide, high) {
  if (!streaks[sunSide]) {
    const im = streaks[sunSide] = document.createElement('canvas')
    im.width = 64; im.height = 28
    const g = im.getContext('2d')
    if (sunSide < 0) { g.translate(64, 0); g.scale(-1, 1) }
    // Dark at the feet, wide and faint at the head.
    for (let i = 0; i < 26; i++) {
      const k = i / 25, q = 2.5 + 5.5 * Math.sin(Math.min(1, k * 1.25) * Math.PI * .8), u = 6 + k * 48, v = 9 + k * 10
      const e = g.createRadialGradient(u, v, 0, u, v, q)
      e.addColorStop(0, '#241c4c' + Math.round(77 * (1 - k * .55)).toString(16).padStart(2, '0')); e.addColorStop(1, '#241c4c00')
      g.fillStyle = e; g.fillRect(u - q, v - q, q * 2, q * 2)
    }
  }
  const w = high * 1.5 * sunLong, h = wide * 1.35, before = c.globalAlpha
  c.globalAlpha = before * Math.min(1, sunShade * 2.6)
  c.drawImage(streaks[sunSide], sunSide > 0 ? x - w * .1 : x - w * .9, y - h * .32, w, h)
  c.globalAlpha = before
}
// Trainers are drawn in trainer_art.js: 6 frames per direction, second row walking.
const framesPerDirection = 6
const trainerSheets = [], trainerSpecs = []

// Finished sheets become canvases, since single rows are read back later (trainerTop).
function addSheet(spec, image) {
  const sheet = document.createElement('canvas')
  sheet.width = SHEET
  sheet.height = 64
  const g = sheet.getContext('2d')
  if (image) g.drawImage(image, 0, 0)
  else paintSheet(g, spec)
  trainerSpecs.push(spec)
  return trainerSheets.push(sheet) - 1
}
function loadTrainers() {
  for (let n = 0; n < PEOPLE.length; n++) addSheet(lookOf(n))
}
/* Skin, top and trouser colours, for the limbs drawn separately while riding (mounts.js). */
export function wearColors(look) {
  const s = trainerSpecs[typeof look === 'object' ? look.id : look] || trainerSpecs[0]
  return { skin: s.armor || s.metal ? s.top[2] : s.skin, shirt: s.bareArms ? s.skin : s.top[1], pants: s.skirt ? s.skirt[1] : s.gown && !s.gown.open ? s.gown.colors[1] : s.bottom[1] }
}

// Arriving somewhere busy needs many new houses and outfits at once, which used to stall a frame
// (0.2 s in Maple Bridge). The field always bakes one per frame, and more, at most 6, only in the
// frame's first 6 ms; the entry fade hides it. Menu portraits skip this limit and are right the
// first time.
let onStage = false, baking = 0, stagedAt = 0
export const mayBake = () => !onStage || !baking++ || (baking <= 6 && performance.now() - stagedAt < 6) || (gap(), false)
const setStage = () => {
  // The page that draws has the worker measure the sheets loaded at the start as well.
  if (!stagedAt) for (const [key, im] of Object.entries(imgs)) if (im.bounds && !im.anchors) measured(key, ...meta.sprites[key]).then(got => { im.anchors ||= got?.anchors })
  onStage = true; baking = 0; stagedAt = performance.now()
}
const staged = fn => { setStage(); try { fn() } finally { onStage = false } }
const dressedIds = new Map(), painting = new Set()
// Sprite id of a player look (0-7) wearing an outfit, baked on first use. Unknown outfits fall back
// to the plain look.
export function dressed(look, outfit, accessories = {}) {
  const style = OUTFIT_LOOKS[outfit]
  if (!trainerSheets.length || !Number.isInteger(look) || look < 0 || look > 7) return look
  // Headgear replaces the built-in hat, or a crown would sit on a helmet. Glasses do not.
  const bare = !!accessories?.head && !LIGHT_HEADS.has(accessories.head)
  if (!style && !bare) return Object.keys(accessories || {}).length ? {id:look,accessories} : look
  const key = look + ':' + (style ? outfit : '') + (bare ? ':bare' : '')
  if (!dressedIds.has(key)) {
    if (onStage && baker()) {
      // Painted in the worker; the plain look stands in for the few frames until it is done.
      const spec = lookOf(look, style, bare)
      dressedIds.set(key, look)
      bakedTrainer(spec).then(image => {
        // A menu may have painted it in the meantime.
        if (painting.delete(key)) dressedIds.set(key, addSheet(spec, image))
      })
      painting.add(key)
      return look
    }
    if (!mayBake()) return look
    dressedIds.set(key, addSheet(lookOf(look, style, bare)))
  } else if (!onStage && painting.delete(key)) dressedIds.set(key, addSheet(lookOf(look, style, bare)))
  const id=dressedIds.get(key)
  return Object.keys(accessories || {}).length ? {id,accessories} : id
}

// Sitting or riding keeps both hands busy, so sword and shield go on the back.
export const stowed = costume => typeof costume === 'object' ? { ...costume, stow: true } : costume

// Held items, shields, back items and headgear come from gear_art.js and follow this frame's hands
// and head.
function costumeLayer(g, costume, direction, layer, bob, pose) {
  if (!costume || typeof costume !== 'object') return
  const {accessories:a={},stow}=costume
  g.save()
  if(direction===2)g.scale(-1,1)
  drawGear(g,a||{},{...pose,direction,layer,bob,stow})
  g.restore()
}
const trainerHeadRows=new Map()
// Topmost row of the front-facing standing frame, hat included.
const trainerTops=new Map()
function trainerTop(id) {
  if(!trainerTops.has(id)){
    const data=trainerSheets[id].getContext('2d').getImageData(18*CELL,0,CELL,32).data
    let n=0
    while(n<CELL*31&&!data[n*4+3])n++
    trainerTops.set(id,n/CELL|0)
  }
  return trainerTops.get(id)
}
function trainerHeadRow(id,col,walking) {
  if(!trainerHeadRows.has(id)){
    const sheet=trainerSheets[id], data=sheet.getContext('2d').getImageData(0,0,sheet.width,sheet.height).data
    const rows=[]
    for(let row=0;row<2;row++)for(let n=0;n<24;n++){
      let top=0
      while(top<31&&!data[4*((row*32+top)*sheet.width+n*CELL+CELL/2)+3])top++
      rows.push(top-32)
    }
    trainerHeadRows.set(id,rows)
  }
  return trainerHeadRows.get(id)[col+(walking?24:0)]
}
// People with their hands on something or low on the ground (paintReach), one picture per position.
const reaching = new Map()
function reachSheet(id, direction, hands, step, low) {
  const key = [id, direction, step, low, ...(hands || []).map(h => h ? Math.round(h[0]) + ',' + Math.round(h[1]) : '-')].join()
  let sheet = reaching.get(key)
  if (!sheet) {
    sheet = document.createElement('canvas')
    sheet.width = CELL; sheet.height = 32
    paintReach(sheet.getContext('2d'), trainerSpecs[id], direction, hands, step, low)
    if (reaching.size > 300) reaching.delete(reaching.keys().next().value)
    reaching.set(key, sheet)
  }
  return sheet
}
// hands, low: see paintReach and gestures.js. Low on the ground nobody walks.
function trainerSprite(g, id, x, y, face = 0, phase = null, time = 0, scale = 1, lamp = null, hands = null, low = null) {
  if (low) phase = null
  const own = hands || low
  // Direction order in the sheets: right, up, left, down. Diagonals retain
  // sideways steps, while the room still accepts all eight movement directions.
  const direction = [3, 2, 2, 2, 1, 0, 0, 0][face]
  const costume=id
  if(typeof id==='object')id=id.id
  if(!trainerSheets[id])id=0 // somebody this page does not know yet, after an update
  const frame = own && phase === null ? 0 : floor(phase ?? (time ? time * 4 + id * 1.5 : 0)) % framesPerDirection
  const col = direction * framesPerDirection + frame
  const sheet = own ? reachSheet(id, direction, hands, phase === null ? null : frame, low) : trainerSheets[id], from = own ? 0 : col * CELL
  const w = CELL * scale,
    h = 32 * scale
  g.save()
  g.translate(Math.round(x*2)/2,Math.round(y*2)/2)
  g.scale(scale,scale)
  // Whether this frame lifts the body one pixel: frames 1 and 4 walking, 2 and 3 breathing.
  const { down = 0, bow = 0 } = LOW[low] || {}, bob=down-Number(phase===null?frame===2||frame===3:frame%3===1)
  const pose={walking:phase!==null,frame,time,fist:(hx,hy)=>g.drawImage(trainerSheets[id],col*CELL+CELL/2+hx,(phase===null?0:32)+32+hy,2,2,hx,hy,2,2)}
  costumeLayer(g,costume,direction,'back',bob,pose)
  g.restore()
  g.drawImage(
    sheet,
    from,
    phase === null || own ? 0 : 32,
    CELL,
    32,
    Math.round(x * 2) / 2 - w / 2,
    Math.round(y * 2) / 2 - h,
    w,
    h,
  )
  if (lamp) rim(g, sheet, from, phase === null || own ? 0 : 32, CELL, 32, Math.round(x * 2) / 2 - w / 2, Math.round(y * 2) / 2 - h, w, h, lamp, lamplight.gain)
  g.save()
  g.translate(Math.round(x*2)/2,Math.round(y*2)/2)
  g.scale(scale,scale)
  costumeLayer(g,costume,direction,'front',bob+bow,{...pose,headY:typeof costume==='object' && costume.accessories?.head ? trainerHeadRow(id,col,phase!==null)+down+bow : -25})
  g.restore()
}

function hero(id, x, y, face = 0, phase = null, scale = 1, hands = null, low = null) {
  if (!silhouette) {
    oval(x, y, 6.5 * scale, 1.9 * scale, '#14263455')
    if (sunShade > .02) longShadow(x, y, 15 * scale, 34 * scale)
  }
  trainerSprite(c, id, x, y, face, phase, c === ctx || c === screen || silhouette ? t : 0, scale, lampAt(x, y), hands, low)
}
// For outlines: draw the same frame elsewhere to take its silhouette. Shadows are skipped (their
// alpha would be outlined as an ellipse) and idle uses the same clock as the screen.
let silhouette = false
function drawOn(g, fn) {
  const previous = c
  c = g
  silhouette = true
  try { fn(g) } finally { c = previous; silhouette = false }
}
// Walking strip for the battle intro: every frame of one direction, aligned on the feet, side by
// side. Null until the sheet has loaded. tall is the creature's height without padding.
export function walkStrip(id, face, anim = 'Walk', shiny = false) {
  const key = id + anim, src = imgs[key]
  if (!src?.bounds) return null
  const im = shiny ? shinySheet(key) : src
  const [w, h, n] = meta.sprites[key], row = Math.min(mod(8 - face, 8), Math.floor(src.height / h) - 1), cell = w + 8
  const canvas = document.createElement('canvas')
  canvas.width = cell * n; canvas.height = h
  const g = canvas.getContext('2d')
  for (let k = 0; k < n; k++) {
    const { mid, bottom } = anchorsOf(src, [w, h, n])[row * n + k] || src.bounds
    g.save(); g.beginPath(); g.rect(k * cell, 0, cell, h); g.clip()
    g.drawImage(im, k * w, row * h, w, h, k * cell + Math.round(cell / 2 - mid), Math.round(h - bottom), w, h)
    g.restore()
  }
  return { canvas, w: cell, h, n, tall: src.bounds.height }
}
export function previewTrainer(canvas, id, step = null, face = 0, scale = 2, hands = null) {
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  trainerSprite(g, id, canvas.width/2, canvas.height-2*scale, face, step, 0, scale, null, hands)
}

export function portrait(canvas, id, mon = false) {
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  c.clearRect(0, 0, 48, 48)
  if (mon) {
    const { width, height } = imgs[id + 'Idle'].bounds
    sprite(id, 24, 42, 0, 'Idle', Math.min(2, 40 / width, 38 / height), 0)
  } else {
    // Dialogue portrait, hat to scarf. Taller hats scale it down so the face stays in frame.
    const own = typeof id === 'object' ? id.id : id
    const top = Math.max(0, Math.min(trainerTop(own), typeof id === 'object' && id.accessories?.head ? trainerHeadRow(own, 18, false) + 26 : 32))
    const k = Math.min(2.5, 46 / (23 - top))
    trainerSprite(c, id, 24, (32 - top) * k + 2, 0, null, 0, k)
  }
  c = ctx
}
function tower(x, y, k = 1, on = true) {
  c.save()
  c.translate(x, y)
  c.scale(k, k)
  for (let i = 0; i < 63; i++) {
    const w = 18 - floor(i / 8)
    rect(-w, -i, w * 2, 1, '#422f42')
    rect(-w + 1, -i, w * 2 - 2, 1, i > 22 && i < 38 ? '#df5143' : '#ffe7b6')
    rect(w - 8, -i, 7, 1, i > 22 && i < 38 ? '#a44145' : '#bea19a')
    rect(-w + 2, -i, 3, 1, '#fff2c15c')
  }
  for (let j = 0; j < 47; j++) {
    const v = floor(rnd(71 + j) * 57),
      u = floor((rnd(95 + j) - 0.5) * (24 - v * 0.16))
    rect(u, -v, 2, 1, '#65334422')
  }
  for (let [v, w] of [
    [0, 19],
    [21, 16],
    [38, 14],
    [58, 13],
  ]) {
    rect(-w, -v, w * 2, 2, '#62383e')
    rect(-w + 1, -v, w * 2 - 2, 1, '#c58a69')
    rect(-w + 1, -v - 1, w * 2 - 2, 1, '#ffeaaf')
  }
  rect(-21, 1, 42, 3, '#70534d')
  rect(-20, 1, 40, 1, '#dfbd82')
  for (let j of [17, 50]) {
    rect(-3, -j, 6, 9, '#9e5b4f')
    rect(-2, -j, 4, 8, '#323450')
    rect(-1, -j + 1, 2, 5, '#f2a56b')
  }
  rect(-5, -12, 10, 12, '#552f40')
  rect(-3, -10, 6, 10, '#925245')
  rect(-2, -5, 1, 1, '#ffdf88')
  rect(-17, -65, 34, 4, '#382c43')
  rect(-15, -61, 30, 2, '#995348')
  rect(-10, -80, 20, 15, '#382c43')
  rect(-8, -78, 16, 12, on ? '#ffe58c' : '#78afae')
  rect(-7, -77, 2, 10, '#fff1c588')
  rect(-3, -78, 1, 11, '#3f4149')
  rect(3, -78, 1, 11, '#3f4149')
  rect(-10, -80, 20, 1, '#ffc179')
  for (let i = -16; i <= 16; i += 4) rect(i, -70, 1, 6, '#493042')
  rect(-16, -70, 33, 1, '#493042')
  rect(-1, -98, 2, 13, '#382c43')
  rect(1, -96, 8, 4, '#ff7756')
  for (let i = 0; i < 11; i++) {
    rect(-14 + i, -80 - i, 28 - i * 2, 1, i === 0 ? '#382c43' : '#c9403f')
    rect(1, -80 - i, 11 - i, 1, '#952d42')
    rect(-12 + i, -80 - i, 2, 1, '#ff9561')
  }
  if (on) {
    glow(0, -73, 29, '#ffb02d')
    rect(-4, -76, 8, 7, '#fff8bd')
  }
  c.restore()
}
// The bay behind the title and the photos: sky and water from top to bottom, then sun or moon.
const BAY = {
  evening: { sky: ['#344f89', '#eb8986', '#ffd287', '#fbd38f', '#6798af', '#356484', '#153550'], glow: '#ffe19e', disc: '#fff5bc', size: 18, high: 26, cloud: '#ffe6ae44', hills: ['#9e7690', '#665b7d'], path: '#ffdc93aa' },
  day: { sky: ['#3f86c9', '#7fbbe3', '#cfeaf0', '#e2f3ee', '#5fb0c4', '#357f9e', '#1d5673'], glow: '#fff6cf', disc: '#fffbe2', size: 10, high: 84, cloud: '#ffffff70', hills: ['#86a9b5', '#5d8796'], path: '#f2fbf2aa' },
  night: { sky: ['#0d1838', '#1b2c57', '#334a78', '#3d5583', '#223f62', '#152d4b', '#0a1a30'], glow: '#9db4e0', disc: '#f1f3e2', size: 9, high: 78, cloud: '#9fb2d826', hills: ['#2b3a60', '#1d2a4a'], path: '#cfdcf099' },
  rain: { sky: ['#5a6b7d', '#7d8d99', '#a3afb4', '#adb8ba', '#64818d', '#466570', '#2b4552'], glow: '#c9d3d4', disc: '#c9d3d4', size: 0, high: 70, cloud: '#e3e9ea38', hills: ['#7d8c96', '#5f707b'], path: '#c9d8dc66' },
}
// How a photo looks that was taken at this time of day and in this weather.
export function photoMood(shot) {
  if (shot.minutes == null) return 'evening'  // from an older save
  const hour = shot.minutes / 60
  if (hour < 5.5 || hour >= 19.25) return 'night'
  return shot.wet ? 'rain' : hour < 7.3 || hour >= 16.5 ? 'evening' : 'day'
}
function bay(w, h, photo = false) {
  const s = h * (w < h * 0.8 ? 0.48 : 0.61),
    x = w * (photo.at || (photo ? 0.76 : w < 330 ? 0.77 : 0.745)),
    k = photo.k || Math.min(w / 310, h / 248) * 1.08
  const sky = c.createLinearGradient(0, 0, 0, h), mood = BAY[photo.mood] || BAY.evening
  const at = [0, 0.29, s / h - 0.06, s / h, s / h + 0.002, 0.85, 1]
  mood.sky.forEach((col, i) => sky.addColorStop(at[i], col))
  rect(0, 0, w, h, sky)
  const sun = w * 0.55, high = s - mood.high
  if (!photo.wet) {
    glow(sun, high, 78, mood.glow)
    oval(sun, high, mood.size, mood.size, mood.disc)
  }
  for (let i = 0; i < 45; i++) {
    const a = mod(w * rnd(i) + t * ((i % 3) + 1) * 0.4, w + 100) - 60,
      b = s * rnd(i + 56) * 0.87
    for (let j = 0; j < 6; j++)
      rect(a + j * 6, b - rnd(i + j) * 3, 12 + rnd(j) * 12, 1 + rnd(i) * 4, mood.cloud)
  }
  for (let i = 0; i < w; i += 2) {
    const y =
      4 + Math.abs(i - sun) * 0.09 * (0.6 + sin(i * 0.046) * 0.34 + sin(i * 0.1) * 0.15 + rnd(i) * 0.09)
    rect(i, s - y, 2, y + 1, mood.hills[0])
    rect(i, s - y * 0.42, 2, y * 0.42 + 1, mood.hills[1])
  }
  for (let i = 0; i < w * 1.35; i++) {
    const a = mod(rnd(i + 10) * w + sin(i + t) * 1.7, w),
      b = rnd(i + 56) * (h - s)
    rect(a, s + b, rnd(i + 15) * 11 + 1, 1, !photo.wet && Math.abs(a - sun) < 13 + b * 0.75 ? mood.path : '#9bd8e34d')
  }
  for (let i = 0; i < 8; i++) {
    const a = mod(t * 4 + w * 0.42 + i * 9, w),
      b = s * 0.49 + sin(i * 2) * 10 + i * 2
    line(a - 3, b, a, b + sin(t * 3 + i) * 1.7, '#4c435a')
    line(a, b + sin(t * 3 + i) * 1.7, a + 3, b, '#4c435a')
  }
  const ground = s + h * 0.095
  for (let i = 0; i < w; i += 2) {
    const y = ground + Math.min(38, Math.abs(i - x) ** 1.48 * 0.055) + rnd(i) * 3
    if (y - ground < 37 || i > x) {
      rect(i, y, 2, Math.max(1, ground + 43 - y), '#47405a')
      rect(i, y + 8, 2, rnd(i) * 18, '#5d475e')
      if (i % 6 === 0) rect(i, ground + 42, 6, 1, '#c7bbac')
      rect(i, y, 2, 5, '#907157')
      rect(i, y - 1, 2, 3, '#ecc771')
    }
  }
  const beam = c.createLinearGradient(x, 0, 0, 0)
  beam.addColorStop(0, '#fff3ab80')
  beam.addColorStop(1, '#fff3ab00')
  const oy = ground - 73 * k
  c.fillStyle = beam
  c.beginPath()
  c.moveTo(x, oy)
  c.lineTo(0, oy - 16 + sin(t * 0.6) * 20)
  c.lineTo(0, oy + 28 + sin(t * 0.6) * 20)
  c.fill()
  tower(x, ground, k)
  for (let i = 0; i < w; i += 2) {
    const y = h * 0.885 + sin(i * 0.04) * 2 + sin(i * 0.015) * 6 + rnd(i) * 4
    rect(i, y, 2, h - y, '#142d42')
    rect(i, y, 2, 4, '#294251')
    if (i % 6 === 0) {
      rect(i, y - 4 * rnd(i), 1, 10, '#142d42')
      rect(i, y - 4 * rnd(i), 2, 1, rnd(i + 1) > 0.5 ? '#ffc975' : '#e68062')
    }
  }
}
export function photo(canvas, players, votes, rescued, lamp = true) {
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  bay(320, 174, true)
  rect(0, 152, 320, 22, '#183844')
  const wide = votes[0] !== votes[1]
  const includeChair = rescued || votes.includes(1)
  c.save()
  c.translate(wide ? -8 : includeChair ? -22 : 14, 0)
  if (includeChair) {
    c.save()
    c.translate(282, 160)
    c.scale(1.7, 1.7)
    chair(0, 0)
    if (rescued) sprite('marill', 0, -7, 0, 'Idle', 0.85, 0)
    else {
      oval(0, -12, 3, 3, '#ee4d42')
      rect(0, -17, 3, 2, '#87be60')
    }
    c.restore()
  }
  hero(dressed(players[0].look, players[0].outfit, players[0].accessories), 108, 155, 0, null, 2)
  hero(dressed(players[1].look, players[1].outfit, players[1].accessories), 194, 155, 0, null, 2)
  sprite(players[0].owned[0], 70, 159, 0, 'Idle', 1.6, 0)
  sprite(players[1].owned[0], 232, 159, 0, 'Idle', 1.6, 0)
  if (lamp) sprite('lamp', 151, 157, 0, 'Idle', 1.5, 0)
  c.restore()
  c = ctx
}
// The two lighthouse photos (dragon_photo.py), frozen at t = 0 so they always look the same.
function snapshot(canvas, paint) {
  const previous = c, at = t
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  t = 0
  try { paint() } finally { c = previous; t = at }
}
function lawn(top, colors) {
  for (let i = 0; i < 320; i += 2) {
    const y = top + Math.abs(i - 160) * 0.05 + rnd(i) * 2
    rect(i, y, 2, 174 - y, colors[0])
    rect(i, y, 2, 3, colors[1])
    if (i % 10 === 0) rect(i, y + 6 + rnd(i + 3) * 26, 1, 3, colors[2])
  }
}
// Group photo: shot = { looks: both players at that time, fed: whether it was given bread }.
export function dragonPhoto(canvas, shot) {
  snapshot(canvas, () => {
    const mood = photoMood(shot), night = mood === 'night'
    bay(320, 174, { at: 0.5, k: 1.22, mood, wet: shot.wet })
    lawn(134, night ? ['#1f3a44', '#36575a', '#54787a'] : ['#4c6b58', '#83a56d', '#b9cc86'])
    // The tail lamp throws a circle of light behind it.
    glow(160, 122, night ? 78 : 46, '#ffd36a')
    if (night) glow(160, 140, 60, '#ffd36a')
    const [a, b] = shot.looks.map(p => dressed(p.look, p.outfit, p.accessories))
    sprite('lamp', 160, 159, 0, 'Idle', 2.3, 0)
    hero(a, 108, 161, 6, null, 2)  // looks at the bright tail instead of the camera
    hero(b, 212, 161, 0, null, 2)
    if (shot.fed) {
      rect(180, 159, 13, 9, '#5b3b2a')
      rect(181, 158, 11, 9, '#c98a4b')
      rect(182, 158, 9, 3, '#f0bd74')
      rect(184, 158, 1, 3, '#a96a38')
      rect(188, 158, 1, 3, '#a96a38')
    }
    if (shot.wet) for (let i = 0; i < 90; i++) {
      const x = rnd(i) * 330, y = rnd(i + 90) * 174
      line(x, y, x - 3, y + 9, night ? '#b9cdea70' : '#eef6f890', 1)
    }
  })
}
// Old photo: its owner from behind, holding the young Ampharos.
export function oldPhoto(canvas) {
  snapshot(canvas, () => {
    bay(320, 174, { at: 0.36, k: 1.22 })
    lawn(134, ['#5c6458', '#94987a', '#bcb88e'])
    // Held across the chest: the lamb is drawn before the back, head out one side, tail the other.
    const lamb = meta.partners.findIndex(p => p.id === 'mareep')
    drawOn(c, () => sprite(lamb, 180, 153, 6, 'Idle', 2.1, 0))
    hero(dressed(4, 'explorer', {}), 178, 161, 4, null, 2)
    c.globalCompositeOperation = 'color'
    rect(0, 0, 320, 174, '#b58a58')
    // Pure black outlines fade to dark brown as well.
    c.globalCompositeOperation = 'lighten'
    rect(0, 0, 320, 174, '#4a3320')
    c.globalCompositeOperation = 'source-over'
    rect(0, 0, 320, 174, '#f3dcae38')
    // Creases and worn corners.
    line(238, 0, 226, 174, '#fff4d866', 1)
    line(0, 52, 320, 47, '#fff4d83d', 1)
    for (const [x, y] of [[0, 0], [320, 0], [0, 174], [320, 174]]) oval(x, y, 20, 13, '#f3e3c2d0')
    for (let i = 0; i < 26; i++) rect(rnd(i) * 320, rnd(i + 40) * 174, 1 + rnd(i + 9) * 2, 1, '#fff4d870')
  })
}
function tile(u, v, x, y, n = 1, m = 1, k = 1) {
  c.drawImage(tiles, u * 16, v * 16, 16 * n, 16 * m, floor(x), floor(y), n * 16 * k, m * 16 * k)
}
const trim = '#44323a',
  wood = '#834a32',
  sunwood = '#da9255'
function timber(x, y, w, h) {
  rect(x, y, w, h, trim)
  rect(x + 1, y + 1, w - 2, h - 2, wood)
  rect(x + 1, y + 1, w - 2, 1, '#ffc978')
  rect(x + 1, y + 2, w - 2, 1, sunwood)
}
function house(x, y, red) {
  const roof = red
    ? ['#763839', '#a84135', '#c85637', '#e7804e', '#ffb566']
    : ['#1d4148', '#245760', '#307575', '#4f9891', '#93c7a1']
  c.save()
  c.translate(x, y)
  oval(5, 0, 57, 9, '#25332e42')
  rect(-47, -44, 94, 45, trim)
  rect(-45, -44, 89, 42, '#eec38c')
  for (let j = -33; j < -4; j += 5) {
    rect(-44, j, 88, 1, '#d79d71')
    rect(-43, j + 1, 82, 1, '#f6d498')
  }
  timber(-47, -5, 94, 5)
  for (const x of [-47, -16, 11, 42]) timber(x, -40, 5, 38)
  for (const xx of [-30, 29]) {
    timber(xx - 10, -29, 20, 20)
    rect(xx - 8, -26, 16, 13, '#36434a')
    rect(xx - 7, -25, 14, 10, '#51929b')
    for (let dx = -6; dx < 6; dx += 7) {
      rect(xx + dx, -24, 5, 5, '#9ac6b4')
      rect(xx + dx, -24, 2, 4, '#fff0c5')
    }
    rect(xx - 1, -26, 2, 14, wood)
    rect(xx - 7, -20, 14, 1, trim)
    timber(xx - 12, -13, 24, 5)
    tile(2, 26, xx - 8, -22)
  }
  rect(-10, -28, 20, 28, trim)
  for (let u = -8; u < 8; u += 4) {
    rect(u, -26, 4, 25, wood)
    rect(u, -25, 3, 22, '#ad6041')
    rect(u, -22, 1, 18, sunwood)
  }
  rect(-6, -24, 12, 9, trim)
  rect(-5, -23, 10, 6, '#f1a750')
  rect(-4, -22, 7, 4, '#ffe698')
  rect(-1, -24, 2, 8, wood)
  rect(4, -11, 3, 3, trim)
  rect(4, -11, 2, 2, '#ffe28a')
  for (let j = 0; j < 3; j++) {
    rect(-12 - j, j * 3 - 1, 24 + 2 * j, 4, '#786458')
    rect(-12 - j, j * 3 - 1, 24 + 2 * j, 2, '#dec69c')
  }
  rect(-44, -36, 88, 8, '#59303a55')
  timber(-53, -36, 106, 6)
  for (let i = -50; i <= 50; i += 10) rect(i - 2, -32, 4, 3, trim)
  for (let i = 0; i < 6; i++) {
    const w = 53 - i * 2,
      y = -39 - i * 5
    rect(-w - 1, y - 2, w * 2 + 2, 7, trim)
    for (let j = -w; j < w - 3; j += 6) {
      rect(j, y - 1, 6, 5, roof[0])
      rect(j, y - 1, 5, 4, roof[2])
      rect(j, y, 1, 3, roof[1])
      rect(j + 2, y, 2, 3, roof[3])
      rect(j + 3, y + 2, 1, 1, roof[4])
    }
  }
  timber(-45, -70, 90, 6)
  for (let j = 0; j < 18; j++) {
    rect(-19 + j, -33 - j, 38 - 2 * j, 1, roof[0])
    rect(-18 + j, -34 - j, 36 - 2 * j, 1, roof[2])
    for (let dx of [-19 + j, 18 - j]) rect(dx, -36 - j, 3, 4, roof[4])
  }
  oval(0, -40, 5, 5, trim)
  oval(0, -40, 4, 4, '#ffdf90')
  rect(-4, -41, 8, 2, wood)
  oval(0, -40, 2, 2, '#fffad9')
  if (!red) {
    rect(24, -81, 2, 18, trim)
    rect(26, -81, 13, 8, '#d44036')
    rect(26, -80, 10, 2, '#ff9560')
    rect(30, -79, 3, 4, '#ffe2a2')
  } else {
    timber(-30, -75, 10, 16)
    timber(-32, -76, 14, 5)
  }
  c.restore()
}
function chair(x, y) {
  for (let a of [-6, 5]) timber(x + a, y - 18, 3, 21)
  timber(x - 7, y - 17, 15, 6)
  timber(x - 8, y - 7, 17, 6)
  rect(x - 6, y - 8, 13, 3, '#ac5050')
  rect(x - 6, y - 8, 13, 1, '#f38360')
}
function tree(x, y, k = 1, maple = false) {
  c.save()
  c.translate(floor(x), floor(y))
  c.scale(k, k)
  oval(3, -2, 18, 6, '#253a334f')
  rect(-5, -24, 10, 24, trim)
  rect(-3, -18, 6, 17, wood)
  rect(-2, -12, 1, 10, sunwood)
  for (const [dx, dy, w] of [
    [0, -19, 16],
    [-8, -20, 10],
    [9, -21, 11],
    [-5, -28, 11],
    [7, -29, 10],
    [0, -34, 10],
  ]) {
    for (let i = -w; i <= w; i++) {
      const r = Math.sqrt(w * w - i * i) * 0.88
      rect(dx + i, dy - r, 1, 2 * r + 2, maple ? '#513039' : '#223636')
      rect(dx + i, dy - r, 1, r * 1.7 + 1, maple ? '#803c39' : '#275141')
      rect(dx + i, dy - r, 1, r * 1.35, maple ? '#bb5031' : '#367452')
      rect(dx + i, dy - r, 1, r * 0.74, maple ? '#e98339' : '#639346')
      if (i < w * 0.42) rect(dx + i, dy - r, 1, r * 0.35, maple ? '#ffcb5f' : '#98b64b')
    }
    for (let j = 0; j < 21; j++) {
      const u = dx + floor((rnd(j + dy + x) - 0.5) * w * 1.38),
        v = dy + floor((rnd(j + dx + y) - 0.64) * w)
      rect(u, v, 2, 2, j % 3 ? maple ? '#9e393688' : '#30624799' : maple ? '#ffda77cc' : '#bacb55bb')
    }
  }
  c.restore()
}
function streetLight(x, y) {
  oval(x + 3, y, 7, 2, '#28373069')
  rect(x - 2, y - 25, 4, 25, trim)
  rect(x - 1, y - 23, 1, 22, '#bd7745')
  timber(x - 3, y - 4, 6, 4)
  rect(x - 4, y - 31, 8, 10, trim)
  rect(x - 3, y - 30, 6, 7, '#ef9f4d')
  rect(x - 2, y - 29, 4, 5, '#fff5ba')
  timber(x - 6, y - 33, 12, 4)
  rect(x - 2, y - 35, 4, 2, trim)
}
// A busy computer now and then fails to decode a picture that is all right: it is asked for again under
// another address, because the browser may keep the failed one.
const PAUSES = [200, 600, 1500, 3000] // ms
export async function decoded(key) {
  for (let n = 0; ; n++) {
    const im = new Image()
    im.src = './' + key + '.png' + (n ? '?again=' + n : '')
    try {
      await im.decode()
      return im
    } catch (e) {
      if (n >= PAUSES.length) throw e
      await new Promise(done => setTimeout(done, PAUSES[n]))
    }
  }
}
async function loadSheet(key) {
  const im = await decoded(key)
  const cells = meta.sprites[key]
  if (cells) {
    // Creatures arrive while playing, so the worker measures them whole. The few sheets every page
    // loads at the start only need their first frame.
    const got = key.startsWith('wild_') && await measured(key, ...cells)
    im.bounds = (got || measure(im, ...cells)).bounds
    if (got) im.anchors = got.anchors
  }
  imgs[key] = im
}
// The big sheets of houses and scenery stay unpacked. A browser may drop the pixels of a picture it
// has decoded; the first house of a town then waited for the whole sheet, 30 ms in one frame.
async function unpacked(key) {
  const flat = await globalThis.createImageBitmap?.(imgs[key]).catch(() => null)
  if (flat) imgs[key] = flat
}
const pendingSheets = new Map()
export function loadWild(keys, animations=['Walk','Idle','Sleep']) {
  const sheets = []
  for (const id of keys) {
    for (const anim of animations) {
      const key='wild_'+id+anim
      if (!meta.sprites[key] || imgs[key]) continue
      if (!pendingSheets.has(key)) {
        pendingSheets.set(key,loadSheet(key).finally(()=>pendingSheets.delete(key)))
      }
      sheets.push(pendingSheets.get(key))
    }
  }
  return Promise.all(sheets)
}
function bake(width, height, fn, options) {
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const previous = c
  c = canvas.getContext('2d', options)
  c.imageSmoothingEnabled = false
  try { fn(c) } finally { c = previous }
  return canvas
}
export async function init(data) {
  meta = data
  nameForms(data.partners)
  world.initWorld(data, {sprite, hero, lampsOnPeople, dressed, stowed, wearColors, mayBake, previewTrainer, tree, house, tower, streetLight, sunlight, rect, oval, line, glow, bake, drawOn, rnd, imgs, photo, dragonPhoto, oldPhoto, loadWild, sheets: data.sprites})
  // A second attempt (world/couch_core.js) only asks for what is missing.
  const sheet = async key => imgs[key] || loadSheet(key)
  await Promise.all([loadTrainers(), sheet('tiles'),
    ...['world-houses','world-landscape'].map(key=>sheet(key).then(()=>unpacked(key)).catch(()=>console.warn('Using fallback scenery',key))),
    ...Object.keys(meta.sprites).filter(k => !k.startsWith('wild_')).map(sheet)])
  tiles = imgs.tiles
}
// Field zoom in CSS pixels per world pixel: by room size indoors, by view size outdoors. Small
// rooms (264x240) fill the view; halls and gyms follow the player and show more surroundings.
// A room seen whole. On a narrow telephone a wide one keeps its size and the camera follows.
const wholeZoom = ([rw,rh], w, h) => Math.max(Math.min(w/(Math.max(rw,264)+6),h/(Math.max(rh,240)+4),4),Math.min(w/270,h/244,1.44))
const fieldZoom = (s, me, w, h) => s.players[me].region>=meta.field.zones.length ?
  (world.wholeRoom(s.players[me].region) ? wholeZoom(world.roomSize(s.players[me].region),w,h) : Math.min(w/278,h/314,3)) :
  Math.max(w/780, h/540, Math.min(w/252,h/215,2.85))
// Single seat: one camera on the whole canvas, RESOLUTION canvas pixels per world pixel.
export function draw(s, me) {
  t = performance.now() / 1000
  const w = board.clientWidth,
    h = board.clientHeight
  zoom = s?.scene.kind === 'field' ? fieldZoom(s, me, w, h) : Math.max(1.25, w / 760, h / 610, Math.min(w / 210, h / 204, 3.25))
  if (W !== Math.ceil(w / zoom) || H !== Math.ceil(h / zoom)) {
    W = Math.ceil(w / zoom)
    H = Math.ceil(h / zoom)
    board.width = W * RESOLUTION
    board.height = H * RESOLUTION
    ctx.scale(RESOLUTION, RESOLUTION)
    ctx.imageSmoothingEnabled = false
  }
  c = ctx
  if (s?.scene.kind === 'field') staged(() => world.draw(ctx, s, me, W, H, t))
  else if (s?.fight) rect(0, 0, W, H, '#132b33')
  else bay(W, H)
}
// Several cameras on one canvas (couch merged and split views). Each item is { s, me, rect, cam }:
//   s, me  that seat's own state and index (the server culls state per seat)
//   rect   [x, y, w, h] in CSS pixels, whole canvas by default; each rect has its own zoom
//   cam    passed to world.drawView (split / clip / center / tags / prompts / focus / target)
// Items are drawn in list order. world.frame lets later states win, so when draw order differs from
// arrival order, each item carries at (arrival time) and frame gets them sorted by it. Field only.
// now is injectable, in seconds. Returns how many times more of the world than usual a view shows.
export function drawViews(list, now = performance.now() / 1000) {
  t = now
  const w = board.clientWidth, h = board.clientHeight
  const views = list.filter(v => v.s?.scene.kind === 'field').map(v => {
    const [x, y, vw, vh] = v.rect || [0, 0, w, h]
    return { ...v, x, y, vw, vh, z: fieldZoom(v.s, v.me, vw, vh) }
  })
  // The smallest zoom sets the canvas resolution: every camera gets at least RESOLUTION canvas
  // pixels per world pixel, but a zoom below 1 does not enlarge the canvas further.
  const k = RESOLUTION / Math.max(1, Math.min(...views.map(v => v.z), 3))
  const bw = Math.ceil(w * k), bh = Math.ceil(h * k)
  if (board.width !== bw || board.height !== bh) {
    board.width = bw
    board.height = bh
    // Resizing cleared the transform; the next single-seat draw must set it again.
    W = H = undefined
  }
  c = ctx
  let far = 1
  setStage()
  // Balance save/restore even on errors, or clips and state would pile up every frame.
  ctx.save()
  try {
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, bw, bh)
    ctx.imageSmoothingEnabled = false
    world.frame(t, views.some(v => v.at != null) ? [...views].sort((a, b) => (a.at ?? 0) - (b.at ?? 0)) : views)
    if (views.length) {
      const [{ vw, vh, z }] = views
      far = world.farther(views, Math.ceil(vw / z), Math.ceil(vh / z), t)
      if (far !== 1) for (const v of views) { v.z /= far; v.far = true }
    }
    inTurn(views, (v, n) => {
      // Round the camera to canvas pixels so terrain chunks meet without seams.
      const ox = Math.round(v.x * k), oy = Math.round(v.y * k), s = k * v.z
      const vw = Math.ceil(v.vw / v.z), vh = Math.ceil(v.vh / v.z)
      let line = null // the line between two halves lies over both
      ctx.save()
      try {
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.beginPath()
        ctx.rect(ox, oy, Math.round((v.x + v.vw) * k) - ox, Math.round((v.y + v.vh) * k) - oy)
        ctx.clip()
        const sharp = Math.abs(s - RESOLUTION) < 1e-6
        if (sharp && !v.cam?.clip) {
          ctx.setTransform(s, 0, 0, s, ox, oy)
          world.drawView(ctx, v.s, v.me, vw, vh, t, v.cam)
        } else {
          // A camera zoomed in further than the rest (indoors beside outdoors) has no whole number
          // of canvas pixels per world pixel, and chunks would show seams. A clipped camera (2P in
          // the merged view) comes here too: a slanted clip would mask hundreds of draws and cost
          // 2-3 times the GPU time. Both render to their own off-screen canvas first and are
          // composited once.
          const off = (spare[n] ||= document.createElement('canvas'))
          // While a view goes further away it has another size every frame: in steps, not a new canvas each time.
          const [ow, oh] = [vw, vh].map(q => (v.far ? Math.ceil(q / 128) * 128 : q) * RESOLUTION)
          if (off.width !== ow || off.height !== oh) {
            off.width = ow
            off.height = oh
          }
          const g = off.getContext('2d')
          g.setTransform(RESOLUTION, 0, 0, RESOLUTION, 0, 0)
          g.clearRect(0, 0, vw, vh)
          g.imageSmoothingEnabled = false
          c = screen = g
          let poly = null
          try { poly = world.drawView(g, v.s, v.me, vw, vh, t, v.cam && { ...v.cam, defer: true }) }
          // After an error, reset the canvas: leftover clips and alpha would stick to every later
          // frame.
          catch (e) { off.width = off.width; throw e } finally { c = ctx; screen = null }
          if (poly) {
            ctx.setTransform(s, 0, 0, s, ox, oy)
            world.clipTo(ctx, poly)
            ctx.setTransform(1, 0, 0, 1, 0, 0)
          }
          if (sharp) ctx.drawImage(off, ox, oy)
          else {
            ctx.imageSmoothingEnabled = !!v.far
            ctx.drawImage(off, 0, 0, vw * RESOLUTION, vh * RESOLUTION, ox, oy, vw * v.z * k, vh * v.z * k)
          }
          line = poly
        }
      } finally { ctx.restore() }
      if (!line) return
      ctx.setTransform(s, 0, 0, s, ox, oy)
      world.seamOver(ctx, vw, vh)
    }, v => {
      ctx.setTransform(k, 0, 0, k, 0, 0)
      ctx.fillStyle = world.DARK
      ctx.fillRect(v.x, v.y, v.vw, v.vh)
    })
  } finally { onStage = false; ctx.restore() }
  return far
}
// Off-screen canvases for such cameras, by list position. screen is the one standing in for the
// screen, where idle animations must run (unlike temporary silhouette canvases).
const spare = []
let screen = null

