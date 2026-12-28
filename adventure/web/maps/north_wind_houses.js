// North Wind Mountain: the five houses and their smoke.
import { INK, PALE, ROPE, SNOW, TILE, WOOD, sway } from './north_wind_kit.js'

// Houses: baked by prop in world/props.js, origin on the ground at the door.
function roof(art, c, w, h, top, color, dark, ridge = .42) {
  const { rect, rnd } = art, half = w / 2
  c.beginPath(); c.moveTo(-half, top + h); c.lineTo(-half * ridge, top); c.lineTo(half * ridge, top); c.lineTo(half, top + h); c.closePath()
  c.fillStyle = INK; c.fill(); c.lineWidth = 3; c.strokeStyle = INK; c.stroke()
  c.save(); c.clip()
  for (let y = 0; y < h; y += 7) for (let x = -half; x < half; x += 9) rect(x + y % 2 * 4, top + y, 8, 6, (Math.floor(x / 9) + y / 7) % 3 ? color : dark)
  // Snow on the roof with an uneven edge.
  for (let x = -half; x < half; x += 4) rect(x, top - 2, 4, h * .3 + rnd(x + w) * h * .3, SNOW)
  for (let x = -half; x < half; x += 4) rect(x, top + h - 4 - rnd(x + 50) * 4, 4, 9, SNOW)
  c.restore()
  // Icicles under the eaves.
  for (let x = -half + 4; x < half - 3; x += 6) { const n = rnd(x * 3 + w); if (n > .3) { rect(x, top + h, 2, 2 + n * 8, '#dff3fb'); rect(x, top + h, 1, 1 + n * 5, '#ffffff') } }
}
function logs(art, w, h, light = '#a87650', dark = '#80543a') {
  const { rect } = art
  rect(-w / 2 - 1, -h - 1, w + 2, h + 2, INK)
  for (let y = -h; y < 0; y += 6) { rect(-w / 2, y, w, 6, dark); rect(-w / 2, y, w, 4, light); rect(-w / 2, y, w, 1, '#c99a70') }
}
function pane(art, x, y, w = 14, h = 12) {
  const { rect } = art
  rect(x - 2, y - 2, w + 4, h + 4, INK); rect(x - 1, y - 1, w + 2, h + 2, '#c99a70'); rect(x, y, w, h, '#ffd67a'); rect(x, y, w, 4, '#ffe9ad')
  rect(x + w / 2 - 1, y, 2, h, '#80543a'); rect(x - 2, y + h + 1, w + 4, 3, SNOW)
}
function door(art, x, w, h, color) {
  const { rect } = art
  rect(x - 2, -h - 2, w + 4, h + 3, INK); rect(x, -h, w, h, color); rect(x, -h, 3, h, '#ffffff30'); rect(x + w / 2, -h, 1, h, INK); rect(x + w - 4, -h / 2, 2, 3, '#ffd66b')
  rect(x - 4, 0, w + 8, 3, '#8aa0ac'); rect(x - 4, 0, w + 8, 1, SNOW)
}
function chimney(art, x, y, h, w = 14) {
  const { rect } = art
  rect(x - 1, y - h - 1, w + 2, h + 2, INK)
  for (let v = 0; v < h; v += 5) for (let u = 0; u < w; u += 7) rect(x + u, y - h + v, 6, 4, (u + v) % 3 ? '#8d9aa5' : '#75838f')
  rect(x - 3, y - h - 4, w + 6, 4, SNOW)
}
export function house(art, c, kind) {
  if (!kind.startsWith('north_')) return false
  const { rect, oval, line } = art
  oval(4, 1, 66, 8, '#5c778566')
  if (kind === 'north_shed') {
    // Carpenter's shed, open on one side: sawhorse, timber, saws and planes on the wall.
    chimney(art, 34, -52, 24)
    logs(art, 112, 46)
    rect(-54, -40, 58, 40, '#4a3230'); rect(-52, -38, 54, 36, '#5d3f38'); rect(-54, -4, 58, 4, '#3b2829')
    for (const [x, a] of [[-46, 0], [-34, 3], [-22, 1]]) { rect(x, -36 + a, 8, 3, '#b7c0c8'); rect(x + 2, -34 + a, 3, 11, WOOD) }
    line(-12, -33, -2, -24, '#c9d2d9', 3); rect(-15, -36, 5, 5, WOOD)
    rect(-48, -15, 40, 4, PALE); rect(-45, -11, 3, 11, WOOD); rect(-15, -11, 3, 11, WOOD); rect(-42, -20, 26, 5, '#c69163')
    for (let n = 0; n < 5; n++) oval(-40 + n * 6, -2, 3, 1.5, '#ecd0a0')
    door(art, 14, 18, 30, '#a55b3c'); pane(art, 38, -33, 12)
    roof(art, c, 130, 32, -78, '#8d5742', '#74443a', .8)
    for (const [x, y] of [[50, 0], [58, 0], [54, -7]]) { oval(x, y - 4, 5, 5, INK); oval(x, y - 4, 4, 4, '#d9ab74'); oval(x, y - 4, 2, 2, '#a5714a') }
    rect(-64, -40, 5, 41, INK); rect(-63, -40, 3, 40, PALE); rect(-70, -34, 4, 35, INK); rect(-69, -34, 2, 34, '#c69163')
  } else if (kind === 'north_farm') {
    // Sheep barn: red walls under a round roof, hay in the loft, wool drying at the door.
    rect(-52, -53, 104, 54, INK)
    for (let x = -51; x < 51; x += 8) { rect(x, -52, 7, 52, '#b0503f'); rect(x, -52, 2, 52, '#cf6d55') }
    rect(-51, -30, 102, 3, '#f0e2cd')
    rect(-17, -26, 34, 27, INK); rect(-15, -25, 14, 25, '#8a3a32'); rect(1, -25, 14, 25, '#8a3a32')
    line(-15, -25, -1, 0, '#f0e2cd', 2); line(-1, -25, -15, 0, '#f0e2cd', 2); line(1, -25, 15, 0, '#f0e2cd', 2); line(15, -25, 1, 0, '#f0e2cd', 2)
    pane(art, -42, -24, 13); pane(art, 29, -24, 13)
    c.beginPath(); c.moveTo(-60, -48); c.quadraticCurveTo(-54, -92, 0, -96); c.quadraticCurveTo(54, -92, 60, -48); c.closePath()
    c.fillStyle = '#7d8f9c'; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let x = -60; x < 60; x += 4) rect(x, -100, 4, 27 + art.rnd(x + 7) * 16, SNOW); for (let x = -60; x < 60; x += 4) rect(x, -53 - art.rnd(x) * 3, 4, 8, SNOW); c.restore()
    oval(0, -62, 14, 13, INK); oval(0, -62, 12, 11, '#5d3f38'); for (let n = 0; n < 7; n++) line(-9 + n * 3, -52, -11 + n * 3.6, -63 - n % 3 * 2, '#e3bd5c', 2.4)
    line(-52, -38, -74, -34, ROPE, 1.4); for (const x of [-58, -67]) { oval(x, -30, 5, 6, '#d9d2c4'); oval(x, -31, 4, 5, '#fffaf0') }
    rect(-75, -36, 3, 37, WOOD)
  } else if (kind === 'north_forge') {
    // Smithy: stone walls, a large chimney, an open hearth, an anvil outside.
    chimney(art, -44, -44, 52, 26)
    rect(-53, -47, 106, 48, INK)
    for (let y = 0; y < 47; y += 8) for (let x = 0; x < 104; x += 13) rect(-52 + (x + (y / 8 % 2) * 6) % 104, -46 + y, 12, 7, (x + y) % 5 ? '#7f8c97' : '#93a1ab')
    oval(-30, -16, 17, 18, INK); rect(-47, -16, 34, 17, INK); oval(-30, -14, 13, 14, '#7a2c1c'); rect(-43, -13, 26, 13, '#7a2c1c'); oval(-30, -8, 11, 9, '#f0752c'); oval(-30, -5, 7, 6, '#ffd257')
    door(art, 0, 18, 30, '#5a4a52'); pane(art, 30, -34, 14)
    roof(art, c, 126, 27, -72, '#59636f', '#48515d', .62)
    rect(40, -8, 14, 9, WOOD); rect(36, -14, 22, 6, INK); rect(37, -14, 20, 4, '#737f8b'); rect(31, -13, 7, 3, '#737f8b'); rect(37, -14, 20, 1, '#c3ccd4')
    rect(22, -52, 26, 11, INK); rect(23, -51, 24, 9, '#caa06d'); rect(28, -49, 9, 3, '#55616d'); rect(36, -51, 4, 7, '#55616d')
    for (const x of [58, 63]) { rect(x, -30, 3, 31, INK); rect(x + 1, -30, 1, 30, '#9aa6b0') }
  } else if (kind === 'north_stall') {
    // Tea stall: striped awning, open counter, lanterns, benches.
    rect(-50, -44, 100, 45, INK); rect(-48, -43, 96, 43, '#6b4632'); rect(-48, -20, 96, 21, '#a87650'); rect(-48, -20, 96, 3, '#d9ab74')
    for (const x of [-38, -26, 18, 30]) { rect(x, -38, 8, 9, ['#cfe3ea', '#e58e6a', '#f0d79a', '#a6c79b'][Math.abs(x) % 4]); rect(x, -39, 8, 2, INK) }
    rect(-44, -29, 90, 2, '#c69163')
    for (let x = -46; x < 46; x += 10) rect(x, -16, 8, 13, '#8d5f43')
    oval(-6, -25, 9, 8, INK); oval(-6, -25, 7.5, 6.5, '#50606e'); rect(-9, -34, 6, 3, '#50606e'); line(2, -27, 8, -31, '#50606e', 3); oval(-8, -27, 2, 2, '#a5b6c2')
    for (const x of [20, 30, 38]) { rect(x, -23, 6, 4, '#fff4e0'); rect(x, -22, 6, 1, '#d9584c') }
    c.beginPath(); c.moveTo(-60, -40); c.lineTo(-48, -76); c.lineTo(48, -76); c.lineTo(60, -40); c.closePath(); c.fillStyle = INK; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let n = 0; n < 8; n++) { c.beginPath(); c.moveTo(-48 + n * 12, -76); c.lineTo(-36 + n * 12, -76); c.lineTo(-45 + n * 15, -40); c.lineTo(-60 + n * 15, -40); c.fillStyle = n % 2 ? '#fff4e0' : '#cf4f43'; c.fill() }
    for (let x = -60; x < 60; x += 4) rect(x, -80, 4, 11 + art.rnd(x + 3) * 11, SNOW); c.restore()
    for (let n = 0; n < 8; n++) oval(-52 + n * 15, -40, 7, 5, n % 2 ? '#fff4e0' : '#cf4f43')
    for (const x of [-54, 54]) { line(x, -38, x, -31, INK, 1); oval(x, -24, 6, 7, INK); oval(x, -24, 5, 6, '#f08a3c'); oval(x, -24, 2.5, 5, '#ffd56b'); rect(x - 3, -32, 6, 2, INK) }
  } else if (kind === 'north_home') {
    // Xiaotang's house: a steep blue roof, a round window, red mittens on the line.
    chimney(art, 20, -58, 26, 12)
    logs(art, 88, 36, '#c9a07a', '#a57b58')
    door(art, -10, 20, 28, '#d9584c'); oval(0, -21, 4, 4, '#ffd67a')
    pane(art, -36, -27, 15); pane(art, 21, -27, 15)
    c.beginPath(); c.moveTo(-60, -30); c.lineTo(0, -100); c.lineTo(60, -30); c.closePath(); c.fillStyle = INK; c.fill(); c.strokeStyle = INK; c.lineWidth = 3; c.stroke()
    c.save(); c.clip(); for (let y = -100; y < -30; y += 7) for (let x = -60; x < 60; x += 9) rect(x + Math.abs(y) % 2 * 4, y, 8, 6, (Math.floor(x / 9) + Math.floor(y / 7)) % 3 ? '#4f7fae' : '#3f6a97')
    for (let x = -60; x < 60; x += 4) { const y = -100 + Math.abs(x) * 1.17; rect(x, y - 3, 4, 13 + art.rnd(x + 21) * 9, SNOW) } rect(-60, -35, 120, 6, SNOW); c.restore()
    for (let x = -54; x < 54; x += 6) if (art.rnd(x) > .35) rect(x, -30, 2, 3 + art.rnd(x + 9) * 7, '#dff3fb')
    oval(0, -52, 10, 10, INK); oval(0, -52, 8, 8, '#ffd67a'); rect(-1, -60, 2, 16, '#80543a'); rect(-8, -53, 16, 2, '#80543a')
    line(46, -24, 68, -20, ROPE, 1.4); rect(67, -23, 3, 24, WOOD); for (const x of [51, 59]) { rect(x, -22, 5, 7, '#e2607c'); rect(x + 4, -20, 2, 3, '#e2607c'); rect(x, -22, 5, 2, '#fff4e0') }
  }
  return true
}
// Smoke, kettle steam and glowing fire move, so they are drawn separately from the baked houses.
const SMOKE = [[39, 18, 41, -106, 1], [52, 16, -31, -122, 1.5], [41, 6, 26, -112, .9], [25, 31, -6, -58, .7]]
export function breath(art, objects, view, t) {
  for (const [i, j, dx, dy, big] of SMOKE) {
    const u = i * TILE + 12 + dx, v = j * TILE + 21 + dy
    if (u < view.x - 60 || u > view.x + view.w + 60 || v < view.y - 60 || v > view.y + view.h + 90) continue
    objects.push([j * TILE + 22, () => {
      for (let n = 0; n < 5; n++) {
        const k = (t * .28 + n / 5) % 1
        art.oval(u + sway(t, n) * k * 30, v - k * 34 * big, (3 + k * 7) * big, (2.5 + k * 5) * big, k > .7 ? '#e9f1f422' : '#e9f1f455')
      }
      if (i === 52) art.glow(u + 1, v + 114, 22 + Math.sin(t * 9) * 3, '#ff8a3c66')
    }])
  }
}
